import SwiftUI

/// Search the catalog, or type a new name, and add several exercises at once.
struct ExercisePickerSheet: View {
  let alreadyAdded: Set<String>
  let memory: ExerciseMemory
  let onAdd: ([String]) -> Void

  @Environment(\.dismiss) private var dismiss
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var query = ""
  @State private var group: MuscleGroup?
  @State private var picked: [String] = []

  private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func matches(_ name: String) -> Bool {
    (group == nil || MuscleGroup.of(name) == group)
      && (trimmedQuery.isEmpty || name.localizedStandardContains(trimmedQuery))
  }

  private var mine: [String] { memory.names.filter(matches) }

  private func names(in group: MuscleGroup) -> [String] {
    group.exercises.filter { matches($0) && !memory.knows($0) }
  }

  private var canCreate: Bool {
    let key = ExerciseMemory.key(trimmedQuery)
    return !key.isEmpty
      && !memory.knows(trimmedQuery)
      && !MuscleGroup.allCases.contains { $0.exercises.contains { ExerciseMemory.key($0) == key } }
  }

  var body: some View {
    NavigationStack {
      List {
        // Made up here and picked: keep them visible once the search is cleared.
        section("New", names: picked.filter { MuscleGroup.of($0) == nil && !memory.knows($0) && $0 != trimmedQuery })
        section("Yours", names: mine)
        ForEach(MuscleGroup.allCases) { section($0.title, names: names(in: $0)) }
        // After the matches, so a half-typed search doesn't create a duplicate.
        if canCreate {
          section("New", names: [trimmedQuery], isNew: true)
        }
      }
      .listStyle(.plain)
      .listSectionSpacing(.compact)
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.immediately)
      .background(RoutinePreviewView.screenBackground.ignoresSafeArea())
      .safeAreaInset(edge: .top, spacing: 0) { groupChips }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if !picked.isEmpty { addBar }
      }
      .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type a new one")
      .autocorrectionDisabled()
      .navigationTitle("Add exercises")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
    .tint(.white)
    .preferredColorScheme(.dark)
    .dynamicTypeSize(...DynamicTypeSize.large)
    .sensoryFeedback(.selection, trigger: picked)
  }

  private var groupChips: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        chip("All", isOn: group == nil) { group = nil }
        ForEach(MuscleGroup.allCases) { item in
          chip(item.title, isOn: group == item) { group = group == item ? nil : item }
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
    }
    .scrollIndicators(.hidden)
    .background(RoutinePreviewView.screenBackground)
  }

  private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.subheadline.bold())
        .foregroundStyle(isOn ? .black : .white)
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(isOn ? Color.white : .white.opacity(0.1), in: .capsule)
        .contentShape(.capsule)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  @ViewBuilder
  private func section(_ title: String?, names: [String], isNew: Bool = false) -> some View {
    if !names.isEmpty {
      Section {
        ForEach(names, id: \.self) { pickRow($0, isNew: isNew) }
      } header: {
        if let title {
          Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white.opacity(0.7))
        }
      }
    }
  }

  private func pickRow(_ name: String, isNew: Bool) -> some View {
    let isAdded = alreadyAdded.contains(ExerciseMemory.key(name))
    let order = picked.firstIndex(of: name)
    return Button {
      if let order {
        picked.remove(at: order)
      } else {
        picked.append(name)
        query = ""
      }
    } label: {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(isNew && order == nil ? "Create “\(name)”" : name)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
          if isAdded {
            Text("Already in this workout").font(.footnote).foregroundStyle(.secondary)
          } else if memory.knows(name) {
            Text(memorySummary(name)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
        if let order {
          SessionSetMark(phase: .active, number: order + 1, size: 30)
        } else {
          Image(systemName: "plus")
            .font(.body.bold())
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 34)
        }
      }
      .frame(minHeight: 48)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(isAdded)
    .opacity(isAdded ? 0.45 : 1)
    .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
    .listRowBackground(Color.clear)
    .listRowSeparatorTint(.white.opacity(0.1))
    .accessibilityAddTraits(order == nil ? [] : .isSelected)
  }

  private func memorySummary(_ name: String) -> String {
    memory.template(for: name).shortSummary(MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric)
  }

  private var addBar: some View {
    RoutinePrimaryButton(title: picked.count == 1 ? "Add 1 exercise" : "Add \(picked.count) exercises", systemImage: "plus") {
      onAdd(picked)
      dismiss()
    }
    .padding(.horizontal, 16)
    .padding(.top, 10)
    .padding(.bottom, 8)
    .background(RoutinePreviewView.screenBackground.ignoresSafeArea())
  }
}

