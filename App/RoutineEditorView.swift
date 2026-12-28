import SwiftUI

/// Creates a routine from Home, or edits one. Save writes it to the store; Close drops the draft.
struct RoutineEditorView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var name: String
  @State private var exercises: [DraftExercise]
  @State private var expandedID: UUID?
  @State private var showPicker = false
  @State private var confirmDiscard = false
  @State private var isTyping = false
  @FocusState private var nameFocused: Bool
  private let routine: WorkoutRoutine
  private let createsRoutine: Bool
  /// The exercises as they came in, to tell whether closing loses anything.
  private let original: [ExerciseTemplate]

  init(routine: WorkoutRoutine = WorkoutRoutine(name: "", exercises: []), createsRoutine: Bool = false) {
    let drafts = routine.exercises.map(DraftExercise.init)
    _name = State(initialValue: routine.name)
    _exercises = State(initialValue: drafts)
    self.routine = routine
    self.createsRoutine = createsRoutine
    original = drafts.map(\.template)
  }

  /// A new routine needs an exercise. An existing one can be emptied or just renamed.
  private var canSave: Bool { !exercises.isEmpty || (!createsRoutine && hasChanges) }

  private var hasChanges: Bool {
    trimmedName != routine.name.trimmingCharacters(in: .whitespacesAndNewlines) || exercises.map(\.template) != original
  }

  private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }

  private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Used when the name is left empty, so a missing name never blocks saving.
  private var suggestedName: String {
    let counts = Dictionary(grouping: exercises.compactMap { MuscleGroup.of($0.name) }, by: \.self).mapValues(\.count)
    let top = MuscleGroup.allCases
      .filter { counts[$0] != nil }
      .sorted { counts[$0, default: 0] > counts[$1, default: 0] }
      .prefix(2)
      .map(\.title)
    return top.isEmpty ? "My workout" : top.joined(separator: " + ")
  }

  var body: some View {
    ScrollViewReader { proxy in
      list
        .onChange(of: expandedID) { _, id in
          guard let id else { return }
          // Once the card has its full height, bring all of it above the save bar.
          Task {
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(motion) { proxy.scrollTo(id) }
          }
        }
    }
  }

  private var list: some View {
    List {
      header
        .editorRow(top: 4, bottom: 14)

      if exercises.isEmpty {
        addTile(isLarge: true)
          .editorRow(bottom: 22)
        starters
          .editorRow(bottom: 24)
      } else {
        ForEach($exercises) { $exercise in
          row($exercise)
        }
        .onMove(perform: move)

        addTile(isLarge: false)
          .editorRow(top: 6, bottom: exercises.count > 1 ? 14 : 24)

        if exercises.count > 1 {
          HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
            Text(expandedID == nil ? "Drag the handle to reorder" : "Close the open exercise to drag past it")
          }
          .font(.footnote.weight(.medium))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
          .editorRow(bottom: 24)
        }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .environment(\.defaultMinListRowHeight, 0)
    // Always on, so every closed card shows the system's drag handle.
    .environment(\.editMode, .constant(.active))
    .scrollDismissesKeyboard(.interactively)
    .scrollIndicators(.hidden)
    .padding(.horizontal, 16)
    .background(RoutinePreviewView.screenBackground.ignoresSafeArea())
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if canSave, !nameFocused, !isTyping { saveBar }
    }
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Close", systemImage: "xmark") {
          if hasChanges { confirmDiscard = true } else { dismiss() }
        }
        .tint(.white)
        .confirmationDialog(createsRoutine ? "Discard this workout?" : "Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
          Button("Discard", role: .destructive) { dismiss() }
          Button("Keep editing", role: .cancel) {}
        }
      }
    }
    .toolbar(.hidden, for: .tabBar)
    .toolbarBackground(RoutinePreviewView.screenBackground, for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .toolbarColorScheme(.dark, for: .navigationBar)
    .preferredColorScheme(.dark)
    .dynamicTypeSize(...DynamicTypeSize.large)
    .interactiveDismissDisabled(hasChanges)
    .sheet(isPresented: $showPicker) {
      ExercisePickerSheet(alreadyAdded: Set(exercises.map { ExerciseMemory.key($0.name) }), memory: memory) { names in
        withAnimation(motion) { exercises += names.map { DraftExercise(memory.template(for: $0)) } }
      }
    }
  }

  private var memory: ExerciseMemory { ExerciseMemory(routines: store.routines) }

  // MARK: Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      TextField(
        "Workout name",
        text: $name,
        prompt: Text(exercises.isEmpty ? "Name it" : suggestedName).foregroundStyle(.white.opacity(exercises.isEmpty ? 0.32 : 0.6))
      )
      .font(.largeTitle.weight(.black))
      .foregroundStyle(.white)
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .focused($nameFocused)
      .frame(minHeight: 48)

      Group {
        if exercises.isEmpty {
          Text("Optional. We can name it from the exercises.")
        } else {
          summary
        }
      }
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.secondary)
    }
    .padding(.horizontal, 4)
  }

  private var summary: some View {
    Text(exercises.map(\.template).totals)
      .monospacedDigit()
      .contentTransition(.numericText())
  }

  // MARK: Empty state

  private func addTile(isLarge: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: isLarge ? 28 : 20, style: .continuous)
    return Button {
      nameFocused = false
      showPicker = true
    } label: {
      HStack(spacing: isLarge ? 16 : 10) {
        Image(systemName: "plus")
          .qsFont(isLarge ? 28 : 18, weight: .heavy)
        Text("ADD EXERCISES")
          .qsFont(isLarge ? 20 : 16, weight: .bold, design: .rounded)
          .tracking(1.2)
      }
      .foregroundStyle(Color.routineGreen)
      .frame(maxWidth: .infinity, minHeight: isLarge ? 112 : 56)
      .background(Color.routineGreen.opacity(0.15), in: shape)
      .overlay { shape.strokeBorder(Color.routineGreen, style: StrokeStyle(lineWidth: 2, dash: [7, 5])) }
      .contentShape(shape)
    }
    .buttonStyle(TilePressStyle())
  }

  private var starters: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Or start from a ready one")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)

      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(StarterWorkout.all) { starter in
          Button { use(starter) } label: { starterTile(starter) }
            .buttonStyle(TilePressStyle())
        }
      }
    }
  }

  private func starterTile(_ starter: StarterWorkout) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(starter.name)
        .textCase(.uppercase)
        .qsFont(20, weight: .black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(starter.lifts.prefix(2).map(\.name).joined(separator: ", ") + " +\(starter.lifts.count - 2)")
        .font(.caption.weight(.semibold))
        .opacity(0.8)
        .lineLimit(2, reservesSpace: true)
        .multilineTextAlignment(.leading)
    }
    .foregroundStyle(starter.ink)
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(starter.color, in: .rect(cornerRadius: 22, style: .continuous))
  }

  private func use(_ starter: StarterWorkout) {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    withAnimation(motion) {
      if trimmedName.isEmpty { name = starter.name }
      exercises = starter.lifts.map { lift in
        // Numbers the lifter already uses beat the starter's.
        if memory.knows(lift.name) { return DraftExercise(memory.template(for: lift.name)) }
        var exercise = memory.template(for: lift.name)
        exercise.targetSets = lift.sets
        exercise.targetReps = lift.reps
        exercise.restSeconds = lift.rest
        return DraftExercise(exercise)
      }
    }
  }

  // MARK: Rows

  private func row(_ exercise: Binding<DraftExercise>) -> some View {
    let id = exercise.wrappedValue.id
    let index = exercises.firstIndex { $0.id == id } ?? 0
    let group = exercise.wrappedValue.supersetGroupId
    let next = exercises.indices.contains(index + 1) ? exercises[index + 1] : nil
    let canLink = group == nil && next != nil && next?.supersetGroupId == nil
    let isExpanded = expandedID == id
    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    return ExerciseEditorRow(
      exercise: exercise,
      isExpanded: isExpanded,
      partnerName: exercises.first { $0.id != id && group != nil && $0.supersetGroupId == group }?.name,
      nextName: canLink ? next?.name : nil,
      onToggle: {
        nameFocused = false
        // A field removed mid-edit never reports that it closed.
        isTyping = false
        withAnimation(motion) { expandedID = isExpanded ? nil : id }
      },
      onTyping: { isTyping = $0 },
      onSuperset: { toggleSuperset(at: index) },
      onDelete: { delete(id) }
    )
    // The card is the row's background, so the drag handle sits inside it.
    .editorRow(top: 5, bottom: 5) {
      shape
        .fill(RoutineExerciseTable.surface)
        .overlay { if group != nil { shape.strokeBorder(Color.brand, lineWidth: 2) } }
        .padding(.vertical, 5)
    }
    .moveDisabled(isExpanded)
  }

  private func delete(_ id: UUID) {
    isTyping = false
    withAnimation(motion) {
      exercises.removeAll { $0.id == id }
      exercises.normalizeSupersets()
      if expandedID == id { expandedID = nil }
    }
  }

  private func move(from source: IndexSet, to destination: Int) {
    exercises.move(fromOffsets: source, toOffset: destination)
    exercises.normalizeSupersets()
  }

  private func toggleSuperset(at index: Int) {
    guard exercises.indices.contains(index) else { return }
    withAnimation(motion) {
      if let group = exercises[index].supersetGroupId {
        for i in exercises.indices where exercises[i].supersetGroupId == group {
          exercises[i].supersetGroupId = nil
        }
      } else if exercises.indices.contains(index + 1) {
        let group = UUID()
        exercises[index].supersetGroupId = group
        exercises[index + 1].supersetGroupId = group
      }
    }
  }

  // MARK: Save

  private var saveBar: some View {
    RoutinePrimaryButton(title: "Save workout", systemImage: "checkmark", action: save)
    .padding(.horizontal, 16)
    .padding(.top, 12)
    .padding(.bottom, 8)
    .background {
      LinearGradient(
        colors: [RoutinePreviewView.screenBackground.opacity(0), RoutinePreviewView.screenBackground],
        startPoint: .top,
        endPoint: .init(x: 0.5, y: 0.35)
      )
      .ignoresSafeArea()
    }
  }

  private func save() {
    // The stored copy may have trained or synced since this screen opened.
    var next = store.routines.first { $0.id == routine.id } ?? routine
    next.name = trimmedName.isEmpty ? suggestedName : trimmedName
    next.exercises = exercises.map(\.template)
    next.exercises.normalizeSupersets()
    if createsRoutine {
      store.addRoutine(next)
    } else {
      store.updateRoutine(next)
    }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    dismiss()
  }
}

