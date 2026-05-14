import SwiftUI

struct ContentView: View {
  @State private var store = WorkoutStore()
  @State private var activeRoutine: WorkoutRoutine?

  var body: some View {
    ZStack {
      TabView {
        HomeView(onStart: { routine in
          store.startSession(routine: routine)
          activeRoutine = routine
        })
        .tabItem { Label("Home", systemImage: "house.fill") }

        HistoryView()
          .tabItem { Label("History", systemImage: "clock") }

        SettingsView()
          .tabItem { Label("Settings", systemImage: "gearshape") }
      }
      .tint(.blue)
    }
    .environment(store)
    .fullScreenCover(item: $activeRoutine) { routine in
      WorkoutSessionView(routine: routine) {
        store.finishSession()
        activeRoutine = nil
      }
      .environment(store)
    }
  }
}
