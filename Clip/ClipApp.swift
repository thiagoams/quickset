import SwiftUI

/// QuickSet Clip — same session + celebration UI as the full app.
/// Watch / HealthKit / Live Activity / MusicKit / iCloud are stubbed or disabled.
@main
struct QuickSetClipApp: App {
  @State private var store = WorkoutStore()
  @StateObject private var health = HealthKitManager()

  init() {
    UserDefaults.standard.register(defaults: [
      AppPreferenceKey.restNotificationsEnabled: false,
      AppPreferenceKey.hapticsEnabled: true,
      AppPreferenceKey.soundEnabled: true,
      AppPreferenceKey.characterEnabled: true,
      AppPreferenceKey.iCloudSyncEnabled: false,
    ])
  }

  var body: some Scene {
    WindowGroup {
      ClipRootView()
        .environment(store)
        .environmentObject(health)
        .preferredColorScheme(.dark)
        .tint(.white)
        // Keep the native home indicator visible (same as the full app workout cover).
        .persistentSystemOverlays(.visible)
        .background(ClearHostingBackground())
        .onAppear { WindowChromeClearer.clearOpaqueBackgrounds() }
    }
  }
}

struct ClipRootView: View {
  @Environment(WorkoutStore.self) private var store
  @State private var demoRoutine = ClipDemoRoutine.routine
  @State private var runID = UUID()
  @State private var showGetFullApp = false
  @State private var didSeed = false

  var body: some View {
    WorkoutSessionView(
      routine: demoRoutine,
      initiallyStarted: true,
      announceStart: true,
      onBegin: {
        ensureLiveSession()
      },
      onEnd: {
        store.finishSession()
      },
      onFinish: { _ in
        // END confirmed (or session dismissed) → close out and show download CTA.
        store.finishSession()
        showGetFullApp = true
      },
      onComplete: {
        // Celebration "Done" → same CTA.
        store.finishSession()
        showGetFullApp = true
      },
      showsBackButton: false
    )
    .id(runID)
    .environment(store)
    .fullScreenCover(isPresented: $showGetFullApp) {
      ClipGetFullAppView(onTrainAgain: {
        showGetFullApp = false
        restartDemo()
      })
      .preferredColorScheme(.dark)
    }
    .onAppear { seedDemoSession() }
  }

  /// Make sure the store holds the fixed demo routine and a live `activeSession`.
  /// Without `activeSession`, `logSet` is a no-op → set dots / HP never move.
  private func seedDemoSession() {
    guard !didSeed else {
      ensureLiveSession()
      return
    }
    didSeed = true

    let demo = ClipDemoRoutine.routine
    store.discardActiveSession()

    // Drop any old "Push Demo" with random UUIDs from earlier Clip builds.
    store.routines.removeAll { $0.name == demo.name || $0.id == demo.id }
    store.addRoutine(demo)
    demoRoutine = demo
    store.startSession(routine: demo)
  }

  private func ensureLiveSession() {
    let demo = demoRoutine
    if store.routines.contains(where: { $0.id == demo.id }) == false {
      store.addRoutine(demo)
    }
    if store.activeSession?.routineId != demo.id {
      store.discardActiveSession()
      store.startSession(routine: demo)
    }
  }

  private func restartDemo() {
    let demo = ClipDemoRoutine.routine
    store.discardActiveSession()
    if store.routines.contains(where: { $0.id == demo.id }) == false {
      store.addRoutine(demo)
    }
    demoRoutine = demo
    store.startSession(routine: demo)
    runID = UUID()
  }
}
