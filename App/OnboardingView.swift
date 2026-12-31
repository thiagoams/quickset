import SwiftUI
import UIKit
import UserNotifications

private enum OnboardingStep: Int, CaseIterable {
  case welcome
  case routine
  case loading

  var previous: OnboardingStep? {
    guard self == .routine else { return nil }
    return .welcome
  }
}

/// First-launch flow: welcome, character, a starting workout, then Health + alerts.
struct OnboardingView: View {
  var onFinish: () -> Void

  @Environment(WorkoutStore.self) private var store

  @State private var step: OnboardingStep = .loading
  @State private var routineChoice: RoutineChoice = .abc
  @State private var onboardingRoutineIDs: [UUID] = []
  @State private var dotCount = 1
  @State private var loadProgress: CGFloat = 0
  @State private var dragOffset: CGFloat = 0
  @State private var pageWidth: CGFloat = 1

  var body: some View {
    ZStack {
      (step == .loading ? Self.loaderGreen : Color.black)
        .ignoresSafeArea()

      if step == .loading {
        loadingPage
      } else {
        GeometryReader { geo in
          HStack(spacing: 0) {
            welcomePage
              .padding(.horizontal, 24)
              .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            routinePage
              .padding(.horizontal, 24)
              .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
          }
          .offset(x: (step == .routine ? -geo.size.width : 0) + dragOffset)
          .simultaneousGesture(carouselDrag)
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self) { proxy in
          proxy.size.width
        } action: { width in
          pageWidth = max(width, 1)
        }
        .overlay(alignment: .topLeading) {
          if step == .routine {
            Button {
              goBack(to: .welcome)
            } label: {
              Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .padding(.leading, 8)
            .accessibilityLabel("Back")
          }
        }
      }
    }
    .preferredColorScheme(.dark)
  }

  private var carouselDrag: some Gesture {
    DragGesture(minimumDistance: 16, coordinateSpace: .local)
      .onChanged { value in
        let dx = value.translation.width
        let dy = value.translation.height
        guard abs(dx) > abs(dy) else { return }
        if step == .welcome, dx > 0 {
          dragOffset = dx * 0.28
        } else if step == .routine, dx < 0 {
          dragOffset = dx * 0.28
        } else {
          dragOffset = dx
        }
      }
      .onEnded { value in
        let dx = value.translation.width
        let predicted = value.predictedEndTranslation.width
        let threshold = pageWidth * 0.22
        withAnimation(.smooth(duration: 0.45, extraBounce: 0)) {
          if step == .welcome, dx < -threshold || predicted < -pageWidth * 0.35 {
            step = .routine
          } else if step == .routine, dx > threshold || predicted > pageWidth * 0.35 {
            removeOnboardingRoutines()
            step = .welcome
          }
          dragOffset = 0
        }
      }
  }

  // MARK: - Welcome

  private var welcomePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Color.clear
        .frame(height: 44)
      ZStack(alignment: .topTrailing) {
        CharacterGIFArt(name: "CharacterRest3", fit: true)
          .frame(maxWidth: .infinity)
          .frame(height: 280)
          .accessibilityLabel("Character bench pressing")
        Image("BestForWatch")
          .resizable()
          .scaledToFit()
          .frame(width: 108, height: 108)
          .rotationEffect(.degrees(-8))
          .offset(x: 8, y: -6)
          .accessibilityLabel("Buzzes your wrist")
      }
      .padding(.top, 12)

      Text("Don't waste a\nfucking second in\nthe gym")
        .font(.system(size: 40, weight: .black, design: .rounded))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)

