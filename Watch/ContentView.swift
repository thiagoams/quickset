import SwiftUI

struct ContentView: View {
  @State private var watchStore = WatchStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var activeRoutine: WorkoutRoutine?

  var body: some View {
    NavigationStack {
      ZStack {
        if let routine = activeRoutine {
          WatchSessionView(routine: routine) {
            WatchSyncService.shared.pushSessionEnd(routineId: routine.id)
            activeRoutine = nil
            hkManager.stopWorkout()
          }
          .transition(.asymmetric(
            insertion: .push(from: .trailing),
            removal: .push(from: .leading)
          ))
        } else {
          WatchHomeView(watchStore: watchStore) { routine in
            watchStore.markSessionStarted(routine)
            activeRoutine = routine
            hkManager.startWorkout()
            WatchSyncService.shared.pushSessionStart(routine)
          }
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
      WatchSyncService.shared.isWorkoutSessionPresented = new != nil
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if activeRoutine?.id == routine.id { return }
      if activeRoutine != nil { hkManager.stopWorkout() }
      watchStore.ensureRoutineFromRemote(routine)
      watchStore.markSessionStarted(routine)
      activeRoutine = routine
      hkManager.startWorkout()
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let rid = note.object as? UUID else { return }
      guard activeRoutine?.id == rid else { return }
      hkManager.stopWorkout()
      activeRoutine = nil
    }
    .task {
      WatchSyncService.shared.bind(store: watchStore)
      WatchSyncService.shared.activate()
      await hkManager.requestAuthorization()
    }
  }
}
