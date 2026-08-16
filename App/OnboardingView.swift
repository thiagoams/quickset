import SwiftUI
import UserNotifications

private enum OnboardingStep: Int, CaseIterable {
  case welcome
  case character
  case routine
  case permissions

  var previous: OnboardingStep? {
    OnboardingStep(rawValue: rawValue - 1)
  }
}

/// First-launch flow: welcome, character, a starting workout, then Health + alerts.
struct OnboardingView: View {
  var onFinish: () -> Void

  @Environment(WorkoutStore.self) private var store
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
  @AppStorage(AppPreferenceKey.characterCategory) private var characterCategory = CharacterDefaults.category

  @State private var step: OnboardingStep = .welcome
  @State private var draftName = ""
  @State private var draftCatchphrase = ""
  @State private var draftCategory = ""
  @State private var routineChoice: RoutineChoice = .abc
  @State private var showBuilder = false
  @State private var isFinishing = false
  @State private var onboardingRoutineIDs: [UUID] = []

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      VStack(alignment: .leading, spacing: 0) {
        stepDots
          .padding(.top, 8)
          .padding(.bottom, 16)

        Group {
          switch step {
          case .welcome: welcomePage
          case .character: characterPage
          case .routine: routinePage
          case .permissions: permissionsPage
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      .padding(.horizontal, 24)
      .animation(.easeInOut(duration: 0.22), value: step)
    }
    .preferredColorScheme(.dark)
    .onAppear {
      draftName = characterName
      draftCatchphrase = characterCatchphrase
      draftCategory = characterCategory
    }
    .sheet(isPresented: $showBuilder) {
      RoutineFormView(onSaved: {
        onboardingRoutineIDs = store.routines.map(\.id)
        PhoneSyncService.shared.pushRoutines(store.routines)
        go(to: .permissions)
      })
      .environment(store)
    }
  }

  private var stepDots: some View {
    HStack(spacing: 12) {
      if let previous = step.previous {
        Button {
          goBack(to: previous)
        } label: {
          Image(systemName: "chevron.left")
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Back")
      }

      HStack(spacing: 8) {
        ForEach(OnboardingStep.allCases, id: \.rawValue) { item in
          Capsule()
            .fill(item == step ? Color.brand : Color.white.opacity(0.18))
            .frame(width: item == step ? 22 : 8, height: 8)
        }
      }

      Spacer()
    }
  }

  // MARK: - Welcome

  private var welcomePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("QUICKSET")
        .font(.system(size: 40, weight: .black))
        .foregroundStyle(.white)

      Text("Lift. Rest. Repeat.")
        .font(.title2.bold())
        .foregroundStyle(.white.opacity(0.9))
        .padding(.top, 8)

      Text("Strength training on iPhone and Apple Watch. Log sets, rest with a timer, and watch your character level up.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.top, 8)

      Spacer(minLength: 24)

      primaryButton("Get started") { go(to: .character) }
        .padding(.bottom, 20)
    }
  }

  // MARK: - Character

  private var characterPage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("YOUR CHARACTER")
        .font(.system(size: 32, weight: .black))
        .foregroundStyle(.white)
        .minimumScaleFactor(0.7)
        .lineLimit(1)

      Text("A name for the card on History and on your Watch. You can change this later.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.top, 8)

      VStack(spacing: 12) {
        onboardingField("Name", text: $draftName, placeholder: CharacterDefaults.name)
        onboardingField("Phrase", text: $draftCatchphrase, placeholder: CharacterDefaults.catchphrase)
        onboardingField("Category", text: $draftCategory, placeholder: CharacterDefaults.category)
      }
      .padding(.top, 24)

      Spacer(minLength: 24)

      primaryButton("Continue") {
        saveCharacter()
        go(to: .routine)
      }
      .padding(.bottom, 20)
    }
  }

  // MARK: - Routine

