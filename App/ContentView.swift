import SwiftUI

private enum AppTab: Hashable {
  case home, history, settings
}

struct ContentView: View {
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(AppPreferenceKey.onboardingCompleted) private var onboardingCompleted = false
  @State private var store = WorkoutStore()
  @StateObject private var hkManager = HealthKitManager()
  @State private var presentedWorkout: PresentedWorkout?
  @State private var showWorkoutUI = false
  @State private var selectedTab: AppTab = .home
  @State private var morphingRoutineID: UUID?
  @State private var morphActive = false
  @State private var morphProgress: CGFloat = 0
  @State private var cardFrames: [UUID: CGRect] = [:]

  private var workoutMorphAnimation: Animation {
    .spring(response: 0.28, dampingFraction: 0.62)
  }

  var body: some View {
    Group {
      if onboardingCompleted {
        mainApp
      } else {
        OnboardingView {
          Task { await finishOnboarding() }
        }
        .environment(store)
        .environmentObject(hkManager)
      }
    }
  }

  private var mainApp: some View {
    ZStack {
      TabView(selection: $selectedTab) {
        HomeViewNew(
          store: store,
          onStart: startWorkout(routine:),
          onOpen: openWorkout(routine:),
          onShowHistory: { selectedTab = .history },
          onResumeSession: resumeWorkout,
          onEndSession: endActiveSessionFromHome,
          morphingRoutineID: morphingRoutineID,
          morphProgress: morphProgress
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
      .allowsHitTesting(!showWorkoutUI && !morphActive)
      .onPreferenceChange(WorkoutCardFrameKey.self) { cardFrames = $0 }

      if let presented = presentedWorkout {
        workoutOverlay(presented)
      }
    }
    // Keep the home indicator always on — iOS auto-hides it (`.automatic`) and on
    // pure black + Liquid Glass tab bar it can look like it never appears.
    .persistentSystemOverlays(.visible)
    .environment(store)
    .environmentObject(hkManager)
    .onAppear { _ = WorkoutLiveActivityController.shared }
    .task {
      // CloudSyncService.shared.bind(store: store)
      // Defer Watch sync so the UI paints first on physical devices (WC can block on launch).
      try? await Task.sleep(for: .milliseconds(400))
      PhoneSyncService.shared.bind { store.routines }
      PhoneSyncService.shared.activate()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        PhoneSyncService.shared.pushRoutines(store.routines)
        // CloudSyncService.shared.refreshFromCloud()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if store.activeSession == nil {
        store.startSession(routine: routine)
      }
      hkManager.resetLiveMetrics()
      if presentedWorkout == nil {
        presentWorkout(
          PresentedWorkout(routine: routine, startsActive: true, announceStart: true),
          animated: false
        )
      }
      WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let payload = note.object as? SessionEndPayload else { return }
      guard store.activeSession?.routineId == payload.routineId else { return }
      let start = store.activeSession?.startDate
      let end = Date()
      store.finishSession(activeCalories: payload.activeCalories ?? hkManager.activeCalories)
      hkManager.stopWorkout()
      presentedWorkout = nil
      showWorkoutUI = false
      morphActive = false
      morphingRoutineID = nil
      WorkoutLiveActivityController.shared.end()
      if let start {
        Task { await backfillCaloriesIfNeeded(start: start, end: end) }
      }
    }
    .onChange(of: store.routines.map(\.id)) { _, ids in
      if let presented = presentedWorkout, !ids.contains(presented.routine.id) {
        leaveDeletedRoutine(presented.routine.id)
      } else if let sessionId = store.activeSession?.routineId, !ids.contains(sessionId) {
        leaveDeletedRoutine(sessionId)
      }
    }
  }

  private func workoutOverlay(_ presented: PresentedWorkout) -> some View {
    let t = reduceMotion ? (showWorkoutUI ? 0 : 1) : morphProgress
    return GeometryReader { proxy in
      let rect = interpolatedRect(
        full: proxy.size,
        card: localizedCardFrame(for: presented.routine.id, in: proxy),
        progress: t
      )
      ZStack {
        Color.routineGreen
        WorkoutSessionView(
          routine: presented.routine,
          initiallyStarted: presented.startsActive,
          announceStart: presented.announceStart,
          isForeground: showWorkoutUI,
          onBegin: { beginWorkout(routine: presented.routine) },
          onEnd: {
            endWorkout(routineId: presented.routine.id)
          },
          onFinish: { didStart in
            dismissWorkout(keepAlive: didStart)
          },
          onComplete: {
            endWorkout(routineId: presented.routine.id)
            dismissWorkout(keepAlive: false)
          },
          onInteractiveDismissProgress: { progress in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
              morphActive = true
              morphProgress = progress
            }
          },
          onInteractiveDismissEnd: { shouldDismiss in
            if shouldDismiss {
              dismissWorkout(keepAlive: store.activeSession?.routineId == presented.routine.id)
            } else {
              withAnimation(workoutMorphAnimation) {
                morphProgress = 0
              }
            }
          }
        )
        .id(presented.routine.id)
        .persistentSystemOverlays(.visible)
        .environment(store)
        .environmentObject(hkManager)
        .opacity(max(CGFloat(0), CGFloat(1) - t * 1.25))
      }
      .frame(width: rect.width, height: rect.height)
      .clipShape(RoundedRectangle(cornerRadius: 4 * t, style: .continuous))
      .position(x: rect.midX, y: rect.midY)
      .opacity(overlayChromeOpacity(t))
    }
    .ignoresSafeArea()
    .allowsHitTesting(showWorkoutUI && t < 0.2)
    .zIndex(showWorkoutUI || morphActive ? 1 : 0)
    .opacity(showWorkoutUI || morphActive ? 1 : 0)
  }

