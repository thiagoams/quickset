import SwiftUI

private enum AppTab: Hashable {
  case home, history, settings
}

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppPreferenceKey.onboardingCompleted) private var onboardingCompleted = false
  @State private var store = WorkoutStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var presentedWorkout: PresentedWorkout?
  @State private var showWorkoutUI = false
  @State private var selectedTab: AppTab = .home

  var body: some View {
    Group {
      if onboardingCompleted {
        mainApp
      } else {
        OnboardingView {
          Task { await finishOnboarding() }
        }
        .environment(store)
        .environmentObject(hkManager)
      }
    }
  }

  private var mainApp: some View {
    ZStack {
      TabView(selection: $selectedTab) {
        HomeViewNew(
          store: store,
          onStart: startWorkout(routine:),
          onOpen: openWorkout(routine:),
          onShowHistory: { selectedTab = .history },
          onResumeSession: resumeWorkout,
          onEndSession: endActiveSessionFromHome
        )
          .tabItem { Label("Home", systemImage: "house.fill") }
          .tag(AppTab.home)

        HistoryView()
          .tabItem { Label("History", systemImage: "clock") }
          .tag(AppTab.history)

        SettingsView()
          .tabItem { Label("Settings", systemImage: "gearshape") }
          .tag(AppTab.settings)
      }
      .tint(.brand)
      .opacity(showWorkoutUI ? 0 : 1)
      .allowsHitTesting(!showWorkoutUI)

      if let presented = presentedWorkout {
        WorkoutSessionView(
          routine: presented.routine,
          initiallyStarted: presented.startsActive,
          onBegin: { beginWorkout(routine: presented.routine) },
          onEnd: {
            endWorkout(routineId: presented.routine.id)
          },
          onFinish: { didStart in
            if didStart {
              showWorkoutUI = false
            } else {
              presentedWorkout = nil
              showWorkoutUI = false
            }
          },
          onComplete: {
            endWorkout(routineId: presented.routine.id)
            presentedWorkout = nil
            showWorkoutUI = false
          }
        )
        .id(presented.routine.id)
        .persistentSystemOverlays(.visible)
        .environment(store)
        .environmentObject(hkManager)
        .opacity(showWorkoutUI ? 1 : 0)
        .allowsHitTesting(showWorkoutUI)
      }
    }
    // Keep the home indicator always on — iOS auto-hides it (`.automatic`) and on
    // pure black + Liquid Glass tab bar it can look like it never appears.
    .persistentSystemOverlays(.visible)
    .environment(store)
    .environmentObject(hkManager)
    .onAppear { _ = WorkoutLiveActivityController.shared }
    .task {
      // CloudSyncService.shared.bind(store: store)
      // Defer Watch sync so the UI paints first on physical devices (WC can block on launch).
      try? await Task.sleep(for: .milliseconds(400))
      PhoneSyncService.shared.bind { store.routines }
      PhoneSyncService.shared.activate()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        PhoneSyncService.shared.pushRoutines(store.routines)
        // CloudSyncService.shared.refreshFromCloud()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if store.activeSession == nil {
        store.startSession(routine: routine)
      }
      if presentedWorkout == nil {
        presentedWorkout = PresentedWorkout(routine: routine, startsActive: true)
      }
      WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let payload = note.object as? SessionEndPayload else { return }
      guard store.activeSession?.routineId == payload.routineId else { return }
      let start = store.activeSession?.startDate
      let end = Date()
      store.finishSession(activeCalories: payload.activeCalories ?? hkManager.activeCalories)
      hkManager.stopWorkout()
      presentedWorkout = nil
      showWorkoutUI = false
      WorkoutLiveActivityController.shared.end()
      if let start {
        Task { await backfillCaloriesIfNeeded(start: start, end: end) }
      }
    }
    .onChange(of: store.routines.map(\.id)) { _, ids in
      if let presented = presentedWorkout, !ids.contains(presented.routine.id) {
        leaveDeletedRoutine(presented.routine.id)
      } else if let sessionId = store.activeSession?.routineId, !ids.contains(sessionId) {
        leaveDeletedRoutine(sessionId)
      }
    }
  }

  private func finishOnboarding() async {
    await hkManager.requestAuthorization()
    await AppPermissions.requestNotifications()
    PhoneSyncService.shared.bind { store.routines }
    PhoneSyncService.shared.activate()
    PhoneSyncService.shared.pushRoutines(store.routines)
    PhoneSyncService.shared.pushPreferences()
    onboardingCompleted = true
  }

  /// Green routine card — open the screen in preview (not tracking yet).
  private func openWorkout(routine: WorkoutRoutine) {
    let isActive = store.activeSession?.routineId == routine.id
    presentedWorkout = PresentedWorkout(routine: routine, startsActive: isActive)
    showWorkoutUI = true
  }

  /// Blue home tile — open already started.
  private func startWorkout(routine: WorkoutRoutine) {
    if store.activeSession?.routineId == routine.id {
      resumeWorkout()
      return
    }
    beginWorkout(routine: routine)
    presentedWorkout = PresentedWorkout(routine: routine, startsActive: true)
    showWorkoutUI = true
  }

  private func resumeWorkout() {
    guard let session = store.activeSession else { return }
    let routine = store.routines.first(where: { $0.id == session.routineId })
      ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
    presentedWorkout = PresentedWorkout(routine: routine, startsActive: true)
    showWorkoutUI = true
  }

  private func endActiveSessionFromHome() {
    if let session = store.activeSession {
      endWorkout(routineId: session.routineId)
    }
    presentedWorkout = nil
    showWorkoutUI = false
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    if let existing = store.activeSession, existing.routineId != routine.id {
      endWorkout(routineId: existing.routineId)
    }
    store.startSession(routine: routine)
    // Watch owns the HealthKit workout (optical HR + Fitness zones).
    // Falls back to a local iPhone session only if startWatchApp fails.
    hkManager.startWorkout()
    PhoneSyncService.shared.pushSessionStart(routine)
    WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
  }

  private func endWorkout(routineId: UUID) {
    let start = store.activeSession?.startDate
    let calories = hkManager.activeCalories
    PhoneSyncService.shared.pushSessionEnd(routineId: routineId, activeCalories: calories)
    store.finishSession(activeCalories: calories)
    hkManager.stopWorkout()
    WorkoutLiveActivityController.shared.end()
    if let start {
      Task { await backfillCaloriesIfNeeded(start: start, end: Date()) }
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
    WorkoutLiveActivityController.shared.end()
    presentedWorkout = nil
    showWorkoutUI = false
  }
}

private struct PresentedWorkout: Identifiable {
  let routine: WorkoutRoutine
  let startsActive: Bool
  var id: UUID { routine.id }
}