  private var routinePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("HOW DO YOU TRAIN?")
        .font(.system(size: 28, weight: .black))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      Text("Most people lift 3 days a week. Pick a split — QuickSet adds every workout. Edit weights later.")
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
        confirmRoutineChoice()
      }
      .padding(.bottom, 8)

      Button("I’ll add one later") {
        go(to: .permissions)
      }
      .font(.subheadline.bold())
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity)
      .padding(.bottom, 16)
    }
  }

  // MARK: - Permissions

  private var permissionsPage: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("BEFORE YOU LIFT")
        .font(.system(size: 32, weight: .black))
        .foregroundStyle(.white)
        .minimumScaleFactor(0.8)
        .lineLimit(1)

      Text("QuickSet needs a couple of permissions to track your session and ping you when rest is over.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.top, 8)

      VStack(alignment: .leading, spacing: 16) {
        permissionRow(
          icon: "heart.fill",
          tint: .red,
          title: "Apple Health",
          detail: "Heart rate, active calories, and saving workouts to Health."
        )
        permissionRow(
          icon: "bell.badge.fill",
          tint: Color.brandYellow,
          title: "Notifications",
          detail: "Alerts when your rest timer finishes — even if you leave the app."
        )
      }
      .padding(.top, 28)

      Spacer(minLength: 24)

      primaryButton(isFinishing ? "Continuing…" : "Continue") {
        guard !isFinishing else { return }
        isFinishing = true
        onFinish()
      }
      .disabled(isFinishing)
      .padding(.bottom, 8)

      Text("You can change these later in Settings.")
        .font(.caption)
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
    }
  }

  // MARK: - Pieces

  private func routineChoiceRow(_ choice: RoutineChoice) -> some View {
    let selected = choice == routineChoice
    let titleColor: Color = selected ? .black : .white
    let detailColor: Color = selected ? .black.opacity(0.72) : .white.opacity(0.55)

    return HStack(alignment: .top, spacing: 12) {
      Image(systemName: selected ? "circle.inset.filled" : "circle")
        .font(.title3)
        .foregroundStyle(selected ? .black : .white.opacity(0.45))
        .padding(.top, 2)

      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline) {
          Text(choice.title.uppercased())
            .font(.system(size: 20, weight: .black))
            .foregroundStyle(titleColor)
          Spacer(minLength: 8)
          if let cadence = choice.cadence {
            Text(cadence)
              .font(.system(size: 11, weight: .black))
              .foregroundStyle(detailColor)
          }
        }

        if let program = choice.program {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(program.days, id: \.name) { day in
              Text("\(day.name): \(day.lifts.joined(separator: " · "))")
                .font(.caption.bold())
                .foregroundStyle(detailColor)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        } else {
          Text(choice.subtitle)
            .font(.caption.bold())
            .foregroundStyle(detailColor)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(
      selected ? Color.routineGreen : Color.white.opacity(0.1),
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }

  private func onboardingField(_ title: String, text: Binding<String>, placeholder: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title.uppercased())
        .font(.system(size: 11, weight: .black))
        .foregroundStyle(.secondary)
      TextField(placeholder, text: text)
        .textInputAutocapitalization(.characters)
        .font(.body.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }

  private func permissionRow(icon: String, tint: Color, title: String, detail: String) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: icon)
        .font(.title3.bold())
        .foregroundStyle(tint)
        .frame(width: 36, height: 36)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))

      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.headline.bold())
          .foregroundStyle(.white)
        Text(detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.headline.bold())
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 52)
        .background(Color.brand, in: RoundedRectangle(cornerRadius: 14))
    }
  }

  private func go(to next: OnboardingStep) {
    step = next
  }

  private func goBack(to previous: OnboardingStep) {
    if step == .permissions {
      removeOnboardingRoutines()
    }
    go(to: previous)
  }

  private func removeOnboardingRoutines() {
    for id in onboardingRoutineIDs {
      store.deleteRoutine(id: id)
    }
    onboardingRoutineIDs = []
    PhoneSyncService.shared.pushRoutines(store.routines)
  }

  private func saveCharacter() {
    characterName = normalized(draftName, fallback: CharacterDefaults.name)
    characterCatchphrase = normalized(draftCatchphrase, fallback: CharacterDefaults.catchphrase)
    characterCategory = normalized(draftCategory, fallback: CharacterDefaults.category)
    PhoneSyncService.shared.pushPreferences()
  }

  private func confirmRoutineChoice() {
    if let program = routineChoice.program {
      adopt(program)
    } else {
      showBuilder = true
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
    go(to: .permissions)
  }

  private func normalized(_ value: String, fallback: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
  }
}

private enum RoutineChoice: String, CaseIterable, Identifiable {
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

  var subtitle: String {
    "Start from a blank workout. You can add more later."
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

  func makeRoutines() -> [WorkoutRoutine] {
    days.map { day in
      WorkoutRoutine(
        name: day.name,
        exercises: day.lifts.map {
          ExerciseTemplate(
            name: $0,
            targetSets: 3,
            targetReps: 10,
            targetWeightKg: 16,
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
}
