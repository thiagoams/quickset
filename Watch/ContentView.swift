import SwiftUI

enum AppRoute: Hashable {
  case setEntry
  case restTimer
}

struct ContentView: View {
  @State private var store = WorkoutStore()
  @State private var timerManager = RestTimerManager()
  @State private var path: [AppRoute] = []
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack(path: $path) {
      SessionView(path: $path)
        .navigationDestination(for: AppRoute.self) { route in
          switch route {
          case .setEntry:
            SetEntryView(path: $path)
          case .restTimer:
            RestTimerView(path: $path)
          }
        }
    }
    .environment(store)
    .environment(timerManager)
    .onChange(of: scenePhase) { _, newPhase in
      if newPhase == .active {
        timerManager.checkOnForeground()
      }
    }
  }
}