  private func localizedCardFrame(for id: UUID, in proxy: GeometryProxy) -> CGRect {
    let origin = proxy.frame(in: .global)
    if let card = cardFrames[id], card.width > 8, card.height > 8 {
      return CGRect(
        x: card.minX - origin.minX,
        y: card.minY - origin.minY,
        width: card.width,
        height: card.height
      )
    }
    return CGRect(x: 16, y: proxy.size.height * 0.36, width: proxy.size.width - 32, height: 140)
  }

  private func interpolatedRect(full: CGSize, card: CGRect, progress t: CGFloat) -> CGRect {
    let clamped = min(1, max(0, t))
    return CGRect(
      x: card.minX * clamped,
      y: card.minY * clamped,
      width: full.width + (card.width - full.width) * clamped,
      height: full.height + (card.height - full.height) * clamped
    )
  }

  private func overlayChromeOpacity(_ t: CGFloat) -> CGFloat {
    if showWorkoutUI { return 1 }
    if t < 0.6 { return 1 }
    return max(0, 1 - (t - 0.6) / 0.4)
  }

  private func finishOnboarding() async {
    await hkManager.requestAuthorization()
    await AppPermissions.requestNotifications()
    PhoneSyncService.shared.bind { store.routines }
    PhoneSyncService.shared.activate()
    PhoneSyncService.shared.pushRoutines(store.routines)
    PhoneSyncService.shared.pushPreferences()
    onboardingCompleted = true
  }

  /// Green routine card — open the screen in preview (not tracking yet).
  private func openWorkout(routine: WorkoutRoutine) {
    let isActive = store.activeSession?.routineId == routine.id
    presentWorkout(PresentedWorkout(routine: routine, startsActive: isActive))
  }

  /// Blue home tile — resume if anything is live; otherwise start the next routine.
  private func startWorkout(routine: WorkoutRoutine) {
    if store.activeSession != nil {
      resumeWorkout()
      return
    }
    beginWorkout(routine: routine)
    presentWorkout(PresentedWorkout(routine: routine, startsActive: true, announceStart: true))
  }