/// The green button with a darker base from the routine preview.
struct RoutinePrimaryButton: View {
  let title: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 19)
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .font(.headline.bold())
        .foregroundStyle(.black)
        .contentTransition(.numericText())
        .frame(maxWidth: .infinity, minHeight: 54)
        .padding(.bottom, 4)
        .background(RoutinePreviewView.startGreen, in: shape)
        .overlay(alignment: .bottom) {
          Color.black.opacity(0.28)
            .frame(height: 4)
            .clipShape(.rect(bottomLeadingRadius: 19, bottomTrailingRadius: 19))
            .allowsHitTesting(false)
        }
        .contentShape(shape)
    }
    .buttonStyle(TilePressStyle())
  }
}

/// What the lifter already does, taken from their saved routines, so a known
/// exercise arrives with its own sets, reps, weight and rest.
struct ExerciseMemory {
  private let known: [String: ExerciseTemplate]
  let names: [String]

  init(routines: [WorkoutRoutine]) {
    var known: [String: ExerciseTemplate] = [:]
    // Oldest first, so the routine trained last has the final word.
    let ordered = routines.sorted {
      ($0.lastSessionDate ?? $0.updatedAt ?? .distantPast) < ($1.lastSessionDate ?? $1.updatedAt ?? .distantPast)
    }
    for exercise in ordered.flatMap(\.exercises) where !Self.key(exercise.name).isEmpty {
      known[Self.key(exercise.name)] = exercise
    }
    self.known = known
    names = known.values.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  static func key(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
  }

  func knows(_ name: String) -> Bool { known[Self.key(name)] != nil }

  func template(for name: String) -> ExerciseTemplate {
    if let last = known[Self.key(name)] {
      // A fresh id: it is another exercise that starts from the same numbers.
      var exercise = ExerciseTemplate(name: last.name)
      exercise.plannedSets = last.plannedSets.isEmpty ? [last.plannedSet(0)] : last.plannedSets
      return exercise
    }
    var exercise = ExerciseTemplate(name: name)
    if MuscleGroup.bodyweight.contains(name) { exercise.targetWeightKg = 0 }
    return exercise
  }
}

struct StarterWorkout: Identifiable {
  struct Lift {
    let name: String
    let sets: Int
    let reps: Int
    let rest: Int

    init(_ name: String, _ sets: Int, _ reps: Int, rest: Int) {
      self.name = name
      self.sets = sets
      self.reps = reps
      self.rest = rest
    }
  }

  let name: String
  let color: Color
  let ink: Color
  let lifts: [Lift]
  var id: String { name }

  static let all: [StarterWorkout] = [
    .init(name: "Push", color: .characterOrange, ink: .black, lifts: [
      .init("Bench Press", 4, 8, rest: 90),
      .init("Overhead Press", 3, 10, rest: 90),
      .init("Incline Dumbbell Press", 3, 10, rest: 90),
      .init("Lateral Raise", 3, 15, rest: 60),
      .init("Tricep Pushdown", 3, 12, rest: 60),
    ]),
    .init(name: "Pull", color: .brand, ink: .white, lifts: [
      .init("Pull-Up", 3, 8, rest: 90),
      .init("Barbell Row", 4, 8, rest: 90),
      .init("Lat Pulldown", 3, 10, rest: 90),
      .init("Face Pull", 3, 15, rest: 60),
      .init("Barbell Curl", 3, 12, rest: 60),
    ]),
    .init(name: "Legs", color: .characterPurple, ink: .white, lifts: [
      .init("Squat", 4, 8, rest: 120),
      .init("Romanian Deadlift", 3, 10, rest: 90),
      .init("Leg Press", 3, 12, rest: 90),
      .init("Leg Curl", 3, 12, rest: 60),
      .init("Calf Raise", 4, 15, rest: 60),
    ]),
    .init(name: "Full body", color: .brandYellow, ink: .black, lifts: [
      .init("Squat", 3, 8, rest: 120),
      .init("Bench Press", 3, 8, rest: 90),
      .init("Barbell Row", 3, 10, rest: 90),
      .init("Overhead Press", 3, 10, rest: 90),
      .init("Barbell Curl", 3, 12, rest: 60),
    ]),
  ]
}

/// `ExerciseCatalog.names` split by muscle, most common first.
enum MuscleGroup: String, CaseIterable, Identifiable {
  case chest, back, legs, shoulders, arms, core, power

  var id: String { rawValue }

  var title: String { rawValue.capitalized }

