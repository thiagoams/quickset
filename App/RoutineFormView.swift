import SwiftUI

struct RoutineFormView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss

  var editing: WorkoutRoutine?
  var onSaved: (() -> Void)? = nil

  @State private var name: String = ""
  @State private var exercises: [ExerciseTemplate] = []
  @State private var confirmDelete = false

  private var isNew: Bool { editing == nil }
  private var canSave: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private var formTitle: String { isNew ? "New Routine" : "Edit Routine" }

  var body: some View {
    NavigationStack {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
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
          .padding(.horizontal, 16)
          .padding(.top, 8)
          .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
      }
      .background(Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255).ignoresSafeArea())
      .navigationTitle(formTitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "chevron.left")
          }
          .foregroundStyle(.white)
          .accessibilityLabel("Back")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.roundedRectangle(radius: 20))
            .tint(.white)
            .foregroundStyle(.white)
            .disabled(!canSave)
        }
      }
      .preferredColorScheme(.dark)
      .interactiveDismissDisabled()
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
    VStack(alignment: .leading, spacing: 8) {
      Text("Routine name")
        .qsFont(18, weight: .semibold)
        .foregroundStyle(.white)

      TextField("e.g. Chest", text: $name)
        .qsFont(32, weight: .bold)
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
        .qsFont(28, weight: .bold)
        .foregroundStyle(.white)

      let rows = exerciseRows
      ForEach(Array(rows.enumerated()), id: \.element) { item in
        let row = item.element
        if row.count == 2 {
          supersetBracket(first: row[0], second: row[1], scrollTo: scrollTo)
        } else {
          editorCard(for: row[0], scrollTo: scrollTo)
        }

        if item.offset < rows.count - 1,
          row.count == 1,
          rows[item.offset + 1].count == 1
        {
          supersetLinkButton(rows[item.offset + 1][0], with: row[0])
        }
      }

      QSGlassButton(
        title: "Add Exercise",
        systemImage: "plus",
        tint: Color(white: 0.17),
        ink: .white
      ) {
        withAnimation {
          exercises.append(ExerciseTemplate(name: ""))
        }
      }
    }
  }

  /// Display rows: singles as `[id]`, superset pairs as `[firstId, secondId]`.
  private var exerciseRows: [[UUID]] {
    var rows: [[UUID]] = []
    var index = 0
    while index < exercises.count {
      let exercise = exercises[index]
      if let group = exercise.supersetGroupId,
        index + 1 < exercises.count,
        exercises[index + 1].supersetGroupId == group
      {
        rows.append([exercise.id, exercises[index + 1].id])
        index += 2
      } else {
        rows.append([exercise.id])
        index += 1
      }
    }
    return rows
  }

  private func binding(for id: UUID) -> Binding<ExerciseTemplate> {
    Binding(
      get: { exercises.first(where: { $0.id == id }) ?? ExerciseTemplate(name: "") },
      set: { newValue in
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return }
        exercises[index] = newValue
      }
    )
  }

  private func editorCard(for id: UUID, scrollTo: @escaping (String) -> Void) -> some View {
    ExerciseEditorCard(
      exercise: binding(for: id),
      onDelete: {
        withAnimation {
          exercises.removeAll { $0.id == id }
          exercises.normalizeSupersets()
        }
      },
      onMoveFrom: { draggedId in
        moveExercise(id: draggedId, to: id)
      },
      onNameFocused: {
        scrollTo("exercise-suggest-\(id.uuidString)")
      }
    )
  }

  private func supersetBracket(
    first: UUID,
    second: UUID,
    scrollTo: @escaping (String) -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        HStack(spacing: 6) {
          Image(systemName: "link")
            .font(.caption.weight(.black))
          Text("SUPERSET")
            .font(.caption.bold())
            .tracking(1.2)
        }
        .foregroundStyle(Color.brand)

        Spacer()

        Button {
          withAnimation(.easeInOut(duration: 0.25)) {
            unlinkSuperset(containing: first)
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "scissors")
              .font(.caption.weight(.bold))
            Text("Unlink")
              .font(.caption.bold())
          }
          .foregroundStyle(.white.opacity(0.75))
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(Color(white: 0.2), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Unlink superset")
      }
      .padding(.horizontal, 4)

      editorCard(for: first, scrollTo: scrollTo)
      editorCard(for: second, scrollTo: scrollTo)
    }
    .padding(10)
    .background(
      Color.brand.opacity(0.07),
      in: RoundedRectangle(cornerRadius: 22, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .strokeBorder(Color.brand.opacity(0.5), lineWidth: 1.5)
    )
  }

  private func supersetLinkButton(_ a: UUID, with b: UUID) -> some View {
    HStack {
      Spacer()
      Button {
        withAnimation(.easeInOut(duration: 0.25)) {
          linkSuperset(a, b)
        }
      } label: {
        HStack(spacing: 6) {
          Image(systemName: "link")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
          Text("Superset")
            .font(.caption.bold())
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(white: 0.17), in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Link as superset")
      Spacer()
    }
    .padding(.vertical, -6)
  }

  private func linkSuperset(_ a: UUID, _ b: UUID) {
    let group = UUID()
    for id in [a, b] {
      guard let index = exercises.firstIndex(where: { $0.id == id }) else { return }
      exercises[index].supersetGroupId = group
    }
    exercises.normalizeSupersets()
  }

  private func unlinkSuperset(containing id: UUID) {
    guard let group = exercises.first(where: { $0.id == id })?.supersetGroupId else { return }
    for index in exercises.indices where exercises[index].supersetGroupId == group {
      exercises[index].supersetGroupId = nil
    }
  }

  private func moveExercise(id dragged: String, to target: UUID) {
    guard let from = exercises.firstIndex(where: { $0.id.uuidString == dragged }),
          let to = exercises.firstIndex(where: { $0.id == target }),
          from != to
    else { return }
    withAnimation(.easeInOut(duration: 0.2)) {
      exercises.move(fromOffsets: IndexSet(integer: from), toOffset: from < to ? to + 1 : to)
      exercises.normalizeSupersets()
    }
  }

  private var deleteRoutineButton: some View {
    QSGlassButton(
      title: "Delete Routine",
      systemImage: "trash",
      tint: Color(white: 0.22),
      ink: Color.red.opacity(0.9)
    ) {
      confirmDelete = true
    }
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
    var validExercises = exercises.filter {
      !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
    }
    validExercises.normalizeSupersets()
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

struct ExerciseEditorCard: View {
  struct InlineReordering {
    let up: (() -> Void)?
    let down: (() -> Void)?
  }

  @Binding var exercise: ExerciseTemplate
  var onDelete: () -> Void
  var onMoveFrom: ((String) -> Void)? = nil
  var onNameFocused: () -> Void = {}
  var inlineReordering: InlineReordering?
  var focusNameOnAppear = false

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var showRestPicker = false
  @State private var isDropTarget = false
  @State private var repsBySet: [Int] = []
  @State private var weightKgBySet: [Double] = []
  @State private var weightInput: [String] = []
  @State private var restInput = ""
  @State private var applySourceSet: Int?
  @FocusState private var nameFocused: Bool

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }
  private var fieldFill: Color { Color(white: 0.2) }
  private var isInline: Bool { inlineReordering != nil }
  private var inlineFieldFill: Color { .white.opacity(0.055) }
  private static let inlineSetSpacing: CGFloat = 12

  var body: some View {
    VStack(alignment: .leading, spacing: isInline ? 16 : 14) {
      titleRow
      if let inlineReordering {
        VStack(spacing: 12) {
          setTable
          inlineAddSetButton
          Divider()
          inlineRestTimerRow
          Divider()
          inlineActions(inlineReordering)
        }
        .padding(.horizontal, 8)
      } else {
        setTable
        addSetButton
        restTimerRow
      }
    }
    .padding(isInline ? 0 : 16)
    .background(
      isInline ? Color.clear : Color(white: isDropTarget ? 0.18 : 0.12),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .onAppear {
      syncDrafts()
      restInput = "\(exercise.restSeconds)"
      if focusNameOnAppear { nameFocused = true }
    }
    .onChange(of: exercise.targetSets) { _, _ in syncDrafts() }
    .dropDestination(for: String.self) { items, _ in
      guard let onMoveFrom, let id = items.first else { return false }
      onMoveFrom(id)
      return true
    } isTargeted: { isDropTarget = onMoveFrom != nil && $0 }
    .sheet(isPresented: $showRestPicker) {
      RestDurationPickerSheet(seconds: exercise.restSeconds) { value in
        exercise.restSeconds = value
      }
    }
  }

  private var titleRow: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !isInline {
        exerciseActions
      }
      nameField

      if nameFocused, !nameSuggestions.isEmpty {
        suggestionList
          .frame(maxHeight: suggestionPeekHeight, alignment: .top)
          .clipped()
          .id("exercise-suggest-\(exercise.id.uuidString)")
      }
    }
  }

  private var nameField: some View {
    TextField("Exercise name", text: $exercise.name, axis: isInline ? .vertical : .horizontal)
      .font(isInline ? .subheadline.bold() : .qsScaled(size: 32, weight: .bold))
      .foregroundStyle(.white)
      .padding(.horizontal, isInline ? 12 : 16)
      .padding(.vertical, isInline ? 8 : 14)
      .frame(maxWidth: .infinity, minHeight: isInline ? 44 : nil, alignment: .leading)
      .background(isInline ? inlineFieldFill : fieldFill, in: .rect(cornerRadius: isInline ? 12 : 14))
      .focused($nameFocused)
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .onChange(of: nameFocused) { _, focused in
        if focused { onNameFocused() }
      }
  }

  private var deleteButton: some View {
    Button(role: .destructive, action: onDelete) {
      Label("Delete exercise", systemImage: isInline ? "trash.fill" : "minus.circle.fill")
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .foregroundStyle(.red)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }

  private func inlineActions(_ reordering: InlineReordering) -> some View {
    HStack(spacing: 40) {
      moveButton("Move exercise up", image: "arrow.up", action: reordering.up)
      moveButton("Move exercise down", image: "arrow.down", action: reordering.down)
      Spacer(minLength: 0)
      deleteButton
    }
    .padding(.horizontal, -4)
  }

  private var exerciseActions: some View {
    HStack(spacing: 4) {
      deleteButton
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
  }

  private func moveButton(_ title: String, image: String, action: (() -> Void)?) -> some View {
    Button {
      action?()
    } label: {
      Label(title, systemImage: image)
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(action == nil)
    .opacity(action == nil ? 0.4 : 1)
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
    VStack(spacing: isInline ? 4 : 8) {
      if isInline {
        inlineSetColumns(Text("Set"), Text("reps"), Text(measurementSystem.weightLabel.lowercased()))
          .font(.subheadline.bold())
          .foregroundStyle(.secondary)
      } else {
        HStack(spacing: 8) {
          columnHeader("SET", width: 44)
          columnHeader("REPS")
          columnHeader(measurementSystem.weightLabel)
        }
      }

      List {
        ForEach(tableRowIDs, id: \.self) { row in
          switch row {
          case .set(let index):
            setRow(index: index)
              .listRowInsets(EdgeInsets(
                top: isInline ? 0 : 4,
                leading: 0,
                bottom: isInline ? inlineSetBottomSpacing(at: index) : 4,
                trailing: 0
              ))
              .listRowSeparator(.hidden)
              .listRowBackground(Color.clear)
              .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if exercise.targetSets > 1 {
                  Button(role: .destructive) {
                    removeSet(at: index)
                  } label: {
                    Label("Delete", systemImage: isInline ? "trash.fill" : "trash")
                  }
                  .tint(.red)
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
    CGFloat(setCount) * (isInline ? 44 : 56) + (applySourceSet == nil ? 0 : 36)
      + (isInline ? CGFloat(setCount - 1) * Self.inlineSetSpacing : 0)
  }

  private func inlineSetBottomSpacing(at index: Int) -> CGFloat {
    index < setCount - 1 ? Self.inlineSetSpacing : 0
  }

  private func inlineSetColumns<Index: View, Reps: View, Weight: View>(
    _ index: Index, _ reps: Reps, _ weight: Weight
  ) -> some View {
    HStack(spacing: 0) {
      index.frame(width: 44, alignment: .leading)
      Spacer(minLength: 8)
      reps.frame(width: 64, alignment: .leading)
      Spacer(minLength: 8).frame(maxWidth: 52)
      weight.frame(width: 64, alignment: .leading)
    }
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
    let reps = numberField(text: repsText(at: index), keyboard: .numberPad)
      .accessibilityLabel("Reps for set \(index + 1)")
    let weight = numberField(text: weightText(at: index), keyboard: .decimalPad, index: index)
      .accessibilityLabel("Weight for set \(index + 1)")

    return Group {
      if isInline {
        inlineSetColumns(Text("\(index + 1)").font(.subheadline.bold().monospacedDigit()), reps, weight)
      } else {
        HStack(spacing: 8) {
          Text("\(index + 1)")
            .qsNumberFont(14)
            .frame(width: 44, height: 44)
            .background(fieldFill, in: .rect(cornerRadius: 8))
          reps
          weight
        }
      }
    }
  }

  private func numberField(text: Binding<String>, keyboard: UIKeyboardType, index: Int? = nil) -> some View {
    NumberPadTextField(
      text: text,
      keyboard: keyboard,
      fontSize: isInline ? 15 : 17,
      maximumFontSize: isInline ? 17 : nil,
      minimumHeight: isInline ? 44 : nil,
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
    .frame(height: isInline ? 44 : nil)
    .padding(.vertical, isInline ? 0 : 12)
    .frame(maxWidth: .infinity, minHeight: isInline ? 44 : 22)
    .background(isInline ? inlineFieldFill : fieldFill, in: .rect(cornerRadius: isInline ? 8 : 10))
  }

  private var inlineAddSetButton: some View {
    Button(action: addSet) {
      Label("Add Set", systemImage: "plus")
        .font(.subheadline.bold())
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(inlineFieldFill, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(exercise.targetSets >= 20)
  }

  private var inlineRestTimerRow: some View {
    HStack(spacing: 8) {
      Label {
        Text("Rest timer")
      } icon: {
        Image(systemName: "timer")
          .font(.title3.weight(.semibold))
      }
      Spacer(minLength: 0)
      HStack(spacing: 0) {
        NumberPadTextField(text: restSecondsText, keyboard: .numberPad, fontSize: 15, maximumFontSize: 17, minimumHeight: 44) { editing in
          if !editing { restInput = "\(exercise.restSeconds)" }
        }
        .accessibilityLabel("Rest in seconds")
        .frame(width: 44, height: 44)
        Text("s")
          .padding(.leading, -4)
          .padding(.trailing, 12)
          .accessibilityHidden(true)
      }
      .background(.white.opacity(0.09), in: .capsule)
    }
    .font(.subheadline.bold())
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
            .foregroundStyle(.white)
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
          .qsNumberFont(15)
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

  private var restSecondsText: Binding<String> {
    Binding(
      get: { restInput },
      set: { text in
        restInput = text
        if let seconds = Int(text) {
          exercise.restSeconds = min(600, max(0, seconds))
        }
      }
    )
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