      Text("Set the timer.\nIt buzzes, you move.\nSay bye to the suckers who stay.")
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.85))
        .padding(.top, 16)

      Spacer(minLength: 24)

      QSGlassButton(title: "Let's Go", systemImage: "dumbbell.fill", tint: Color.brand, ink: .white) {
        playOnboardingButtonHaptic()
        go(to: .routine)
      }
      .padding(.bottom, 20)
    }
  }

  // MARK: - Routine

  private var routinePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Color.clear
        .frame(height: 44)

      Text("How do you\ntrain?")
        .font(.system(size: 40, weight: .black, design: .rounded))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      Text("Choose your template, edit weights later.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.top, 8)

      ScrollView {
        VStack(spacing: 10) {
          ForEach(RoutineChoice.allCases) { choice in
            Button {
              routineChoice = choice
            } label: {
              routineChoiceRow(choice)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice == routineChoice ? .isSelected : AccessibilityTraits())
          }
        }
        .padding(.top, 20)
      }

      primaryButton("Continue") {
        playOnboardingButtonHaptic()
        confirmRoutineChoice()
      }
      .padding(.bottom, 20)
    }
  }

  private var loadingPage: some View {
    ZStack(alignment: .topLeading) {
      CharacterGIFArt(name: "CharacterRest3")
            .scaleEffect(1.15, anchor: .bottomLeading)
        .offset(y: 155)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityLabel("Character bench pressing")

      VStack(alignment: .leading, spacing: 16) {
        GeometryReader { geo in
          Capsule()
            .fill(Color.black.opacity(0.50))
            .overlay(alignment: .leading) {
              Capsule()
                    .fill(Color(red: 238/255, green: 127/255, blue: 98/255))
                .frame(width: max(8, geo.size.width * loadProgress))
            }
        }
        .frame(height: 16)
        VStack(alignment: .leading, spacing: -10) {
          Text("Trying to find")
          Text("the will to")
          Text("continue\(String(repeating: ".", count: dotCount))")
        }
        .font(.system(size: 48, weight: .black, design: .rounded).leading(.tight))
        .foregroundStyle(.black)
        .fixedSize(horizontal: false, vertical: true)
        Text("(also, technically, loading the app)")
          .font(.system(size: 16, weight: .semibold, design: .rounded))
          .foregroundStyle(.black.opacity(0.75))
      }
      .padding(.horizontal, 24)
      .padding(.top, 12)
    }
    .task {
      withAnimation(.linear(duration: 5)) { loadProgress = 1 }
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      let pulse = UIImpactFeedbackGenerator(style: .rigid)
      if hapticsOn { pulse.prepare() }
      while !Task.isCancelled {
        if hapticsOn {
          pulse.impactOccurred(intensity: 0.85)
          pulse.prepare()
        }
        try? await Task.sleep(for: .milliseconds(280))
        guard !Task.isCancelled else { return }
        dotCount = dotCount % 3 + 1
      }
    }
  }

  private static let loaderGreen = Color(red: 0, green: 1, blue: 161.0 / 255.0)

  // MARK: - Pieces

  private func routineChoiceRow(_ choice: RoutineChoice) -> some View {
    let selected = choice == routineChoice
    let ink: Color = selected ? .black : .white
    let detail: Color = selected ? .black.opacity(0.72) : .white.opacity(0.62)

    return HStack(alignment: .center, spacing: 14) {
      Image(systemName: selected ? "circle.inset.filled" : "circle")
        .font(.title3)
        .foregroundStyle(ink.opacity(selected ? 1 : 0.7))

      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .center, spacing: 8) {
          Text(choice.title)
            .font(.system(size: 22, weight: .black, design: .rounded))
            .foregroundStyle(ink)
          Spacer(minLength: 8)
          if choice == .abc {
            Text("RECOMMENDED")
              .font(.system(size: 11, weight: .black, design: .rounded))
              .foregroundStyle(.black)
              .padding(.horizontal, 8)
              .padding(.vertical, 5)
              .background(Color.brandYellow, in: Capsule())
          }
        }
        if let cadence = choice.cadence {
          Text(cadence)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(detail)
        }
        Text(choice.blurb)
          .font(.system(size: 13, weight: .bold, design: .rounded))
          .foregroundStyle(detail)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .frame(minHeight: 108)
    .background(
      selected ? Color.routineGreen : Color.white.opacity(0.08),
      in: RoundedRectangle(cornerRadius: 26, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 26, style: .continuous)
        .strokeBorder(selected ? Color.black.opacity(0.2) : Color.white.opacity(0.12), lineWidth: 3)
    }
  }

  private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
    QSGlassButton(title: title, tint: Color.brand, ink: .white, action: action)
  }

  private func go(to next: OnboardingStep) {
    withAnimation(.smooth(duration: 0.45, extraBounce: 0)) {
      dragOffset = 0
      step = next
    }
  }

  private func playOnboardingButtonHaptic() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    let impact = UIImpactFeedbackGenerator(style: .heavy)
    impact.prepare()
    impact.impactOccurred(intensity: 1)
  }

  private func goBack(to previous: OnboardingStep) {
    if previous == .welcome {
      removeOnboardingRoutines()
    }
    go(to: previous)
  }

  private func presentPermissionsThenLoad() {
    let speech = routineChoice.program == nil
      ? "SET UP A ROUTINE, C'MON!"
      : "GIMME A NAME & GO LIFT"
    UserDefaults.standard.set(speech, forKey: AppPreferenceKey.onboardingSpeech)
    UserDefaults.standard.set(store.routines.count, forKey: AppPreferenceKey.onboardingSpeechRoutineCount)
    Task {
      await AppPermissions.requestNotifications()
      await MainActor.run { step = .loading }
      try? await Task.sleep(for: .seconds(5))
      await MainActor.run { onFinish() }
    }
  }

  private func removeOnboardingRoutines() {
    for id in onboardingRoutineIDs {
      store.deleteRoutine(id: id)
    }
    onboardingRoutineIDs = []
    PhoneSyncService.shared.pushRoutines(store.routines)
  }

  private func confirmRoutineChoice() {
    if let program = routineChoice.program {
      adopt(program)
    } else {
      removeOnboardingRoutines()
      presentPermissionsThenLoad()
    }
  }

  private func adopt(_ program: StarterProgram) {
    removeOnboardingRoutines()
    let created = program.makeRoutines()
    for routine in created {
      store.addRoutine(routine)
    }
    onboardingRoutineIDs = created.map(\.id)
    PhoneSyncService.shared.pushRoutines(store.routines)
    presentPermissionsThenLoad()
  }
}

