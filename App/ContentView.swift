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
  @State private var presentedWorkout: PresentedWorkout?
  @State private var selectedTab: AppTab = .home
  @State private var showHealthConnect = false
  @State private var healthConnectForWorkout = false
  @State private var healthConnectAccepted = false
  @State private var pendingHealthRoutine: WorkoutRoutine?
  @AppStorage(AppPreferenceKey.healthPrepromptAnswered) private var healthPrepromptAnswered = false
  @AppStorage(AppPreferenceKey.healthHomePromptDismissed) private var healthHomePromptDismissed = false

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
    tabRoot
    .tint(.brand)
    .fullScreenCover(item: $presentedWorkout) { presented in
      workoutCover(presented)
    }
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
      resumeActiveSessionIfNeeded()
    }
    .onChange(of: selectedTab) { _, _ in
      syncHomeStatusBar()
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      if hapticsOn {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
      }
    }
    .onChange(of: presentedWorkout?.id) { _, _ in syncHomeStatusBar() }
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
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if store.activeSession == nil {
        store.startSession(routine: routine)
      }
      hkManager.resetLiveMetrics()
      if presentedWorkout == nil {
        presentWorkout(PresentedWorkout(routine: routine, startsActive: true, announceStart: true))
      }
      WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let payload = note.object as? SessionEndPayload else { return }
      applyRemoteSessionEnd(payload)
    }
    .onChange(of: store.routines.map(\.id)) { _, ids in
      if let presented = presentedWorkout, !ids.contains(presented.routine.id) {
        leaveDeletedRoutine(presented.routine.id)
      } else if let sessionId = store.activeSession?.routineId, !ids.contains(sessionId) {
        leaveDeletedRoutine(sessionId)
      }
    }
    .onChange(of: store.sessions.count) { _, _ in
      PhoneSyncService.shared.pushPreferences()
    }
  }

  private var tabRoot: some View {
    TabView(selection: $selectedTab) {
      HomeViewNew(
        store: store,
        onStart: startWorkout(routine:),
        onShowHistory: { selectedTab = .history },
        isVisible: selectedTab == .home && presentedWorkout == nil
      )
        .tint(.white)
        .tabItem { Label("Home", systemImage: "house") }
        .tag(AppTab.home)

      HistoryView()
        .tint(.white)
        .tabItem { Label("History", systemImage: "clock") }
        .tag(AppTab.history)

      SettingsView()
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
    StatusBarAppearance.setHomeTabSelected(selectedTab == .home && presentedWorkout == nil)
  }

  private func workoutCover(_ presented: PresentedWorkout) -> some View {
    WorkoutSessionView(
      routine: presented.routine,
      initiallyStarted: presented.startsActive,
      announceStart: presented.announceStart,
      isForeground: true,
      onBegin: { beginWorkout(routine: presented.routine, connectHealth: true) },
      onEnd: {
        endWorkout(routineId: presented.routine.id)
      },
      onFinish: { _ in
        presentedWorkout = nil
      },
      onComplete: {
        endWorkout(routineId: presented.routine.id)
        presentedWorkout = nil
      }
    )
    .id(presented.routine.id)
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
      weeklySessionsProvider: {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return store.sessions.filter { ($0.endDate ?? $0.startDate) >= start }.count
      }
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

  private func resumeWorkout() {
    guard let session = store.activeSession else { return }
    let routine = store.routines.first(where: { $0.id == session.routineId })
      ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
    presentWorkout(PresentedWorkout(routine: routine, startsActive: true))
    ensureLiveActivityForActiveSession()
  }

  /// A remote start often arrives while the phone is locked. ActivityKit drops
  /// that request; create the Live Activity once the app is actually in front.
  private func ensureLiveActivityForActiveSession() {
    guard let session = store.activeSession else { return }
    let routine = presentedWorkout?.routine
      ?? store.routines.first(where: { $0.id == session.routineId })
      ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
    var counts: [UUID: Int] = [:]
    for entry in session.entries {
      counts[entry.exerciseId, default: 0] += 1
    }
    WorkoutLiveActivityController.shared.ensureActivity(routine: routine, completed: counts)
  }

  /// Brings back the session cover after Live Activity / cold launch.
  /// `presentedWorkout` is only in memory — without this, tapping the LA lands on Home
  /// with a live `activeSession` and no way back into the workout UI.
  private func resumeActiveSessionIfNeeded() {
    guard onboardingCompleted else { return }
    guard presentedWorkout == nil else { return }
    guard store.activeSession != nil else { return }
    resumeWorkout()
  }

  private func presentWorkout(_ presented: PresentedWorkout) {
    presentedWorkout = presented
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
    presentWorkout(PresentedWorkout(routine: routine, startsActive: true, announceStart: true))
    beginWorkout(routine: routine, connectHealth: connectHealth)
  }

  private func beginWorkout(routine: WorkoutRoutine, connectHealth: Bool) {
    if let existing = store.activeSession, existing.routineId != routine.id {
      endWorkout(routineId: existing.routineId)
    }
    store.startSession(routine: routine)
    // Watch owns the HealthKit workout (optical HR + Fitness zones).
    // Falls back to a local iPhone session only if startWatchApp fails.
    if connectHealth {
      Task {
        await hkManager.requestAuthorization()
        hkManager.startWorkout()
      }
    } else {
      hkManager.startWorkout()
    }
    PhoneSyncService.shared.pushSessionStart(routine)
    WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
  }

  private func endWorkout(routineId: UUID) {
    let start = store.activeSession?.startDate
    let calories = hkManager.activeCalories
    PhoneSyncService.shared.pushSessionEnd(routineId: routineId, activeCalories: calories)
    store.finishSession(activeCalories: calories)
    hkManager.stopWorkout()
    WorkoutLiveActivityController.shared.end(routineId: routineId)
    if let start {
      Task { await backfillCaloriesIfNeeded(start: start, end: Date()) }
    }
  }

  private func applyRemoteSessionEnd(_ payload: SessionEndPayload) {
    let startedAt = store.activeSession?.routineId == payload.routineId
      ? store.activeSession?.startDate
      : payload.startedAt
    switch store.applyRemoteFinish(payload) {
    case .ignored:
      break
    case .finished, .alreadyRecorded:
      WorkoutLiveActivityController.shared.end(routineId: payload.routineId)
      if presentedWorkout?.routine.id == payload.routineId {
        hkManager.stopWorkout()
        presentedWorkout = nil
      }
      if let startedAt {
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
    hkManager.stopWorkout()
    WorkoutLiveActivityController.shared.end(routineId: routineId)
    presentedWorkout = nil
  }
}

private struct PresentedWorkout: Identifiable {
  let routine: WorkoutRoutine
  let startsActive: Bool
  var announceStart: Bool = false
  var id: UUID { routine.id }
}
