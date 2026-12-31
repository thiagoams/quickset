import SwiftUI
import UserNotifications

/// First launch: one set on the workout screen, then the plan, Apple Health and Home.
struct FirstLaunchOnboarding: View {
  /// From Settings: always with the Watch, and nothing is saved on this phone.
  var isRehearsal = false
  var onFinish: () -> Void

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var health: HealthKitManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var hasWatch = false
  /// The first set is still on screen, also while it leaves.
  @State private var showsFirstSet = true
  @State private var showsPlan = false
  @State private var isAskingHealth = false
  @State private var avatar: CGRect?
  @State private var bench: SetTarget?
  @State private var choice: RoutineChoice?
  @State private var isFinishing = false

  var body: some View {
    NavigationStack {
      ZStack {
        if showsPlan {
          OnboardingPlanScreen(
            isAskingHealth: isAskingHealth,
            delay: reduceMotion ? 0.1 : 0.4,
            onChoose: pick,
            onConnect: connect,
            onAvatar: { avatar = $0 }
          )
        }
        if showsFirstSet {
          FirstSetOnboarding(
            hasWatch: hasWatch,
            landing: avatar,
            onLeave: { set in
              bench = set
              showsPlan = true
            },
            onLanded: { showsFirstSet = false }
          )
        }
      }
      .toolbar(showsPlan ? .hidden : .visible, for: .navigationBar)
    }
    .preferredColorScheme(.dark)
    .onAppear {
      // White clock over the scene, as in the workout.
      StatusBarAppearance.setHomeChromeVisible(false)
      PhoneSyncService.shared.activate()
      findWatch()
    }
    .onDisappear { StatusBarAppearance.setHomeChromeVisible(true) }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetWatchAvailability)) { _ in findWatch() }
  }

  private func findWatch() {
    hasWatch = isRehearsal || PhoneSyncService.isWatchPaired
  }

  private func pick(_ picked: RoutineChoice) {
    guard !isAskingHealth else { return }
    choice = picked
    withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.4)) { isAskingHealth = true }
  }

  private func connect() {
    guard !isFinishing else { return }
    isFinishing = true
    introHaptic(.light)
    Task {
      await health.requestAuthorization()
      await turnOffUnaskedAlerts()
      commit()
    }
  }

  /// Without the permission, the switch in Settings would be on and do nothing.
  private func turnOffUnaskedAlerts() async {
    guard !isRehearsal else { return }
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    if settings.authorizationStatus == .notDetermined {
      UserDefaults.standard.set(false, forKey: AppPreferenceKey.restNotificationsEnabled)
    }
  }

  private func commit() {
    if let program = choice?.program {
      for routine in program.makeRoutines(bench: bench) {
        store.addRoutine(routine)
      }
    }
    if !isRehearsal {
      let line = choice?.program == nil
        ? "SET UP A ROUTINE, C'MON!"
        : "GIMME A NAME & GO LIFT"
      UserDefaults.standard.set(line, forKey: AppPreferenceKey.onboardingSpeech)
      UserDefaults.standard.set(store.routines.count, forKey: AppPreferenceKey.onboardingSpeechRoutineCount)
      UserDefaults.standard.set(true, forKey: AppPreferenceKey.healthPrepromptAnswered)
    }
    onFinish()
  }
}

#if DEBUG
/// The whole first launch from Settings, on a store that is thrown away.
struct FirstLaunchRehearsal: View {
  var onClose: () -> Void

  @State private var store = WorkoutStore(sandbox: [])

  var body: some View {
    FirstLaunchOnboarding(isRehearsal: true, onFinish: onClose)
      .environment(store)
  }
}
#endif
