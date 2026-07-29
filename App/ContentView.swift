import SwiftUI

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var store = WorkoutStore()
  @State private var activeRoutine: WorkoutRoutine?

  var body: some View {
    TabView {
      HomeViewNew(store: store, onStart: startWorkout(routine:))
        .tabItem { Label("Home", systemImage: "house.fill") }

      HistoryView()
        .tabItem { Label("History", systemImage: "clock") }

      SettingsView()
        .tabItem { Label("Settings", systemImage: "gearshape") }
    }
    .tint(.brand)
    .environment(store)
    .task {
      // Defer sync so the UI paints first on physical devices (WC can block on launch).
      try? await Task.sleep(for: .milliseconds(400))
      PhoneSyncService.shared.bind { store.routines }
      PhoneSyncService.shared.activate()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        PhoneSyncService.shared.pushRoutines(store.routines)
      }
    }
    .fullScreenCover(item: $activeRoutine) { routine in
      WorkoutSessionView(routine: routine) {
        PhoneSyncService.shared.pushSessionEnd(routineId: routine.id)
        store.finishSession()
        activeRoutine = nil
      }
      .environment(store)
    }
  }

  private func startWorkout(routine: WorkoutRoutine) {
    store.startSession(routine: routine)
    activeRoutine = routine
    PhoneSyncService.shared.pushSessionStart(routine)
  }
}