// MARK: - Exercise row

private struct ExerciseEditorRow: View {
  @Binding var exercise: DraftExercise
  let isExpanded: Bool
  let partnerName: String?
  /// The exercise below, when the two can be linked.
  let nextName: String?
  let onToggle: () -> Void
  let onTyping: (Bool) -> Void
  let onSuperset: () -> Void
  let onDelete: () -> Void

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var nameDraft = ""
  /// The sets that follow the one being edited, frozen when its field opens.
  @State private var editedSets: Set<UUID> = []
  @State private var restSetID: UUID?
  /// Rest of every set when the picker opened, so scrolling through times never piles up.
  @State private var restBefore: [Int] = []
  @FocusState private var nameFocused: Bool

  private static let maximumSets = 20
  private static let numberWidth: CGFloat = 36
  private static let removeWidth: CGFloat = 26

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }
  private var isSuperset: Bool { partnerName != nil }
  private var canRemoveSets: Bool { exercise.sets.count > 1 }

  var body: some View {
    if isExpanded {
      VStack(alignment: .leading, spacing: 14) {
        editorHeader
        setTable
        actions
      }
      .padding(16)
      .onAppear { nameDraft = exercise.name }
    } else {
      Button(action: onToggle) { summary }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the name, sets, reps, weight and rest")
    }
  }

  // MARK: Closed

  private var summary: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          if isSuperset {
            Image(systemName: "link")
              .font(.footnote.bold())
              .foregroundStyle(.white)
              .padding(5)
              .background(Color.brand, in: .circle)
              .accessibilityLabel("Superset")
          }
          Text(exercise.template.displayName)
            .font(.headline.weight(.bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
        }
        Text(exercise.template.shortSummary(system))
          .font(.subheadline.weight(.medium).monospacedDigit())
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.leading)
      }
      Spacer(minLength: 0)
    }
    .padding(.leading, 16)
    .padding(.vertical, 14)
    .frame(minHeight: 68)
    .contentShape(.rect)
  }

  // MARK: Open

  private var editorHeader: some View {
    HStack(spacing: 4) {
      HStack(spacing: 8) {
        TextField("Exercise name", text: $nameDraft, axis: .vertical)
          .font(.headline.weight(.bold))
          .foregroundStyle(.white)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .submitLabel(.done)
          .focused($nameFocused)
          .onChange(of: nameDraft) { _, text in rename(text) }
          .onChange(of: nameFocused) { _, focused in
            onTyping(focused)
            if !focused { nameDraft = exercise.name }
          }
        if !nameFocused {
          Image(systemName: "pencil")
            .font(.subheadline.bold())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(minHeight: 44)
      .background(.white.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))
      .contentShape(.rect)
      .onTapGesture { nameFocused = true }

      Button("Close exercise", systemImage: "chevron.up", action: onToggle)
        .labelStyle(.iconOnly)
        .font(.footnote.bold())
        .foregroundStyle(.secondary)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .buttonStyle(.plain)
        .padding(.trailing, -12)
    }
  }

  private func rename(_ text: String) {
    // Return adds a line break in a field that wraps; here it means "done".
    if text.contains(where: \.isNewline) {
      nameDraft = text.filter { !$0.isNewline }
      nameFocused = false
      return
    }
    let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !name.isEmpty { exercise.name = name }
  }

  private var setTable: some View {
    VStack(spacing: 8) {
      HStack(spacing: 8) {
        columnTitle("Set").frame(width: Self.numberWidth)
        columnTitle("Rest").frame(maxWidth: .infinity)
        columnTitle("Reps").frame(maxWidth: .infinity)
        columnTitle(system.unitText).frame(maxWidth: .infinity)
        if canRemoveSets { Color.clear.frame(width: Self.removeWidth, height: 1) }
      }
      .accessibilityHidden(true)

      ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { index, set in
        setRow(set, number: index + 1)
      }

      Button(action: addSet) {
        HStack(spacing: 8) {
          Image(systemName: "plus")
          Text("Add Set")
        }
        .font(.subheadline.bold())
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(.white.opacity(0.08), in: .capsule)
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .disabled(exercise.sets.count >= Self.maximumSets)
      .padding(.top, 4)
    }
    .sensoryFeedback(.selection, trigger: exercise.sets.count)
  }

  private func columnTitle(_ title: String) -> some View {
    Text(title)
      .font(.footnote.weight(.semibold))
      .foregroundStyle(.secondary)
  }

  private func setRow(_ set: DraftSet, number: Int) -> some View {
    HStack(spacing: 8) {
      SessionSetMark(phase: .active, number: number, size: 32)
        .frame(width: Self.numberWidth)
        .accessibilityHidden(true)

      restCell(set, number: number)

      SetNumberCell(
        title: "Reps, set \(number)",
        keyboard: .numberPad,
        text: Binding(
          get: { "\(set.reps)" },
          set: { if let reps = Int($0), reps > 0 { apply(\.reps, min(100, reps)) } }
        ),
        onEditing: { editing(\.reps, of: set, isOpen: $0) }
      )

      SetNumberCell(
        title: "Weight in \(system.unitText), set \(number)",
        keyboard: .decimalPad,
        text: Binding(
          get: { WeightFormatting.displayText(kg: set.weightKg, system: system) },
          set: {
            guard let value = Double($0.replacingOccurrences(of: ",", with: ".")), value >= 0 else { return }
            apply(\.weightKg, WeightFormatting.kgValue(display: min(999, value), system: system))
          }
        ),
        onEditing: { editing(\.weightKg, of: set, isOpen: $0) }
      )

      if canRemoveSets {
        Button("Remove set \(number)", systemImage: "xmark") { remove(set) }
          .labelStyle(.iconOnly)
          .font(.caption.bold())
          .foregroundStyle(.secondary)
          .frame(width: Self.removeWidth, height: 44)
          .contentShape(.rect)
          .buttonStyle(.plain)
      }
    }
  }

  private func restCell(_ set: DraftSet, number: Int) -> some View {
    Button {
      endEditing()
      restBefore = exercise.sets.map(\.rest)
      restSetID = set.id
    } label: {
      Text(SetTarget.restText(set.rest))
        .qsNumberFont(17)
        .foregroundStyle(set.rest == 0 ? Color.secondary : .white)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(.white.opacity(restSetID == set.id ? 0.2 : 0.08), in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Rest after set \(number)")
    .accessibilityValue(set.rest == 0 ? "None" : "\(set.rest) seconds")
    .popover(isPresented: Binding(
      get: { restSetID == set.id },
      set: { if !$0, restSetID == set.id { restSetID = nil } }
    )) {
      RestPickerWheel(seconds: Binding(
        get: { set.rest },
        set: { setRest($0, from: set) }
      ))
      .presentationCompactAdaptation(.popover)
    }
  }

  private var actions: some View {
    HStack(spacing: 12) {
      if isSuperset || nextName != nil {
        Button {
          endEditing()
          onSuperset()
        } label: {
          HStack(spacing: 8) {
            Image(systemName: "link")
            Text(isSuperset ? "Undo superset" : "Superset with next")
          }
          .font(.subheadline.bold())
          .foregroundStyle(.white)
          .padding(.horizontal, 14)
          .frame(minHeight: 44)
          .background(Color.brand, in: .capsule)
          .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSuperset ? "Undo superset with \(partnerName ?? "")" : "Superset with \(nextName ?? "")")
      }
      Spacer(minLength: 0)
      Button("Delete exercise", systemImage: "trash.fill", role: .destructive, action: onDelete)
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .foregroundStyle(.red)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .buttonStyle(.plain)
    }
  }

  // MARK: Editing sets

  /// `set` plus the sets right below it that still have the same value. Changing
  /// set 1 fills the exercise; changing set 3 leaves the first two alone.
  private func followers<Value: Equatable>(_ value: KeyPath<DraftSet, Value>, of set: DraftSet) -> Set<UUID> {
    guard let start = exercise.sets.firstIndex(where: { $0.id == set.id }) else { return [] }
    return Set(exercise.sets[start...].prefix { $0[keyPath: value] == set[keyPath: value] }.map(\.id))
  }

  private func editing<Value: Equatable>(_ value: KeyPath<DraftSet, Value>, of set: DraftSet, isOpen: Bool) {
    editedSets = isOpen ? followers(value, of: set) : []
    onTyping(isOpen)
  }

  private func apply<Value>(_ value: WritableKeyPath<DraftSet, Value>, _ newValue: Value) {
    for index in exercise.sets.indices where editedSets.contains(exercise.sets[index].id) {
      exercise.sets[index][keyPath: value] = newValue
    }
  }

  private func setRest(_ rest: Int, from set: DraftSet) {
    guard let start = exercise.sets.firstIndex(where: { $0.id == set.id }),
      restBefore.count == exercise.sets.count else { return }
    for (index, value) in restBefore.settingRest(rest, at: start).enumerated() {
      exercise.sets[index].rest = value
    }
  }

  private func addSet() {
    endEditing()
    guard let last = exercise.sets.last else { return }
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
      exercise.sets.append(DraftSet(reps: last.reps, weightKg: last.weightKg, rest: last.rest))
    }
  }

  private func remove(_ set: DraftSet) {
    endEditing()
    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
      exercise.sets.removeAll { $0.id == set.id }
    }
  }

  private func endEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }
}

