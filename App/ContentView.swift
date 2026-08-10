import SwiftUI

private enum AppTab: Hashable {
  case home, history, settings
}

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var store = WorkoutStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var presentedWorkout: PresentedWorkout?
  @State private var selectedTab: AppTab = .home

  var body: some View {
    TabView(selection: $selectedTab) {
      HomeViewNew(
        store: store,
        onStart: startWorkout(routine:),
        onOpen: openWorkout(routine:),
        onShowHistory: { selectedTab = .history }
      )
        .tabItem { Label("Home", systemImage: "house.fill") }
        .tag(AppTab.home)

      HistoryView()
        .tabItem { Label("History", systemImage: "clock") }
        .tag(AppTab.history)

      SettingsView()
        .tabItem { Label("Settings", systemImage: "gearshape") }
        .tag(AppTab.settings)
    }
    .tint(.brand)
    // Keep the home indicator always on — iOS auto-hides it (`.automatic`) and on
    // pure black + Liquid Glass tab bar it can look like it never appears.
    .persistentSystemOverlays(.visible)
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
    .fullScreenCover(item: $presentedWorkout) { presented in
      WorkoutSessionView(
        routine: presented.routine,
        initiallyStarted: presented.startsActive,
        onBegin: { beginWorkout(routine: presented.routine) },
        onFinish: { didStart in
          if didStart {
            endWorkout(routineId: presented.routine.id)
          }
          presentedWorkout = nil
        }
      )
      .persistentSystemOverlays(.visible)
      .environment(store)
      .environmentObject(hkManager)
    }
  }

  /// Green routine card — open the screen in preview (not tracking yet).
  private func openWorkout(routine: WorkoutRoutine) {
    presentedWorkout = PresentedWorkout(routine: routine, startsActive: false)
  }

  /// Blue home tile — open already started.
  private func startWorkout(routine: WorkoutRoutine) {
    beginWorkout(routine: routine)
    presentedWorkout = PresentedWorkout(routine: routine, startsActive: true)
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    store.startSession(routine: routine)
    hkManager.startWorkout()
    // Bring Watch app to the front as the active workout (HKWorkoutSession handoff).
    hkManager.launchWatchAppForWorkout()
    PhoneSyncService.shared.pushSessionStart(routine)
  }

  private func endWorkout(routineId: UUID) {
    let calories = hkManager.activeCalories
    PhoneSyncService.shared.pushSessionEnd(routineId: routineId)
    store.finishSession(activeCalories: calories)
    hkManager.stopWorkout()
  }
}

private struct PresentedWorkout: Identifiable {
  let routine: WorkoutRoutine
  let startsActive: Bool
  var id: UUID { routine.id }
}