enum RoutineChoice: String, CaseIterable, Identifiable {
  case ab
  case abc
  case custom

  var id: String { rawValue }

  var title: String {
    switch self {
    case .ab: return "A / B"
    case .abc: return "A / B / C"
    case .custom: return "I’ll build my own"
    }
  }

  var cadence: String? {
    program?.cadence
  }

  var blurb: String {
    switch self {
    case .ab: return "BASIC UPPER | BASIC LOWER"
    case .abc: return "PUSH | PULL | LEGS"
    case .custom: return "START FROM A BLANK WORKOUT\nYou can add more later."
    }
  }

  var program: StarterProgram? {
    switch self {
    case .ab: return .ab
    case .abc: return .abc
    case .custom: return nil
    }
  }
}

/// Two starter splits: A/B (2 routines) or A/B/C (3 routines) for ~3 sessions a week.
enum StarterProgram: String, CaseIterable, Identifiable {
  case ab
  case abc

  var id: String { rawValue }

  var title: String {
    switch self {
    case .ab: return "A / B"
    case .abc: return "A / B / C"
    }
  }

  var cadence: String {
    switch self {
    case .ab: return "2 WORKOUTS"
    case .abc: return "3 WORKOUTS"
    }
  }

  var days: [(name: String, lifts: [String])] {
    switch self {
    case .ab:
      return [
        ("Upper", ["Bench Press", "Overhead Press", "Barbell Row", "Lat Pulldown", "Curl"]),
        ("Lower", ["Squat", "RDL", "Lunge", "Leg Curl", "Calf Raise"]),
      ]
    case .abc:
      return [
        ("Push", ["Bench Press", "Overhead Press", "Incline Press", "Lateral Raise", "Tricep"]),
        ("Pull", ["Deadlift", "Lat Pulldown", "Row", "Curl", "Face Pull"]),
        ("Legs", ["Squat", "RDL", "Lunge", "Leg Curl", "Calf Raise"]),
      ]
    }
  }

  /// `bench` is the set logged in the onboarding. Bench Press starts from it.
  func makeRoutines(bench: SetTarget? = nil) -> [WorkoutRoutine] {
    days.map { day in
      WorkoutRoutine(
        name: day.name,
        exercises: day.lifts.map { lift in
          let start = lift == "Bench Press" ? bench : nil
          return ExerciseTemplate(
            name: lift,
            targetSets: 3,
            targetReps: start?.reps ?? 10,
            targetWeightKg: start?.weightKg ?? 16,
            restSeconds: 90
          )
        }
      )
    }
  }
}

enum AppPermissions {
  static func requestNotifications() async {
    let center = UNUserNotificationCenter.current()
    _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
  }
}

#Preview {
  OnboardingView(onFinish: {})
    .environment(WorkoutStore())
    .environmentObject(HealthKitManager())
}
