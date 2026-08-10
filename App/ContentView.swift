import SwiftUI

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var store = WorkoutStore()
  @StateObject private var hkManager = HealthKitManager()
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
    .environmentObject(hkManager)
    .task {
      // Defer sync so the UI paints first on physical devices (WC can block on launch).
      try? await Task.sleep(for: .milliseconds(400))
      PhoneSyncService.shared.bind { store.routines }
      PhoneSyncService.shared.activate()
    }
    .task {
      // Runs in its own concurrent task so the HealthKit permission sheet
      // (which blocks until the user responds) can never delay WatchConnectivity.
      await hkManager.requestAuthorization()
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
        hkManager.stopWorkout()
        activeRoutine = nil
      }
      .environment(store)
      .environmentObject(hkManager)
    }
  }

  private func startWorkout(routine: WorkoutRoutine) {
    store.startSession(routine: routine)
    activeRoutine = routine
    hkManager.startWorkout()
    PhoneSyncService.shared.pushSessionStart(routine)
  }
}

