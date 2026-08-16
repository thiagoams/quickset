import SwiftUI

struct RoutineFormView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss

  var editing: WorkoutRoutine?
  var onSaved: (() -> Void)? = nil

  @State private var name: String = ""
  @State private var exercises: [ExerciseTemplate] = []
  @State private var confirmDelete = false
  @State private var showInlineTitle = false

  private var isNew: Bool { editing == nil }
  private var canSave: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private var formTitle: String { isNew ? "New Routine" : "Edit Routine" }

  var body: some View {
    NavigationStack {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            Text(isNew ? "New\nRoutine" : "Edit\nRoutine")
              .font(.system(size: 64, weight: .black))
              .foregroundStyle(.white)
              .lineLimit(2)
              .minimumScaleFactor(0.7)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.bottom, 4)

            routineNameSection
            exercisesSection(scrollTo: { id in
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.easeOut(duration: 0.25)) {
                  proxy.scrollTo(id, anchor: .bottom)
                }
              }
            })
            if !isNew {
              deleteRoutineButton
                .padding(.top, 8)
            }
          }
          .padding(.horizontal, 20)
          .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle(showInlineTitle ? formTitle : "")
      .toolbarTitleDisplayMode(.inline)
      .onScrollGeometryChange(for: CGFloat.self) { geo in
        geo.contentOffset.y + geo.contentInsets.top
      } action: { _, offset in
        let shouldShow = offset > 56
        if shouldShow != showInlineTitle {
          showInlineTitle = shouldShow
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel("Back")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .disabled(!canSave)
        }
      }
      .preferredColorScheme(.dark)
      .onAppear { prefill() }
      .alert("Delete this routine?", isPresented: $confirmDelete) {
        Button("Delete", role: .destructive) { deleteRoutine() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This can’t be undone.")
      }
    }
  }

  // MARK: - Sections

  private var routineNameSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Routine name")
        .font(.title2.bold())
        .foregroundStyle(.white)

      TextField("e.g. Chest", text: $name)
        .font(.body)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(white: 0.16))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
  }

  private func exercisesSection(scrollTo: @escaping (String) -> Void) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Exercises")
        .font(.title2.bold())
        .foregroundStyle(.white)

      ForEach($exercises) { $exercise in
        ExerciseEditorCard(
          exercise: $exercise,
          onDelete: {
            withAnimation {
              exercises.removeAll { $0.id == exercise.id }
            }
          },
          onMoveFrom: { draggedId in
            moveExercise(id: draggedId, to: exercise.id)
          },
          onNameFocused: {
            scrollTo("exercise-suggest-\(exercise.id.uuidString)")
          }
        )
      }

      Button {
        withAnimation {
          exercises.append(ExerciseTemplate(name: ""))
        }
      } label: {
        Label("Add exercise", systemImage: "plus")
          .font(.body.bold())
          .foregroundStyle(Color.brand)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 14)
          .background(Color(white: 0.16))
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
      .buttonStyle(.plain)
    }
  }

  private func moveExercise(id dragged: String, to target: UUID) {
    guard let from = exercises.firstIndex(where: { $0.id.uuidString == dragged }),
          let to = exercises.firstIndex(where: { $0.id == target }),
          from != to
    else { return }
    withAnimation(.easeInOut(duration: 0.2)) {
      exercises.move(fromOffsets: IndexSet(integer: from), toOffset: from < to ? to + 1 : to)
    }
  }

  private var deleteRoutineButton: some View {
    Button {
      confirmDelete = true
    } label: {
      Text("Delete Routine")
        .font(.body.bold())
        .foregroundStyle(Color.red.opacity(0.85))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color(white: 0.22))
        .clipShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  // MARK: - Data

  private func prefill() {
    guard let r = editing else {
      if exercises.isEmpty {
        exercises = [ExerciseTemplate(name: "")]
      }
      return
    }
    name = r.name
    exercises = r.exercises
  }

  private func save() {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return }
    let validExercises = exercises.filter {
      !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
    }
    if var r = editing {
      r.name = trimmed
      r.exercises = validExercises
      store.updateRoutine(r)
    } else {
      store.addRoutine(WorkoutRoutine(name: trimmed, exercises: validExercises))
    }
    onSaved?()
    dismiss()
  }

  private func deleteRoutine() {
    guard let r = editing else { return }
    store.deleteRoutine(id: r.id)
    dismiss()
  }
}

