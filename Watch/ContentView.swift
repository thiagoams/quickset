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
          onboardingCompleted = true
          Task {
            await hkManager.requestAuthorization()
            await WatchPermissions.requestNotifications()
          }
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
            isPresented: showingSession,
            onBegin: { beginWorkout(routine: routine) },
            onEnd: { counts, startedAt in
              endWorkout(keepingScreen: true, counts: counts, startedAt: startedAt)
            },
            onFinish: {
              if didStartSession {
                showingSession = false
              } else {
                activeRoutine = nil
                showingSession = false
              }
            },
            onComplete: { counts, startedAt in
              celebrateWeekMark = true
              endWorkout(keepingScreen: false, counts: counts, startedAt: startedAt)
            }
          )
          .opacity(showingSession ? 1 : 0)
          .allowsHitTesting(showingSession)
        }

        if !showingSession {
          WatchHomeView(
            watchStore: watchStore,
            onOpen: openWorkout(routine:),
            activeSession: didStartSession ? activeRoutine : nil,
            onResumeSession: { showingSession = true },
            onEndSession: { endWorkout(keepingScreen: false) },
            celebrateWeekMark: celebrateWeekMark,
            onWeekMarkConsumed: { celebrateWeekMark = false }
          )
        }
      }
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
      let rid = note.object as? UUID
      guard let rid else { return }
      guard activeRoutine?.id == rid else { return }
      if didStartSession { hkManager.stopWorkout() }
      activeRoutine = nil
      didStartSession = false
      showingSession = false
      WatchSyncService.shared.isWorkoutSessionPresented = false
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
      WatchSyncService.shared.activate()
    }
  }

  /// Home tile — open the workout screen. HealthKit starts only from Start Workout.
  private func openWorkout(routine: WorkoutRoutine) {
    if didStartSession {
      showingSession = true
      return
    }
    didStartSession = false
    activeRoutine = routine
    showingSession = true
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    watchStore.markSessionStarted(routine)
    didStartSession = true
    WatchSyncService.shared.isWorkoutSessionPresented = true
    // Tell the phone immediately. HealthKit prepare stays off this turn so
    // the home can paint, and so a slow prepare cannot drop the start.
    WatchSyncService.shared.pushSessionStart(routine)
    Task { @MainActor in
      await Task.yield()
      hkManager.startWorkout()
    }
  }

  private func endWorkout(
    keepingScreen: Bool,
    counts: [UUID: Int] = [:],
    startedAt: Date? = nil
  ) {
    if didStartSession, let routine = activeRoutine {
      WatchSyncService.shared.pushSessionEnd(
        routineId: routine.id,
        activeCalories: hkManager.activeCalories,
        completedByExercise: counts,
        startedAt: startedAt
      )
      hkManager.stopWorkout()
    }
    didStartSession = false
    showingSession = keepingScreen
    WatchSyncService.shared.isWorkoutSessionPresented = false
    if !keepingScreen {
      activeRoutine = nil
    }
  }
}
