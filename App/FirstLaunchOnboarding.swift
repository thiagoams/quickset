import SwiftUI

private enum FirstLaunchPhase: Equatable {
  case intro
  case choose
  case health
}

/// First launch: the tuned intro, then the setup home on the real store.
struct FirstLaunchOnboarding: View {
  var onFinish: () -> Void

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var health: HealthKitManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var motion = OnboardingMotion()
  /// Simple, Reps and Weight advance on their own. Hero keeps Continue.
  @State private var demo = OnboardingDemo(
    continueVisible: [
      IntroOnboardingStep.simple.rawValue: false,
      IntroOnboardingStep.reps.rawValue: false,
      IntroOnboardingStep.weight.rawValue: false,
    ]
  )
  @State private var step = IntroOnboardingStep.hero
  @State private var phase = FirstLaunchPhase.intro
  @State private var choice: RoutineChoice?
  @State private var isFinishing = false

  var body: some View {
    ZStack {
      if phase == .intro {
        IntroOnboardingView(
          motion: $motion,
          demo: $demo,
          step: $step,
          onFinish: lift
        )
        .transition(.opacity)
      } else {
        FirstLaunchSetupHome(
          store: store,
          speech: speech,
          stage: setupStage
        )
        .transition(.opacity)
      }
    }
    .animation(.smooth(duration: reduceMotion ? 0.15 : 0.4), value: phase)
    .preferredColorScheme(.dark)
  }

  private var speech: String {
    phase == .health ? "Let’s start tracking" : "How do you train?"
  }

  private var setupStage: HomeSetupStage {
    if phase == .health {
      .connectHealth(onContinue: connect)
    } else {
      .choose(onChoose: pick)
    }
  }

  private func lift() {
    Task {
      await AppPermissions.requestNotifications()
      await MainActor.run { phase = .choose }
    }
  }

  private func pick(_ picked: RoutineChoice) {
    choice = picked
    phase = .health
  }

  private func connect() {
    guard !isFinishing else { return }
    isFinishing = true
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    Task {
      await health.requestAuthorization()
      await MainActor.run { commit() }
    }
  }

  private func commit() {
    if let program = choice?.program {
      for routine in program.makeRoutines() {
        store.addRoutine(routine)
      }
    }
    let line = choice?.program == nil
      ? "SET UP A ROUTINE, C'MON!"
      : "GIMME ME A NAME & GO LIFT"
    UserDefaults.standard.set(line, forKey: AppPreferenceKey.onboardingSpeech)
    UserDefaults.standard.set(store.routines.count, forKey: AppPreferenceKey.onboardingSpeechRoutineCount)
    UserDefaults.standard.set(true, forKey: AppPreferenceKey.healthPrepromptAnswered)
    onFinish()
  }
}

private struct FirstLaunchSetupHome: View {
  var store: WorkoutStore
  var speech: String
  var stage: HomeSetupStage

  var body: some View {
    HomeViewNew(
      store: store,
      onStart: { _ in },
      onShowHistory: {},
      speechOverride: speech,
      setupStage: stage
    )
  }
}