  private func resumeWorkout() {
    guard let session = store.activeSession else { return }
    let routine = store.routines.first(where: { $0.id == session.routineId })
      ?? WorkoutRoutine(id: session.routineId, name: session.routineName, exercises: [])
    presentWorkout(PresentedWorkout(routine: routine, startsActive: true))
  }

  private func endActiveSessionFromHome() {
    if let session = store.activeSession {
      endWorkout(routineId: session.routineId)
    }
    dismissWorkout(keepAlive: false)
  }

  private func presentWorkout(_ presented: PresentedWorkout, animated: Bool = true) {
    let useMorph = animated && !reduceMotion
    if useMorph {
      morphActive = true
      morphingRoutineID = presented.routine.id
      presentedWorkout = presented
      showWorkoutUI = true
      morphProgress = 1
      DispatchQueue.main.async {
        withAnimation(workoutMorphAnimation) {
          morphProgress = 0
        }
      }
    } else {
      morphActive = false
      morphingRoutineID = nil
      morphProgress = 0
      presentedWorkout = presented
      showWorkoutUI = true
    }
  }

  private func dismissWorkout(keepAlive: Bool) {
    guard showWorkoutUI || presentedWorkout != nil else { return }
    let useMorph = !reduceMotion && presentedWorkout != nil
    if useMorph {
      morphActive = true
      withAnimation(workoutMorphAnimation) {
        morphProgress = 1
        showWorkoutUI = false
      } completion: {
        morphActive = false
        morphingRoutineID = nil
        morphProgress = 1
        if !keepAlive {
          presentedWorkout = nil
        }
      }
    } else {
      showWorkoutUI = false
      morphActive = false
      morphingRoutineID = nil
      morphProgress = 0
      if !keepAlive {
        presentedWorkout = nil
      }
    }
  }

  private func beginWorkout(routine: WorkoutRoutine) {
    if let existing = store.activeSession, existing.routineId != routine.id {
      endWorkout(routineId: existing.routineId)
    }
    store.startSession(routine: routine)
    // Watch owns the HealthKit workout (optical HR + Fitness zones).
    // Falls back to a local iPhone session only if startWatchApp fails.
    hkManager.startWorkout()
    PhoneSyncService.shared.pushSessionStart(routine)
    WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
  }

  private func endWorkout(routineId: UUID) {
    let start = store.activeSession?.startDate
    let calories = hkManager.activeCalories
    PhoneSyncService.shared.pushSessionEnd(routineId: routineId, activeCalories: calories)
    store.finishSession(activeCalories: calories)
    hkManager.stopWorkout()
    WorkoutLiveActivityController.shared.end()
    if let start {
      Task { await backfillCaloriesIfNeeded(start: start, end: Date()) }
    }
  }

  /// Watch owns HealthKit energy — after it finishes saving, pull kcal into History.
  private func backfillCaloriesIfNeeded(start: Date, end: Date) async {
    try? await Task.sleep(for: .seconds(2.5))
    guard let kcal = await hkManager.activeEnergy(from: start.addingTimeInterval(-30), to: end.addingTimeInterval(30))
    else { return }
    await MainActor.run {
      store.updateLatestSessionCalories(kcal, matchingStart: start)
    }
  }

  /// Routine was removed while its session screen was still up (or a live session
  /// belonged to it). Drop the UI and discard any in-progress workout.
  private func leaveDeletedRoutine(_ routineId: UUID) {
    if store.activeSession?.routineId == routineId {
      PhoneSyncService.shared.pushSessionEnd(routineId: routineId)
      store.discardActiveSession()
    }
    hkManager.stopWorkout()
    WorkoutLiveActivityController.shared.end()
    presentedWorkout = nil
    showWorkoutUI = false
    morphActive = false
    morphingRoutineID = nil
    morphProgress = 0
  }
}

private struct PresentedWorkout: Identifiable {
  let routine: WorkoutRoutine
  let startsActive: Bool
  var announceStart: Bool = false
  var id: UUID { routine.id }
}
