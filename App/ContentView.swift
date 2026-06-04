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
          PhoneSyncService.shared.pushSessionStart(routine)
        })
        .tabItem { Label("Home", systemImage: "house.fill") }

        HistoryView()
          .tabItem { Label("History", systemImage: "clock") }

        SettingsView()
          .tabItem { Label("Settings", systemImage: "gearshape") }
      }
      .tint(.brand)
    }
    .environment(store)
    .onAppear { PhoneSyncService.shared.activate() }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if activeRoutine?.id == routine.id { return }
      if activeRoutine != nil { store.finishSession() }
      store.ensureRoutineFromRemote(routine)
      store.startSession(routine: routine)
      activeRoutine = routine
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let rid = note.object as? UUID else { return }
      guard activeRoutine?.id == rid else { return }
      store.finishSession()
      activeRoutine = nil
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
}