  var color: Color {
    switch self {
    case .chest: .characterOrange
    case .back: Color(red: 64 / 255, green: 156 / 255, blue: 255 / 255)
    case .legs: Color(red: 164 / 255, green: 112 / 255, blue: 255 / 255)
    case .shoulders: .brandYellow
    case .arms: .routineGreen
    case .core: Color(red: 116 / 255, green: 238 / 255, blue: 250 / 255)
    case .power: Color(red: 255 / 255, green: 92 / 255, blue: 92 / 255)
    }
  }

  static func of(_ name: String) -> MuscleGroup? { index[ExerciseMemory.key(name)] }

  private static let index: [String: MuscleGroup] = Dictionary(
    allCases.flatMap { group in group.exercises.map { (ExerciseMemory.key($0), group) } },
    uniquingKeysWith: { first, _ in first }
  )

  static let bodyweight: Set<String> = [
    "Ab Wheel", "Back Extension", "Bicycle Crunch", "Chest Dip", "Chin-Up", "Crunch", "Dead Bug", "Dip",
    "Glute Bridge", "Hanging Knee Raise", "Hanging Leg Raise", "Inverted Row", "Leg Raise", "Plank", "Pull-Up",
    "Push-Up", "Russian Twist", "Side Plank", "Sit-Up", "Tricep Dip", "Wall Sit",
  ]

  var exercises: [String] {
    switch self {
    case .chest: [
      "Bench Press", "Incline Bench Press", "Dumbbell Bench Press", "Incline Dumbbell Press", "Chest Fly",
      "Cable Fly", "Pec Deck", "Push-Up", "Chest Press", "Machine Chest Press", "Chest Dip", "Barbell Bench Press",
      "Decline Bench Press", "Decline Dumbbell Press", "Dumbbell Fly", "Incline Cable Fly", "Incline Dumbbell Fly",
      "Incline Bench Press with Dumbbell",
    ]
    case .back: [
      "Lat Pulldown", "Pull-Up", "Barbell Row", "Seated Cable Row", "Deadlift", "Dumbbell Row", "Chin-Up",
      "T-Bar Row", "Cable Row", "Machine Row", "Bent Over Row", "Chest-Supported Row", "Straight-Arm Pulldown",
      "Pendlay Row", "Inverted Row", "Back Extension", "Good Morning", "Barbell Shrug", "Dumbbell Shrug", "Shrug",
    ]
    case .legs: [
      "Squat", "Leg Press", "Romanian Deadlift", "Leg Extension", "Leg Curl", "Hip Thrust", "Lunge",
      "Bulgarian Split Squat", "Calf Raise", "Back Squat", "Front Squat", "Hack Squat", "Goblet Squat",
      "Walking Lunge", "Dumbbell Lunge", "Reverse Lunge", "Split Squat", "Step-Up", "Seated Leg Curl",
      "Seated Calf Raise", "Standing Calf Raise", "Barbell Hip Thrust", "Glute Bridge", "Hip Abduction",
      "Hip Adduction", "Sumo Deadlift", "Stiff-Leg Deadlift", "Trap Bar Deadlift", "Single-Leg RDL",
      "Smith Machine Squat", "Box Squat", "Wall Sit",
    ]
    case .shoulders: [
      "Overhead Press", "Lateral Raise", "Dumbbell Shoulder Press", "Shoulder Press", "Face Pull", "Rear Delt Fly",
      "Front Raise", "Arnold Press", "Dumbbell Lateral Raise", "Cable Lateral Raise", "Machine Shoulder Press",
      "Seated Dumbbell Press", "Military Press", "Reverse Fly", "Upright Row", "Landmine Press",
    ]
    case .arms: [
      "Barbell Curl", "Tricep Pushdown", "Dumbbell Curl", "Hammer Curl", "Skull Crusher", "Preacher Curl",
      "Cable Curl", "Overhead Tricep Extension", "Dip", "Tricep Dip", "Close-Grip Bench Press",
      "Incline Dumbbell Curl", "Concentration Curl", "Tricep Kickback", "Dumbbell Skull Crusher", "Wrist Curl",
    ]
    case .core: [
      "Plank", "Crunch", "Hanging Leg Raise", "Cable Crunch", "Leg Raise", "Russian Twist", "Ab Wheel", "Sit-Up",
      "Side Plank", "Bicycle Crunch", "Hanging Knee Raise", "Dead Bug", "Pallof Press",
    ]
    case .power: [
      "Power Clean", "Clean", "Clean and Jerk", "Snatch", "Push Press", "Kettlebell Swing", "Farmer's Carry",
    ]
    }
  }
}
