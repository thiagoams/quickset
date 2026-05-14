import SwiftUI

struct ContentView: View {
  @State private var watchStore = WatchStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var activeRoutine: WorkoutRoutine?
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ZStack {
      if let routine = activeRoutine {
        WatchSessionView(routine: routine) {
          activeRoutine = nil
          hkManager.stopWorkout()
        }
        .transition(.asymmetric(
          insertion: .push(from: .trailing),
          removal: .push(from: .leading)
        ))
      } else {
        WatchHomeView { routine in
          watchStore.markSessionStarted(routine)
          activeRoutine = routine
          hkManager.startWorkout()
        }
        .transition(.asymmetric(
          insertion: .push(from: .leading),
          removal: .push(from: .trailing)
        ))
      }
    }
    .animation(.spring(duration: 0.35), value: activeRoutine != nil)
    .environment(watchStore)
    .environmentObject(hkManager)
    .task { await hkManager.requestAuthorization() }
  }
}