private struct SetNumberCell: View {
  let title: String
  let keyboard: UIKeyboardType
  let text: Binding<String>
  let onEditing: (Bool) -> Void
  /// Bumped when typing ends, so a half-typed number snaps back to the real value.
  @State private var editEnds = 0

  var body: some View {
    NumberPadTextField(text: text, keyboard: keyboard, fontSize: 17, maximumFontSize: 20, minimumHeight: 44) { editing in
      onEditing(editing)
      if !editing { editEnds += 1 }
    }
    .id(editEnds)
    .frame(maxWidth: .infinity)
    .frame(height: 44)
    .background(.white.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))
    .accessibilityLabel(title)
  }
}

private struct RestPickerWheel: View {
  @Binding var seconds: Int

  private var choices: [Int] {
    let base = [0] + Array(stride(from: 10, through: 60, by: 5)) + Array(stride(from: 75, through: 180, by: 15))
      + Array(stride(from: 210, through: 600, by: 30))
    return base.contains(seconds) ? base : (base + [seconds]).sorted()
  }

  var body: some View {
    Picker("Rest", selection: $seconds) {
      ForEach(choices, id: \.self) { value in
        Text(value == 0 ? "No rest" : SetTarget.restText(value))
          .font(.title3.weight(.semibold).monospacedDigit())
          .tag(value)
      }
    }
    .pickerStyle(.wheel)
    .labelsHidden()
    .frame(width: 170, height: 170)
    .preferredColorScheme(.dark)
  }
}