// MARK: - Exercise card

private struct ExerciseEditorCard: View {
  @Binding var exercise: ExerciseTemplate
  var onDelete: () -> Void
  var onMoveFrom: (String) -> Void
  var onNameFocused: () -> Void = {}

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var showRestPicker = false
  @State private var isDropTarget = false
  @State private var repsBySet: [Int] = []
  @State private var weightKgBySet: [Double] = []
  @State private var weightInput: [String] = []
  @State private var applySourceSet: Int?
  @FocusState private var nameFocused: Bool

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }
  private var fieldFill: Color { Color(white: 0.2) }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      titleRow
      setTable
      addSetButton
      restTimerRow
    }
    .padding(16)
    .background(
      Color(white: isDropTarget ? 0.18 : 0.12),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .onAppear { syncDrafts() }
    .onChange(of: exercise.targetSets) { _, _ in syncDrafts() }
    .dropDestination(for: String.self) { items, _ in
      guard let id = items.first else { return false }
      onMoveFrom(id)
      return true
    } isTargeted: { isDropTarget = $0 }
    .sheet(isPresented: $showRestPicker) {
      RestDurationPickerSheet(seconds: exercise.restSeconds) { value in
        exercise.restSeconds = value
      }
    }
  }

  private var titleRow: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Button(role: .destructive, action: onDelete) {
          Image(systemName: "minus.circle.fill")
            .font(.title2)
            .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete exercise")

        Spacer()

        Image(systemName: "line.3.horizontal")
          .font(.title3.weight(.semibold))
          .foregroundStyle(.white.opacity(0.55))
          .padding(.vertical, 8)
          .padding(.horizontal, 4)
          .contentShape(Rectangle())
          .draggable(exercise.id.uuidString)
          .accessibilityLabel("Reorder exercise")
      }

      TextField("Exercise name", text: $exercise.name)
        .font(.body)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .focused($nameFocused)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .onChange(of: nameFocused) { _, focused in
          if focused { onNameFocused() }
        }

      if nameFocused, !nameSuggestions.isEmpty {
        suggestionList
          .frame(maxHeight: suggestionPeekHeight, alignment: .top)
          .clipped()
          .id("exercise-suggest-\(exercise.id.uuidString)")
      }
    }
  }

  private var isSuggestionPeek: Bool {
    exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var suggestionPeekHeight: CGFloat {
    isSuggestionPeek ? 56 : 280
  }

  private var nameSuggestions: [String] {
    ExerciseCatalog.suggestions(for: exercise.name)
  }

  private var suggestionList: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(nameSuggestions, id: \.self) { name in
        Button {
          exercise.name = name
          nameFocused = false
        } label: {
          Text(name)
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)

        if name != nameSuggestions.last {
          Divider().background(Color.white.opacity(0.08))
        }
      }
    }
    .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(alignment: .bottom) {
      if isSuggestionPeek {
        LinearGradient(
          colors: [.clear, Color(white: 0.18)],
          startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: 18)
        .clipShape(
          UnevenRoundedRectangle(
            bottomLeadingRadius: 10,
            bottomTrailingRadius: 10
          )
        )
        .allowsHitTesting(false)
      }
    }
  }

  private var setTable: some View {
    VStack(spacing: 8) {
      HStack(spacing: 8) {
        columnHeader("SET", width: 44)
        columnHeader("REPS")
        columnHeader(measurementSystem.weightLabel)
      }

      List {
        ForEach(tableRowIDs, id: \.self) { row in
          switch row {
          case .set(let index):
            setRow(index: index)
              .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
              .listRowSeparator(.hidden)
              .listRowBackground(Color.clear)
              .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if exercise.targetSets > 1 {
                  Button(role: .destructive) {
                    removeSet(at: index)
                  } label: {
                    Label("Delete", systemImage: "trash")
                  }
                }
              }
          case .apply(let index):
            ApplyToAllSetsButton {
              applyToAllSets(from: index)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
          }
        }
      }
      .listStyle(.plain)
      .scrollDisabled(true)
      .scrollContentBackground(.hidden)
      .environment(\.defaultMinListRowHeight, 36)
      .frame(height: tableHeight)
      .animation(.easeInOut(duration: 0.2), value: applySourceSet)
    }
  }

  private enum TableRow: Hashable {
    case set(Int)
    case apply(Int)
  }

  private var setCount: Int { max(exercise.targetSets, 1) }

  private var tableRowIDs: [TableRow] {
    var rows: [TableRow] = []
    for index in 0..<setCount {
      rows.append(.set(index))
      if applySourceSet == index {
        rows.append(.apply(index))
      }
    }
    return rows
  }

  private var tableHeight: CGFloat {
    CGFloat(setCount) * 56 + (applySourceSet == nil ? 0 : 36)
  }

  private func columnHeader(_ title: String, width: CGFloat? = nil) -> some View {
    Text(title)
      .font(.caption.bold())
      .tracking(0.8)
      .foregroundStyle(.secondary)
      .frame(width: width, alignment: .center)
      .frame(maxWidth: width == nil ? .infinity : nil)
  }

  private func setRow(index: Int) -> some View {
    HStack(spacing: 8) {
      Text("\(index + 1)")
        .font(.qsNumber(14))
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .background(fieldFill)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

      numberField(text: repsText(at: index), keyboard: .numberPad)
      numberField(text: weightText(at: index), keyboard: .decimalPad, index: index)
    }
  }

  private func numberField(text: Binding<String>, keyboard: UIKeyboardType, index: Int? = nil) -> some View {
    NumberPadTextField(
      text: text,
      keyboard: keyboard,
      onEditingChanged: { editing in
        guard let index, !editing else { return }
        if weightInput.indices.contains(index), weightKgBySet.indices.contains(index) {
          weightInput[index] = WeightFormatting.displayText(
            kg: weightKgBySet[index],
            system: measurementSystem
          )
        }
      }
    )
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, minHeight: 22)
    .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var addSetButton: some View {
    HStack(spacing: 8) {
      Color.clear.frame(width: 44, height: 1)
      Color.clear.frame(maxWidth: .infinity)
      Button {
        addSet()
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "plus")
            .font(.body.weight(.bold))
            .foregroundStyle(Color.brand)
          Text("Add Set")
            .font(.body.bold())
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
      .buttonStyle(.plain)
      .disabled(exercise.targetSets >= 20)
    }
  }

  private var restTimerRow: some View {
    HStack(alignment: .center, spacing: 8) {
      Image(systemName: "stopwatch.fill")
        .font(.body.weight(.bold))
        .foregroundStyle(Color.brand)
        .frame(width: 22, height: 22, alignment: .center)
      Text("Rest timer")
        .font(.body.bold())
        .foregroundStyle(.white)
      Spacer(minLength: 8)
      Button {
        showRestPicker = true
      } label: {
        Text("\(exercise.restSeconds)s")
          .font(.qsNumber(15))
          .foregroundStyle(.white)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(Color(white: 0.24), in: Capsule())
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private func repsText(at index: Int) -> Binding<String> {
    Binding(
      get: {
        let value = repsBySet.indices.contains(index) ? repsBySet[index] : exercise.targetReps
        return "\(value)"
      },
      set: { raw in
        let parsed = Int(raw.filter(\.isNumber)) ?? 0
        ensureDraftCapacity()
        if repsBySet.indices.contains(index) {
          repsBySet[index] = min(999, max(1, parsed == 0 ? 1 : parsed))
        }
        writeTargets(from: index)
        noteEditedSet(index)
      }
    )
  }

  private func weightText(at index: Int) -> Binding<String> {
    Binding(
      get: {
        if weightInput.indices.contains(index) { return weightInput[index] }
        let kg = weightKgBySet.indices.contains(index) ? weightKgBySet[index] : exercise.targetWeightKg
        return WeightFormatting.displayText(kg: kg, system: measurementSystem)
      },
      set: { raw in
        ensureDraftCapacity()
        if weightInput.indices.contains(index) {
          weightInput[index] = raw
        }
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        let filtered = normalized.filter { $0.isNumber || $0 == "." }
        guard let display = Double(filtered) else { return }
        if weightKgBySet.indices.contains(index) {
          weightKgBySet[index] = WeightFormatting.kgValue(
            display: min(999, max(0, display)),
            system: measurementSystem
          )
        }
        writeTargets(from: index)
        noteEditedSet(index)
      }
    )
  }

  private func values(at index: Int) -> (reps: Int, weightKg: Double) {
    let reps = repsBySet.indices.contains(index) ? repsBySet[index] : exercise.targetReps
    let kg = weightKgBySet.indices.contains(index) ? weightKgBySet[index] : exercise.targetWeightKg
    return (max(1, reps), max(0, kg))
  }

  private func writeTargets(from index: Int) {
    let source = values(at: index)
    exercise.targetReps = source.reps
    exercise.targetWeightKg = source.weightKg
  }

  private func noteEditedSet(_ index: Int) {
    guard setCount > 1 else {
      applySourceSet = nil
      return
    }
    let source = values(at: index)
    let differs = (0..<setCount).contains { other in
      guard other != index else { return false }
      let value = values(at: other)
      return value.reps != source.reps || abs(value.weightKg - source.weightKg) > 0.05
    }
    applySourceSet = differs ? index : nil
  }

  private func applyToAllSets(from index: Int) {
    let source = values(at: index)
    ensureDraftCapacity()
    for i in 0..<setCount {
      if repsBySet.indices.contains(i) { repsBySet[i] = source.reps }
      if weightKgBySet.indices.contains(i) { weightKgBySet[i] = source.weightKg }
      if weightInput.indices.contains(i) {
        weightInput[i] = WeightFormatting.displayText(kg: source.weightKg, system: measurementSystem)
      }
    }
    exercise.targetReps = source.reps
    exercise.targetWeightKg = source.weightKg
    applySourceSet = nil
  }

  private func addSet() {
    exercise.targetSets = min(20, exercise.targetSets + 1)
  }

  private func removeSet(at index: Int) {
    guard exercise.targetSets > 1 else { return }
    if repsBySet.indices.contains(index) { repsBySet.remove(at: index) }
    if weightKgBySet.indices.contains(index) { weightKgBySet.remove(at: index) }
    if weightInput.indices.contains(index) { weightInput.remove(at: index) }
    if applySourceSet == index {
      applySourceSet = nil
    } else if let source = applySourceSet, source > index {
      applySourceSet = source - 1
    }
    exercise.targetSets = max(1, exercise.targetSets - 1)
    if let first = (0..<setCount).first {
      writeTargets(from: first)
    }
  }

  private func syncDrafts() {
    let count = setCount
    var reps = repsBySet
    var weights = weightKgBySet
    while reps.count < count {
      reps.append(reps.last ?? exercise.targetReps)
    }
    while weights.count < count {
      weights.append(weights.last ?? exercise.targetWeightKg)
    }
    if reps.count > count { reps = Array(reps.prefix(count)) }
    if weights.count > count { weights = Array(weights.prefix(count)) }
    if repsBySet.isEmpty {
      reps = Array(repeating: exercise.targetReps, count: count)
      weights = Array(repeating: exercise.targetWeightKg, count: count)
    }
    repsBySet = reps
    weightKgBySet = weights
    if weightInput.count != count {
      weightInput = weights.map { WeightFormatting.displayText(kg: $0, system: measurementSystem) }
    }
  }

  private func ensureDraftCapacity() {
    if repsBySet.count < setCount
      || weightKgBySet.count < setCount
      || weightInput.count < setCount {
      syncDrafts()
    }
  }
}

enum ExerciseCatalog {
  static func suggestions(for raw: String, limit: Int = 7) -> [String] {
    let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if query.isEmpty {
      return Array(names.prefix(limit))
    }
    let q = fold(query)
    var prefix: [String] = []
    var word: [String] = []
    var contains: [String] = []
    for name in names {
      let n = fold(name)
      if n == q { continue }
      if n.hasPrefix(q) {
        prefix.append(name)
      } else if n.split(whereSeparator: { $0 == " " || $0 == "-" }).contains(where: { $0.hasPrefix(q) }) {
        word.append(name)
      } else if n.contains(q) {
        contains.append(name)
      }
    }
    return Array((prefix + word + contains).prefix(limit))
  }

  private static func fold(_ value: String) -> String {
    value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
  }

  static let names: [String] = [
    "Ab Wheel",
    "Arnold Press",
    "Back Extension",
    "Back Squat",
    "Barbell Bench Press",
    "Barbell Curl",
    "Barbell Hip Thrust",
    "Barbell Row",
    "Barbell Shrug",
    "Bench Press",
    "Bent Over Row",
    "Bicycle Crunch",
    "Box Squat",
    "Bulgarian Split Squat",
    "Cable Crunch",
    "Cable Curl",
    "Cable Fly",
    "Cable Lateral Raise",
    "Cable Row",
    "Calf Raise",
    "Chest Dip",
    "Chest Fly",
    "Chest Press",
    "Chest-Supported Row",
    "Chin-Up",
    "Clean",
    "Clean and Jerk",
    "Close-Grip Bench Press",
    "Concentration Curl",
    "Crunch",
    "Dead Bug",
    "Deadlift",
    "Decline Bench Press",
    "Decline Dumbbell Press",
    "Dip",
    "Dumbbell Bench Press",
    "Dumbbell Curl",
    "Dumbbell Fly",
    "Dumbbell Lateral Raise",
    "Dumbbell Lunge",
    "Dumbbell Row",
    "Dumbbell Shoulder Press",
    "Dumbbell Shrug",
    "Dumbbell Skull Crusher",
    "Face Pull",
    "Farmer's Carry",
    "Front Raise",
    "Front Squat",
    "Glute Bridge",
    "Goblet Squat",
    "Good Morning",
    "Hack Squat",
    "Hammer Curl",
    "Hanging Knee Raise",
    "Hanging Leg Raise",
    "Hip Abduction",
    "Hip Adduction",
    "Hip Thrust",
    "Incline Bench Press",
    "Incline Bench Press with Dumbbell",
    "Incline Cable Fly",
    "Incline Dumbbell Curl",
    "Incline Dumbbell Fly",
    "Incline Dumbbell Press",
    "Inverted Row",
    "Kettlebell Swing",
    "Landmine Press",
    "Lat Pulldown",
    "Lateral Raise",
    "Leg Curl",
    "Leg Extension",
    "Leg Press",
    "Leg Raise",
    "Lunge",
    "Machine Chest Press",
    "Machine Row",
    "Machine Shoulder Press",
    "Military Press",
    "Overhead Press",
    "Overhead Tricep Extension",
    "Pallof Press",
    "Pec Deck",
    "Pendlay Row",
    "Plank",
    "Power Clean",
    "Preacher Curl",
    "Pull-Up",
    "Push Press",
    "Push-Up",
    "Rear Delt Fly",
    "Reverse Fly",
    "Reverse Lunge",
    "Romanian Deadlift",
    "Russian Twist",
    "Seated Cable Row",
    "Seated Calf Raise",
    "Seated Dumbbell Press",
    "Seated Leg Curl",
    "Shoulder Press",
    "Shrug",
    "Side Plank",
    "Single-Leg RDL",
    "Sit-Up",
    "Skull Crusher",
    "Smith Machine Squat",
    "Snatch",
    "Split Squat",
    "Squat",
    "Standing Calf Raise",
    "Step-Up",
    "Stiff-Leg Deadlift",
    "Straight-Arm Pulldown",
    "Sumo Deadlift",
    "T-Bar Row",
    "Trap Bar Deadlift",
    "Tricep Dip",
    "Tricep Kickback",
    "Tricep Pushdown",
    "Upright Row",
    "Walking Lunge",
    "Wall Sit",
    "Wrist Curl",
  ]
}

#Preview {
  RoutineFormView(editing: WorkoutRoutine(
    name: "Chest",
    exercises: [
      ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 10, targetWeightKg: 45, restSeconds: 120),
      ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 10, targetWeightKg: 45, restSeconds: 120),
    ]
  ))
  .environment(WorkoutStore())
}
