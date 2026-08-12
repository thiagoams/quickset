import HealthKit
import SwiftUI

struct ContentView: View {
  @State private var watchStore = WatchStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var activeRoutine: WorkoutRoutine?
  @State private var didStartSession = false

  var body: some View {
    NavigationStack {
      ZStack {
        if let routine = activeRoutine {
          WatchSessionView(
            routine: routine,
            initiallyStarted: didStartSession,
            onBegin: { beginWorkout(routine: routine) },
            onEnd: { endWorkout(keepingScreen: true) },
            onFinish: {
              endWorkout(keepingScreen: false)
            }
          )
          .transition(.asymmetric(
            insertion: .push(from: .trailing),
            removal: .push(from: .leading)
          ))
        } else {
          WatchHomeView(
            watchStore: watchStore,
            onStart: startWorkout(routine:),
            onOpen: openWorkout(routine:)
          )
          .transition(.asymmetric(
            insertion: .push(from: .leading),
            removal: .push(from: .trailing)
          ))
        }
      }
      .animation(.spring(duration: 0.35), value: activeRoutine != nil)
    }
    .environment(watchStore)
    .environmentObject(hkManager)
    .onChange(of: activeRoutine) { _, new in
      WatchSyncService.shared.isWorkoutSessionPresented = new != nil && didStartSession
    }
    .onChange(of: didStartSession) { _, started in
      WatchSyncService.shared.isWorkoutSessionPresented = activeRoutine != nil && started
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if activeRoutine?.id == routine.id, didStartSession { return }
      if didStartSession { hkManager.stopWorkout() }
      watchStore.ensureRoutineFromRemote(routine)
      beginWorkout(routine: routine)
      activeRoutine = routine
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let rid = note.object as? UUID else { return }
      guard activeRoutine?.id == rid else { return }
      if didStartSession { hkManager.stopWorkout() }
      activeRoutine = nil
      didStartSession = false
    }
    // iPhone called startWatchApp — system already brought us frontmost; ensure HK runs.
    .onReceive(NotificationCenter.default.publisher(for: .quickSetHandleWorkoutConfiguration)) { note in
      let config = note.object as? HKWorkoutConfiguration
      hkManager.startWorkout(configuration: config)
      didStartSession = true
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRecoverActiveWorkout)) { _ in
      hkManager.recoverActiveWorkoutIfNeeded()
      didStartSession = hkManager.isSessionRunning
    }
    .task {
      WatchSyncService.shared.bind(store: watchStore)
      WatchSyncService.shared.activate()
      await hkManager.requestAuthorization()
    }
  }

  /// Green routine card — open preview without HealthKit / sync start.
  private func openWorkout(routine: WorkoutRoutine) {
    didStartSession = false
    activeRoutine = routine
  }

  /// Blue home tile — start immediately.
  private func startWorkout(routine: WorkoutRoutine) {
    beginWorkout(routine: routine)
    activeRoutine = routine
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    watchStore.markSessionStarted(routine)
    hkManager.startWorkout()
    WatchSyncService.shared.pushSessionStart(routine)
    didStartSession = true
  }

  private func endWorkout(keepingScreen: Bool) {
    if didStartSession, let routine = activeRoutine {
      WatchSyncService.shared.pushSessionEnd(routineId: routine.id)
      hkManager.stopWorkout()
    }
    didStartSession = false
    if !keepingScreen {
      activeRoutine = nil
    }
  }
}
