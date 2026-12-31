import SwiftUI
import UIKit
import WatchConnectivity

private enum AppTab: Hashable {
  case home, history, settings
}

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppPreferenceKey.onboardingCompleted) private var onboardingCompleted = false
  @State private var store = WorkoutStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var workoutPresentation: WorkoutPresentation?
  @State private var selectedTab: AppTab = .home
  /// Goes up when a workout is finished here, to land on the top of the Home.
  @State private var homeLandings = 0
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var evolution: EvolutionStage.Change?
  @State private var showHealthConnect = false
  @State private var healthConnectForWorkout = false
  @State private var healthConnectAccepted = false
  @State private var pendingHealthRoutine: WorkoutRoutine?
  @AppStorage(AppPreferenceKey.healthPrepromptAnswered) private var healthPrepromptAnswered = false
  @AppStorage(AppPreferenceKey.healthHomePromptDismissed) private var healthHomePromptDismissed = false

  private var isWorkoutVisible: Bool { workoutPresentation?.isMinimized == false }

  private var minimizedSession: WorkoutSession? {
    guard !isWorkoutVisible else { return nil }
    return store.activeSession
  }

  var body: some View {
    Group {
      if onboardingCompleted {
        mainApp
      } else {
        FirstLaunchOnboarding {
          Task { await finishOnboarding() }
        }
        .environment(store)
        .environmentObject(hkManager)
      }
    }
  }

  private var mainApp: some View {
    ZStack {
      tabsWithActiveRoutineCard
        .opacity(isWorkoutVisible ? 0 : 1)
        .allowsHitTesting(!isWorkoutVisible)
        .accessibilityHidden(isWorkoutVisible || evolution != nil)

      // Keep the session mounted when minimized, including its pager, rest timer,
      // and the listeners for Watch and Live Activity controls.
      if let presentation = workoutPresentation {
        workoutScreen(presentation)
          .opacity(isWorkoutVisible ? 1 : 0)
          .transition(.asymmetric(insertion: .identity, removal: .opacity))
      }

      if let evolution {
        EvolutionScene(change: evolution) {
          EvolutionStage.markSeen(evolution.to)
          CloudPrefsSync.push()
          withAnimation(.easeOut(duration: 0.35)) { self.evolution = nil }
        }
        .transition(.opacity)
        .zIndex(1)
      }
    }
    .tint(.white)
    // Keep the home indicator always on — iOS auto-hides it (`.automatic`) and on
    // pure black + Liquid Glass tab bar it can look like it never appears.
    .persistentSystemOverlays(.visible)
    .environment(store)
    .environmentObject(hkManager)
    .onAppear {
      _ = WorkoutLiveActivityController.shared
      syncHomeStatusBar()
      offerHealthConnectOnFirstHome()
      let missed = PhoneSyncService.shared.takePendingSessionEnds()
      PhoneSyncService.shared.markSessionEndListenerReady()
      for payload in missed {
        applyRemoteSessionEnd(payload)
      }
      resumeActiveSessionIfNeeded()
    }
    .onOpenURL { url in
      guard WorkoutLiveDeepLink.matches(url) else { return }
      selectedTab = .home
      resumeWorkout()
    }
    .onChange(of: selectedTab) { _, _ in
      syncHomeStatusBar()
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      if hapticsOn {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
      }
    }
    .onChange(of: isWorkoutVisible) { _, _ in syncHomeStatusBar() }
    .task {
      CloudSyncService.shared.bind(store: store)
      // Defer Watch sync so the UI paints first on physical devices (WC can block on launch).
      try? await Task.sleep(for: .milliseconds(400))
      bindPhoneSync()
      PhoneSyncService.shared.activate()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        PhoneSyncService.shared.pushRoutines(store.routines)
        CloudSyncService.shared.refreshFromCloud()
        resumeActiveSessionIfNeeded()
        ensureLiveActivityForActiveSession()
        playEvolutionIfNeeded()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      // A repeated delivery must not reopen a workout the user minimized.
      guard store.activeSession == nil else { return }
      store.startSession(routine: routine)
      hkManager.resetLiveMetrics()
      resumeWorkout(announceStart: true, routine: routine)
      WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let payload = note.object as? SessionEndPayload else { return }
      applyRemoteSessionEnd(payload)
    }
    .onChange(of: store.routines.map(\.id)) { previousIDs, ids in
      if let routineId = workoutPresentation?.routine.id ?? store.activeSession?.routineId,
         previousIDs.contains(routineId), !ids.contains(routineId) {
        leaveDeletedRoutine(routineId)
      }
    }
    .onChange(of: store.activeSession?.id) { _, currentID in
      guard let presentation = workoutPresentation, presentation.id != currentID else { return }
      closeWorkout(presentation.routine.id)
    }
    .onChange(of: store.sessions.count) { _, _ in
      PhoneSyncService.shared.pushPreferences()
      playEvolutionIfNeeded()
    }
  }

  @ViewBuilder
  private var tabsWithActiveRoutineCard: some View {
    if #available(iOS 26.1, *) {
      tabRoot.tabViewBottomAccessory(isEnabled: minimizedSession != nil) {
        activeRoutineCard
      }
    } else {
      tabRoot.tabViewBottomAccessory {
        activeRoutineCard
      }
    }
  }

  @ViewBuilder
  private var activeRoutineCard: some View {
    if let session = minimizedSession {
      let exercises = store.routines.first { $0.id == session.routineId }?.exercises ?? []
      ActiveRoutineCard(
        startedAt: session.startDate,
        routineName: store.routines.first(where: { $0.id == session.routineId })?.name
          ?? session.routineName,
        onResume: { resumeWorkout() },
        doneSets: exercises.reduce(0) { $0 + min(store.completedSets(for: $1), $1.targetSets) },
        totalSets: exercises.reduce(0) { $0 + $1.targetSets },
        onEnd: { endWorkout(sessionID: session.id) },
        onDiscard: { discardWorkout(sessionID: session.id) }
      )
      .id(session.id)
    }
  }

  private var tabRoot: some View {
    TabView(selection: $selectedTab) {
      HomeViewNew(
        store: store,
        onStart: startWorkout(routine:),
        onShowHistory: { selectedTab = .history },
        isVisible: selectedTab == .home && !isWorkoutVisible && evolution == nil,
        landings: homeLandings
      )
        .tint(.white)
        .tabItem { Label("Home", systemImage: "house") }
        .tag(AppTab.home)

      HistoryView(onPickWorkout: { selectedTab = .home })
        .tint(.white)
        .tabItem { Label("History", systemImage: "clock") }
        .tag(AppTab.history)

      SettingsView()
        .tint(.white)
        .tabItem { Label("Settings", systemImage: "gearshape") }
        .tag(AppTab.settings)
    }
    .preferredColorScheme(.dark)
    .sheet(isPresented: $showHealthConnect, onDismiss: finishHealthConnect) {
      HealthConnectSheet(
        onContinue: {
          healthConnectAccepted = true
          showHealthConnect = false
        },
        onClose: { showHealthConnect = false }
      )
      .healthConnectPresentation()
    }
  }

  private func syncHomeStatusBar() {
    StatusBarAppearance.setHomeTabSelected(selectedTab == .home && !isWorkoutVisible)
  }

  private func workoutScreen(_ presentation: WorkoutPresentation) -> some View {
    WorkoutSessionView(
      routine: presentation.routine,
      initiallyStarted: true,
      announceStart: presentation.announceStart,
      isForeground: !presentation.isMinimized,
      onBegin: {},
      onEnd: { endWorkout(sessionID: presentation.id) },
      onDiscard: { discardWorkout(sessionID: presentation.id) },
      onFinish: { _ in minimizeWorkout(sessionID: presentation.id) },
      onComplete: { endWorkout(sessionID: presentation.id, closing: .easeOut(duration: 0.3)) },
      onFinishCovered: prepareHome
    )
    .id(presentation.id)
    .persistentSystemOverlays(.visible)
    .environment(store)
    .environmentObject(hkManager)
  }

  private func finishOnboarding() async {
    bindPhoneSync()
    PhoneSyncService.shared.activate()
    PhoneSyncService.shared.pushRoutines(store.routines)
    PhoneSyncService.shared.pushPreferences()
    onboardingCompleted = true
  }

  private func bindPhoneSync() {
    PhoneSyncService.shared.bind(
      routinesProvider: { store.routines },
      weeklySessionsProvider: { store.workoutsThisWeek }
    )
  }

  /// Start Workout on the routine screen. Resumes a live session instead of starting a second one.
  private func startWorkout(routine: WorkoutRoutine) {
    if store.activeSession != nil {
      resumeWorkout()
      return
    }
    if shouldOfferHealthConnect {
      pendingHealthRoutine = routine
      healthConnectForWorkout = true
      showHealthConnect = true
      return
    }
    launchWorkout(routine, connectHealth: true)
  }

  private func resumeWorkout(announceStart: Bool = false, routine: WorkoutRoutine? = nil) {
    guard let session = store.activeSession else { return }
    if workoutPresentation?.id == session.id {
      workoutPresentation?.isMinimized = false
    } else {
      let routine = routine
        ?? store.routines.first(where: { $0.id == session.routineId })
        ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
      workoutPresentation = WorkoutPresentation(id: session.id, routine: routine, announceStart: announceStart)
    }
    if !announceStart { ensureLiveActivityForActiveSession() }
  }

  private func minimizeWorkout(sessionID: UUID) {
    guard workoutPresentation?.id == sessionID, store.activeSession?.id == sessionID else { return }
    workoutPresentation?.isMinimized = true
  }

  /// A remote start often arrives while the phone is locked. ActivityKit drops
  /// that request; create the Live Activity once the app is actually in front.
  private func ensureLiveActivityForActiveSession() {
    guard let session = store.activeSession else { return }
    let routine = store.routines.first(where: { $0.id == session.routineId })
      ?? workoutPresentation?.routine
      ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
    var counts: [UUID: Int] = [:]
    for entry in session.entries {
      counts[entry.exerciseId, default: 0] += 1
    }
    WorkoutLiveActivityController.shared.ensureActivity(routine: routine, completed: counts)
  }

  /// Restore a persisted workout on launch without reopening a minimized workout
  /// when the app returns to the foreground.
  private func resumeActiveSessionIfNeeded() {
    guard onboardingCompleted, workoutPresentation == nil else { return }
    resumeWorkout()
  }

  private var shouldOfferHealthConnect: Bool {
    hkManager.isAvailable
      && !healthPrepromptAnswered
      && !hkManager.isWorkoutSharingAuthorized
  }

  /// First time Home is on screen. Closing it without Continue asks again at workout start.
  private func offerHealthConnectOnFirstHome() {
    guard shouldOfferHealthConnect, !healthHomePromptDismissed, !showHealthConnect else { return }
    healthConnectForWorkout = false
    pendingHealthRoutine = nil
    showHealthConnect = true
  }

  private func finishHealthConnect() {
    let accepted = healthConnectAccepted
    let routine = pendingHealthRoutine
    let forWorkout = healthConnectForWorkout
    healthConnectAccepted = false
    pendingHealthRoutine = nil
    healthConnectForWorkout = false

    if accepted {
      healthPrepromptAnswered = true
      Task {
        await hkManager.requestAuthorization()
        if forWorkout, let routine {
          await MainActor.run { launchWorkout(routine, connectHealth: false) }
        }
      }
      return
    }

    if forWorkout, let routine {
      launchWorkout(routine, connectHealth: false)
    } else {
      healthHomePromptDismissed = true
    }
  }

  private func launchWorkout(_ routine: WorkoutRoutine, connectHealth: Bool) {
    // A Watch start may have arrived while Health authorization was on screen.
    guard store.activeSession == nil else {
      resumeWorkout()
      return
    }
    store.startSession(routine: routine)
    resumeWorkout(announceStart: true, routine: routine)
    // Watch owns the HealthKit workout (optical HR + Fitness zones).
    // Falls back to a local iPhone session only if startWatchApp fails.
    if connectHealth {
      let sessionID = store.activeSession?.id
      Task {
        await hkManager.requestAuthorization()
        guard store.activeSession?.id == sessionID else { return }
        hkManager.startWorkout()
      }
    } else {
      hkManager.startWorkout()
    }
    PhoneSyncService.shared.pushSessionStart(routine)
    WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
  }

  /// Behind the finish screen: leaving it lands on the top of the Home, where this workout
  /// turns a kettlebell green.
  private func prepareHome() {
    selectedTab = .home
    homeLandings += 1
  }

  private func endWorkout(sessionID: UUID, closing: Animation? = nil) {
    guard let session = store.activeSession, session.id == sessionID else { return }
    let calories = hkManager.activeCalories
    PhoneSyncService.shared.pushSessionEnd(routineId: session.routineId, activeCalories: calories)
    store.finishSession(activeCalories: calories)
    closeWorkout(session.routineId, animation: closing)
    Task { await backfillCaloriesIfNeeded(start: session.startDate, end: Date()) }
  }

  /// Nothing goes to History, the routine or Apple Health, here or on the Watch.
  private func discardWorkout(sessionID: UUID) {
    guard let session = store.activeSession, session.id == sessionID else { return }
    PhoneSyncService.shared.pushSessionEnd(routineId: session.routineId, isDiscarded: true)
    store.discardActiveSession()
    closeWorkout(session.routineId, discarding: true)
  }

  private func closeWorkout(_ routineId: UUID, animation: Animation? = nil, discarding: Bool = false) {
    hkManager.stopWorkout(discarding: discarding)
    WorkoutLiveActivityController.shared.end(routineId: routineId)
    withAnimation(animation) { workoutPresentation = nil }
    playEvolutionIfNeeded()
  }

  /// Plays once a workout is out of the way. If something covers the screen, or the workout
  /// ended on the Watch with the iPhone locked, it waits for the next time the app opens.
  private func playEvolutionIfNeeded() {
    guard evolution == nil, characterEnabled, store.activeSession == nil, !isWorkoutVisible,
          !showHealthConnect, UIApplication.shared.applicationState == .active, !isShowingModal,
          let change = EvolutionStage.unseen
    else { return }
    evolution = change
  }

  private var isShowingModal: Bool {
    UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
      .contains { $0.presentedViewController != nil }
  }

  private func applyRemoteSessionEnd(_ payload: SessionEndPayload) {
    let startedAt = store.activeSession?.routineId == payload.routineId
      ? store.activeSession?.startDate
      : payload.startedAt
    let effect = store.applyRemoteFinish(payload)
    let isDiscarded = effect == .alreadyRecorded && payload.isDiscarded == true
    switch effect {
    case .ignored:
      break
    case .finished, .alreadyRecorded:
      if workoutPresentation?.routine.id == payload.routineId {
        closeWorkout(payload.routineId, discarding: isDiscarded)
      } else {
        WorkoutLiveActivityController.shared.end(routineId: payload.routineId)
      }
      if let startedAt, !isDiscarded {
        let end = Date()
        Task { await backfillCaloriesIfNeeded(start: startedAt, end: end) }
      }
    }
  }

  /// Watch owns HealthKit energy — after it finishes saving, pull kcal into History.
  private func backfillCaloriesIfNeeded(start: Date, end: Date) async {
    try? await Task.sleep(for: .seconds(2.5))
    guard let kcal = await hkManager.activeEnergy(from: start.addingTimeInterval(-30), to: end.addingTimeInterval(30))
    else { return }
    await MainActor.run {
      store.updateLatestSessionCalories(kcal, matchingStart: start)
    }
  }

  /// Routine was removed while its session screen was still up (or a live session
  /// belonged to it). Drop the UI and discard any in-progress workout.
  private func leaveDeletedRoutine(_ routineId: UUID) {
    if store.activeSession?.routineId == routineId {
      PhoneSyncService.shared.pushSessionEnd(routineId: routineId)
      store.discardActiveSession()
    }
    closeWorkout(routineId)
  }
}

private struct WorkoutPresentation {
  let id: UUID
  let routine: WorkoutRoutine
  let announceStart: Bool
  var isMinimized = false
}
