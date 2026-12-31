import SwiftUI

/// An exercise of the routine, or the two of a superset. It never opens or closes: every
/// number is on it, and grows in its place to be turned.
struct RoutineEditorCard: View {
  let block: DraftBlock
  let draft: RoutineDraft
  let dial: BensoletaDial
  let isLifted: Bool
  @Binding var renaming: UUID?
  /// The finger on the handle, as a height on the screen. Nil once it lets go.
  let onHandle: (CGFloat?) -> Void

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var nameDraft = ""
  @FocusState private var nameFocused: Bool

  private static let cell = Color(red: 44 / 255, green: 45 / 255, blue: 50 / 255)
  private static let openCell = Color(red: 68 / 255, green: 70 / 255, blue: 76 / 255)
  private static let lifted = Color(red: 52 / 255, green: 54 / 255, blue: 60 / 255)

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }
  private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if block.exercises.count > 1 {
        RoutineSupersetTag()
          .padding(.top, 12)
          .padding(.leading, 14)
      }
      ForEach(block.exercises) { exercise in
        if exercise.id != block.exercises.first?.id {
          Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
        }
        self.exercise(exercise, hasHandle: exercise.id == block.exercises.first?.id)
      }
    }
    .background {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .fill(isLifted ? Self.lifted : RoutineExerciseTable.surface)
        .shadow(color: .black.opacity(isLifted ? 0.6 : 0), radius: 16, y: 12)
        .onTapGesture { dial.close() }
    }
  }

  private func exercise(_ exercise: DraftExercise, hasHandle: Bool) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 0) {
        if renaming == exercise.id {
          nameField(exercise)
        } else {
          menu(exercise)
        }
        if hasHandle { handle(exercise) }
      }
      .frame(minHeight: 44)
      .overlay { closer }

      ForEach(exercise.warmups) { warmup in
        VStack(spacing: 0) {
          tagRow(tag: .warmup, note: note(warmup, of: exercise), remove: warmup.id)
          cells(of: exercise, line: warmup.id, values: [
            .sets: Double(warmup.plan.sets),
            .reps: Double(warmup.plan.reps),
            .weight: display(draft.weightKg(of: warmup, in: exercise)),
            .rest: Double(warmup.plan.restSeconds)
          ])
        }
        .transition(.opacity)
      }
      ForEach(exercise.lines) { line in
        let isFirst = line.id == exercise.lines.first?.id
        VStack(spacing: 0) {
          if !isFirst {
            tagRow(tag: line.isDrop ? .drop : nil, note: line.isDrop ? "Right after, no rest" : "Then", remove: line.id)
          } else if !exercise.warmups.isEmpty {
            tagRow(tag: nil, note: "Working sets", remove: nil)
          }
          cells(of: exercise, line: line.id, values: [
            .sets: Double(line.sets),
            .reps: Double(line.reps),
            .weight: display(line.weightKg),
            .rest: Double(line.rest)
          ])
        }
        .transition(.opacity)
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 4)
    .padding(.bottom, 12)
  }

  private func display(_ kg: Double) -> Double { WeightFormatting.displayValue(kg: kg, system: system) }

  private func note(_ warmup: DraftWarmup, of exercise: DraftExercise) -> String {
    guard let percent = warmup.plan.percent else { return "Your own weight" }
    return exercise.lines[0].weightKg > 0 ? "\(percent)% of your weight" : "Bodyweight"
  }

  // MARK: Title

  private func menu(_ exercise: DraftExercise) -> some View {
    Menu {
      Button("Rename", systemImage: "pencil") {
        dial.close()
        nameDraft = exercise.name
        renaming = exercise.id
      }
      if exercise.warmups.count < WarmupPlan.maximum {
        Button(exercise.warmups.isEmpty ? "Add warmup" : "Add another warmup", systemImage: "flame") {
          change { draft.addWarmup(to: exercise.id) }
        }
      }
      Button("Add drop set", systemImage: "arrow.down.right") { change { draft.addDrop(to: exercise.id) } }
      Button("Add a different set", systemImage: "plus") { change { draft.addDifferentSet(to: exercise.id) } }
      if exercise.lines.count > 1 {
        Button("Make all sets equal", systemImage: "equal") { change { draft.makeEqual(exercise.id) } }
      }
      if block.exercises.count > 1 {
        Button("Undo superset", systemImage: "link") { change { draft.unlink(block.id) } }
      } else if let next = draft.nextToLink(block) {
        Button("Superset with \(next.name)", systemImage: "link") { change { draft.linkWithNext(block.id) } }
      }
      Divider()
      Button("Delete", systemImage: "trash", role: .destructive) { change { draft.delete(exercise.id) } }
    } label: {
      HStack(spacing: 6) {
        BensoletaStyle.text(
          exercise.name.isEmpty ? "Unnamed exercise" : exercise.name,
          font: .headline.weight(.bold),
          digits: .system(.headline, design: .rounded, weight: .bold)
        )
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        Image(systemName: "chevron.down")
          .font(.caption2.weight(.heavy))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 2)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(.rect)
    }
    .menuOrder(.fixed)
    .buttonStyle(.plain)
    .accessibilityHint("Rename, add sets, superset or delete")
  }

  private func nameField(_ exercise: DraftExercise) -> some View {
    TextField("Exercise name", text: $nameDraft)
      .font(.headline.weight(.bold))
      .foregroundStyle(.white)
      .textInputAutocapitalization(.words)
      .autocorrectionDisabled()
      .submitLabel(.done)
      .focused($nameFocused)
      .padding(.horizontal, 10)
      .frame(minHeight: 36)
      .background(.white.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
      .onAppear { nameFocused = true }
      .onChange(of: nameDraft) { _, text in
        // Kept as it is typed, so Save never misses the last letters.
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { draft.rename(exercise.id, to: name) }
      }
      .onChange(of: nameFocused) { _, focused in
        if !focused, renaming == exercise.id { renaming = nil }
      }
  }

  private func handle(_ exercise: DraftExercise) -> some View {
    Image(systemName: "line.3.horizontal")
      .font(.body.weight(.semibold))
      .foregroundStyle(.secondary)
      .frame(width: 44, height: 44)
      .contentShape(.rect)
      .gesture(FirstPan(isOn: true) { _, y in
        onHandle(y)
      } onEnd: { _ in
        onHandle(nil)
      })
      .padding(.trailing, -8)
      .accessibilityElement()
      .accessibilityLabel("Reorder \(exercise.name)")
      .accessibilityAdjustableAction { way in
        withAnimation(motion) { draft.move(block.id, by: way == .increment ? -1 : 1) }
      }
  }

  // MARK: Lines

  private func tagRow(tag: RoutineSetTag.Kind?, note: String, remove line: UUID?) -> some View {
    HStack(spacing: 8) {
      if let tag { RoutineSetTag(kind: tag) }
      BensoletaStyle.text(note, font: .footnote, digits: .system(.footnote, design: .rounded))
        .foregroundStyle(.secondary)
      Spacer(minLength: 0)
      if let line {
        Button { change { draft.removeLine(line) } } label: {
          Image(systemName: "xmark")
            .font(.footnote.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.trailing, -8)
        .accessibilityLabel("Remove these sets")
      }
    }
    .padding(.leading, 2)
    .frame(height: 36)
    .overlay { closer }
  }

  /// With a number open, a tap on the rest of the card only closes it.
  @ViewBuilder
  private var closer: some View {
    if dial.open != nil {
      Color.clear
        .contentShape(.rect)
        .onTapGesture { dial.close() }
        .accessibilityHidden(true)
    }
  }

  private func cells(of exercise: DraftExercise, line: UUID, values: [RoutineField: Double]) -> some View {
    let open = dial.open
    let isOpen = RoutineField.allCases.contains { open == .planned(line: line, $0) }
    return HStack(spacing: 6) {
      ForEach(RoutineField.allCases, id: \.self) { field in
        cell(source(field, of: exercise, line: line, value: values[field] ?? 0), field: field, value: values[field] ?? 0)
      }
    }
    .frame(height: isOpen ? 172 : 60)
    .opacity(open == nil || isOpen ? 1 : 0.45)
    .contentShape(.rect)
    // Anywhere on the line, so the finger never has to cover the number.
    .gesture(FirstPan(isOn: isOpen) { up, _ in
      dial.drag(up: up, slack: 0)
    } onEnd: { speedUp in
      dial.release(speedUp: speedUp)
    })
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if isOpen { dial.rowFrame = $0 } }
    .id(line)
  }

  private func cell(_ source: BensoletaDialSource, field: RoutineField, value: Double) -> some View {
    let isOpen = dial.open == source.number
    return Group {
      if isOpen {
        BensoletaWheel(dial: dial, source: source, caption: source.unit, size: 30, hasTop: true)
          .contentShape(.rect)
          .onTapGesture { tap(source) }
      } else {
        Button { tap(source) } label: {
          VStack(spacing: 0) {
            Text(source.text(value))
              .qsNumberFont(24, weight: .heavy)
              .monospacedDigit()
              .foregroundStyle(.white)
              .contentTransition(.numericText())
              .padding(.horizontal, 4)
            Text(source.unit)
              .font(.footnote.weight(.semibold))
              .foregroundStyle(.secondary)
          }
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(isOpen ? Self.openCell : Self.cell, in: .rect(cornerRadius: 14, style: .continuous))
    .dialNumber(source, isTyping: isOpen && dial.isTyping)
  }

  private func tap(_ source: BensoletaDialSource) {
    // Lifting the finger after a turn is not a tap.
    if !dial.justTurned { dial.tap(source) }
  }

  private func source(_ field: RoutineField, of exercise: DraftExercise, line: UUID, value: Double) -> BensoletaDialSource {
    let step: Double, unit: String
    switch field {
    case .sets: (step, unit) = (1, value == 1 ? "set" : "sets")
    case .reps: (step, unit) = (1, "reps")
    case .weight: (step, unit) = (WeightFormatting.step(system: system, exercise: exercise.name), system.unitText)
    case .rest: (step, unit) = (15, "rest")
    }
    return BensoletaDialSource(
      number: .planned(line: line, field),
      name: "\(exercise.name), \(field == .sets ? "sets" : unit)",
      unit: unit,
      step: step,
      isWeight: field == .weight,
      canType: field == .weight,
      range: RoutineDraft.range(field),
      value: { value },
      text: { field == .rest ? SetTarget.restText(Int($0)) : field == .weight ? BensoletaStyle.weight($0) : "\(Int($0))" },
      write: { draft.set(field, of: line, to: $0, system: system) }
    )
  }

  private func change(_ action: () -> Void) {
    dial.close()
    withAnimation(motion, action)
  }
}

/// WARMUP and DROP, next to the sets they name.
struct RoutineSetTag: View {
  enum Kind {
    case warmup, drop
  }

  let kind: Kind

  var body: some View {
    HStack(spacing: 4) {
      if kind == .warmup { Image(systemName: "flame.fill") }
      Text(kind == .warmup ? "WARMUP" : "DROP").tracking(0.6)
    }
    .font(.caption.weight(.heavy))
    .foregroundStyle(kind == .warmup ? .black : .white)
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(kind == .warmup ? BensoletaStyle.warmup : BensoletaStyle.typeFill, in: .capsule)
    .fixedSize()
  }
}

struct RoutineSupersetTag: View {
  var body: some View {
    Label("Superset", systemImage: "link")
      .labelIconToTitleSpacing(5)
      .font(.footnote.weight(.bold))
      .foregroundStyle(.white)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(Color.brand, in: .capsule)
  }
}

/// A vertical drag that wins over the scroll view it is in.
struct FirstPan: UIGestureRecognizerRepresentable {
  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    /// Asked when the drag starts. Turning the recognizer on and off instead loses a drag made right after the tap.
    var isOn = false

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { isOn }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
      other is UIPanGestureRecognizer
    }
  }

  var isOn: Bool
  /// How far up it went, and where the finger is on the screen.
  var onMove: (_ up: CGFloat, _ y: CGFloat) -> Void
  var onEnd: (_ speedUp: CGFloat) -> Void

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let pan = UIPanGestureRecognizer()
    pan.maximumNumberOfTouches = 1
    pan.delegate = context.coordinator
    context.coordinator.isOn = isOn
    return pan
  }

  func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
    context.coordinator.isOn = isOn
  }

  func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
    switch pan.state {
    case .began, .changed: onMove(-pan.translation(in: nil).y, pan.location(in: nil).y)
    case .ended: onEnd(-pan.velocity(in: nil).y)
    case .cancelled, .failed: onEnd(0)
    default: break
    }
  }
}
