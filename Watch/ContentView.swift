import HealthKit
import SwiftUI

struct ContentView: View {
  @AppStorage(AppPreferenceKey.onboardingCompleted) private var onboardingCompleted = false
  @State private var watchStore = WatchStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var activeRoutine: WorkoutRoutine?
  @State private var didStartSession = false
  @State private var showingSession = false
  @State private var celebrateWeekMark = false

  var body: some View {
    Group {
      if onboardingCompleted {
        mainApp
      } else {
        WatchOnboardingView {
          Task { await finishOnboarding() }
        }
      }
    }
  }

  private var mainApp: some View {
    NavigationStack {
      ZStack {
        if let routine = activeRoutine {
          WatchSessionView(
            routine: routine,
            initiallyStarted: didStartSession,
            onBegin: { beginWorkout(routine: routine) },
            onEnd: { endWorkout(keepingScreen: true) },
            onFinish: {
              if didStartSession {
                showingSession = false
              } else {
                activeRoutine = nil
                showingSession = false
              }
            },
            onComplete: {
              celebrateWeekMark = true
              endWorkout(keepingScreen: false)
            }
          )
          .opacity(showingSession ? 1 : 0)
          .allowsHitTesting(showingSession)
        }

        if !showingSession {
          WatchHomeView(
            watchStore: watchStore,
            onStart: startWorkout(routine:),
            onOpen: openWorkout(routine:),
            activeSession: didStartSession ? activeRoutine : nil,
            onResumeSession: { showingSession = true },
            onEndSession: { endWorkout(keepingScreen: false) },
            celebrateWeekMark: celebrateWeekMark,
            onWeekMarkConsumed: { celebrateWeekMark = false }
          )
        }
      }
      .animation(.spring(duration: 0.35), value: showingSession)
    }
    .environment(watchStore)
    .environmentObject(hkManager)
    .onChange(of: showingSession) { _, showing in
      WatchSyncService.shared.isWorkoutSessionPresented = showing && didStartSession
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if activeRoutine?.id == routine.id, didStartSession { return }
      if didStartSession { hkManager.stopWorkout() }
      watchStore.ensureRoutineFromRemote(routine)
      beginWorkout(routine: routine)
      activeRoutine = routine
      showingSession = true
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let rid = note.object as? UUID else { return }
      guard activeRoutine?.id == rid else { return }
      if didStartSession { hkManager.stopWorkout() }
      activeRoutine = nil
      didStartSession = false
      showingSession = false
    }
    // iPhone called startWatchApp — system already brought us frontmost; ensure HK runs.
    .onReceive(NotificationCenter.default.publisher(for: .quickSetHandleWorkoutConfiguration)) { note in
      let config = note.object as? HKWorkoutConfiguration
      hkManager.startWorkout(configuration: config)
      didStartSession = true
      showingSession = true
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRecoverActiveWorkout)) { _ in
      hkManager.recoverActiveWorkoutIfNeeded()
      didStartSession = hkManager.isSessionRunning
    }
    .task {
      WatchSyncService.shared.bind(store: watchStore)
      try? await Task.sleep(for: .milliseconds(400))
      WatchSyncService.shared.activate()
    }
  }

  private func finishOnboarding() async {
    await hkManager.requestAuthorization()
    await WatchPermissions.requestNotifications()
    onboardingCompleted = true
  }

  /// Green routine card — open preview without HealthKit / sync start.
  private func openWorkout(routine: WorkoutRoutine) {
    if didStartSession {
      showingSession = true
      return
    }
    didStartSession = false
    activeRoutine = routine
    showingSession = true
  }

  /// Blue home tile — start immediately.
  private func startWorkout(routine: WorkoutRoutine) {
    if didStartSession {
      showingSession = true
      return
    }
    beginWorkout(routine: routine)
    activeRoutine = routine
    showingSession = true
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    watchStore.markSessionStarted(routine)
    hkManager.startWorkout()
    WatchSyncService.shared.pushSessionStart(routine)
    didStartSession = true
  }

  private func endWorkout(keepingScreen: Bool) {
    if didStartSession, let routine = activeRoutine {
      WatchSyncService.shared.pushSessionEnd(
        routineId: routine.id,
        activeCalories: hkManager.activeCalories
      )
      hkManager.stopWorkout()
    }
    didStartSession = false
    showingSession = keepingScreen
    if !keepingScreen {
      activeRoutine = nil
    }
  }
}