// MARK: - Draft

/// A planned set with an identity, so rows keep their place while sets come and go.
private struct DraftSet: Identifiable {
  let id = UUID()
  var reps: Int
  var weightKg: Double
  var rest: Int
}

private struct DraftExercise: Identifiable {
  let id: UUID
  var name: String
  var sets: [DraftSet]
  var supersetGroupId: UUID?
  /// Not shown here, only carried through so saving the routine keeps it.
  let note: String?

  init(_ template: ExerciseTemplate) {
    id = template.id
    name = template.name
    supersetGroupId = template.supersetGroupId
    note = template.note
    let planned = template.plannedSets.isEmpty ? [template.plannedSet(0)] : template.plannedSets
    sets = planned.map { DraftSet(reps: max(1, $0.reps), weightKg: $0.weightKg, rest: $0.restSeconds) }
  }

  var template: ExerciseTemplate {
    var template = ExerciseTemplate(id: id, name: name, supersetGroupId: supersetGroupId)
    template.plannedSets = sets.map { SetTarget(reps: $0.reps, weightKg: $0.weightKg, restSeconds: $0.rest) }
    template.note = note
    return template
  }
}

private extension Array where Element == DraftExercise {
  /// Same pairing rules as the stored routines.
  mutating func normalizeSupersets() {
    var templates = map(\.template)
    templates.normalizeSupersets()
    let drafts = Dictionary(map { ($0.id, $0) }) { first, _ in first }
    self = templates.compactMap { template in
      var draft = drafts[template.id]
      draft?.supersetGroupId = template.supersetGroupId
      return draft
    }
  }
}

private extension View {
  /// The list itself is inset by 16, so rows run edge to edge.
  func editorRow(top: CGFloat = 0, bottom: CGFloat = 0, @ViewBuilder background: () -> some View = { Color.clear }) -> some View {
    listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
      .listRowSeparator(.hidden)
      .listRowBackground(background())
  }
}

#Preview("New") {
  NavigationStack { RoutineEditorView(createsRoutine: true) }
    .environment(WorkoutStore())
}
