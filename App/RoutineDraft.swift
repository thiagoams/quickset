import SwiftUI

/// A run of equal sets, which is how a routine is written down: 4 sets of 8 at 60 kg.
struct DraftLine: Identifiable, Equatable {
  let id = UUID()
  var sets: Int
  var reps: Int
  var weightKg: Double
  /// Rest after each of its sets, except one that goes straight into a drop.
  var rest: Int
  /// Starts right after the line before it, with no rest.
  var isDrop = false
}

struct DraftWarmup: Identifiable, Equatable {
  let id = UUID()
  var plan: WarmupPlan
}

struct DraftExercise: Identifiable, Equatable {
  let id: UUID
  var name: String
  var warmups: [DraftWarmup]
  /// Never empty.
  var lines: [DraftLine]
  /// Not shown here, only carried through so saving the routine keeps it.
  let note: String?

  init(_ template: ExerciseTemplate) {
    id = template.id
    name = template.name
    note = template.note
    warmups = (template.warmups ?? []).map { DraftWarmup(plan: $0) }
    lines = Self.lines(template.plannedSets.isEmpty ? [template.plannedSet(0)] : template.plannedSets)
  }

  var template: ExerciseTemplate {
    var template = ExerciseTemplate(id: id, name: name)
    template.plannedSets = planned
    template.note = note
    template.warmups = warmups.isEmpty ? nil : warmups.map(\.plan)
    return template
  }

  private static func lines(_ planned: [SetTarget]) -> [DraftLine] {
    func drops(into index: Int) -> Bool {
      planned.indices.contains(index) && index > 0
        && planned[index - 1].restSeconds == 0 && planned[index].weightKg < planned[index - 1].weightKg
    }
    var lines: [DraftLine] = []
    for (index, set) in planned.enumerated() {
      if index > 0, !drops(into: index), planned[index - 1].reps == set.reps, planned[index - 1].weightKg == set.weightKg,
        planned[index - 1].restSeconds == set.restSeconds || drops(into: index + 1) {
        lines[lines.count - 1].sets += 1
      } else {
        lines.append(DraftLine(
          sets: 1, reps: max(1, set.reps), weightKg: set.weightKg, rest: set.restSeconds, isDrop: drops(into: index)
        ))
      }
    }
    // One set that goes into a drop has no rest to show, so it borrows the one after it.
    for index in lines.indices.dropLast().reversed()
    where lines[index + 1].isDrop && lines[index].sets == 1 && lines[index].rest == 0 {
      lines[index].rest = lines[index + 1].rest
    }
    return lines
  }

  private var planned: [SetTarget] {
    lines.enumerated().flatMap { index, line in
      let intoDrop = lines.indices.contains(index + 1) && lines[index + 1].isDrop
      return (0..<line.sets).map { set in
        SetTarget(
          reps: line.reps,
          weightKg: line.weightKg,
          restSeconds: intoDrop && set == line.sets - 1 ? 0 : line.rest
        )
      }
    }
  }
}

/// What moves as one: an exercise, or the two of a superset.
struct DraftBlock: Identifiable, Equatable {
  let id = UUID()
  var exercises: [DraftExercise]
  var group: UUID?
}

/// The routine while it is being edited. Nothing is saved from here.
@MainActor @Observable
final class RoutineDraft {
  struct Removal: Equatable {
    let id = UUID()
    let text: String
    let blocks: [DraftBlock]
  }

  private(set) var blocks: [DraftBlock]
  /// The last thing taken out, to bring back.
  var removal: Removal?
  /// The last line put in, to bring it into view.
  private(set) var added: UUID?

  init(_ exercises: [ExerciseTemplate]) {
    var exercises = exercises
    exercises.normalizeSupersets()
    blocks = exercises.supersetRows.map { row in
      DraftBlock(exercises: row.map(DraftExercise.init), group: row.count == 2 ? row[0].supersetGroupId : nil)
    }
  }

  var isEmpty: Bool { blocks.isEmpty }

  var templates: [ExerciseTemplate] {
    blocks.flatMap { block in
      block.exercises.map { exercise in
        var template = exercise.template
        template.supersetGroupId = block.group
        return template
      }
    }
  }

  // MARK: Numbers

  static func range(_ field: RoutineField) -> ClosedRange<Double> {
    switch field {
    case .sets: return 1...20
    case .reps: return 1...100
    case .weight: return 0...999
    case .rest: return 0...600
    }
  }

  func weightKg(of warmup: DraftWarmup, in exercise: DraftExercise) -> Double {
    warmup.plan.weightKg(of: exercise.lines[0].weightKg, step: WeightFormatting.savedStepKg(for: exercise.name))
  }

  /// `value` in the lifter's unit.
  func set(_ field: RoutineField, of line: UUID, to value: Double, system: MeasurementSystem) {
    let kg = WeightFormatting.kgValue(display: value, system: system)
    edit { exercise in
      if let index = exercise.lines.firstIndex(where: { $0.id == line }) {
        switch field {
        case .sets: exercise.lines[index].sets = Int(value)
        case .reps: exercise.lines[index].reps = Int(value)
        case .weight: exercise.lines[index].weightKg = kg
        case .rest: exercise.lines[index].rest = Int(value)
        }
      } else if let index = exercise.warmups.firstIndex(where: { $0.id == line }) {
        switch field {
        case .sets: exercise.warmups[index].plan.sets = Int(value)
        case .reps: exercise.warmups[index].plan.reps = Int(value)
        case .weight:
          exercise.warmups[index].plan.percent = nil
          exercise.warmups[index].plan.weightKg = kg
        case .rest: exercise.warmups[index].plan.restSeconds = Int(value)
        }
      }
    }
  }

  // MARK: Exercises

  func rename(_ id: UUID, to name: String) { edit(id) { $0.name = name } }

  func add(_ exercises: [ExerciseTemplate]) {
    blocks += exercises.map { DraftBlock(exercises: [DraftExercise($0)]) }
  }

  func replace(with exercises: [ExerciseTemplate]) {
    blocks = []
    add(exercises)
  }

  func addWarmup(to id: UUID) {
    edit(id) { exercise in
      guard exercise.warmups.count < WarmupPlan.maximum else { return }
      let warmup = DraftWarmup(plan: WarmupPlan(
        reps: exercise.lines[0].reps,
        percent: exercise.warmups.isEmpty ? 60 : 80
      ))
      exercise.warmups.append(warmup)
      added = warmup.id
    }
  }

  func addDrop(to id: UUID) {
    edit(id) { exercise in
      guard let last = exercise.lines.last else { return }
      let step = WeightFormatting.savedStepKg(for: exercise.name)
      exercise.lines.append(DraftLine(
        sets: 1,
        reps: last.reps,
        weightKg: (last.weightKg * 0.7 / step).rounded() * step,
        rest: last.rest,
        isDrop: true
      ))
      added = exercise.lines.last?.id
    }
  }

  func addDifferentSet(to id: UUID) {
    edit(id) { exercise in
      guard let last = exercise.lines.last else { return }
      exercise.lines.append(DraftLine(sets: 1, reps: last.reps, weightKg: last.weightKg, rest: last.rest))
      added = exercise.lines.last?.id
    }
  }

  /// Every set like the first ones. The number of sets and the warmups stay.
  func makeEqual(_ id: UUID) {
    edit(id) { exercise in
      let total = exercise.lines.reduce(0) { $0 + $1.sets }
      exercise.lines[0].sets = min(20, total)
      exercise.lines.removeSubrange(1...)
    }
  }

  func removeLine(_ line: UUID) {
    removal = Removal(text: "Sets removed", blocks: blocks)
    edit { exercise in
      exercise.warmups.removeAll { $0.id == line }
      if exercise.lines.count > 1 { exercise.lines.removeAll { $0.id == line } }
      exercise.lines[0].isDrop = false
    }
  }

  func delete(_ id: UUID) {
    guard let exercise = blocks.lazy.flatMap(\.exercises).first(where: { $0.id == id }) else { return }
    removal = Removal(text: "\(exercise.name) removed", blocks: blocks)
    for index in blocks.indices {
      blocks[index].exercises.removeAll { $0.id == id }
      if blocks[index].exercises.count < 2 { blocks[index].group = nil }
    }
    blocks.removeAll(where: \.exercises.isEmpty)
  }

  func undoRemoval() {
    if let removal { blocks = removal.blocks }
    removal = nil
  }

  // MARK: Order

  /// The exercise below this block, when the two can become a superset.
  func nextToLink(_ block: DraftBlock) -> DraftExercise? {
    guard block.exercises.count == 1, let index = blocks.firstIndex(where: { $0.id == block.id }),
      blocks.indices.contains(index + 1), blocks[index + 1].exercises.count == 1 else { return nil }
    return blocks[index + 1].exercises[0]
  }

  func linkWithNext(_ id: UUID) {
    guard let index = blocks.firstIndex(where: { $0.id == id }), nextToLink(blocks[index]) != nil else { return }
    let next = blocks.remove(at: index + 1)
    blocks[index].exercises += next.exercises
    blocks[index].group = UUID()
  }

  func unlink(_ id: UUID) {
    guard let index = blocks.firstIndex(where: { $0.id == id }), blocks[index].exercises.count == 2 else { return }
    let second = blocks[index].exercises.removeLast()
    blocks[index].group = nil
    blocks.insert(DraftBlock(exercises: [second]), at: index + 1)
  }

  func move(_ id: UUID, by way: Int) {
    guard let index = blocks.firstIndex(where: { $0.id == id }), blocks.indices.contains(index + way) else { return }
    blocks.swapAt(index, index + way)
  }

  private func edit(_ id: UUID? = nil, _ change: (inout DraftExercise) -> Void) {
    for block in blocks.indices {
      for index in blocks[block].exercises.indices where id == nil || blocks[block].exercises[index].id == id {
        var exercise = blocks[block].exercises[index]
        change(&exercise)
        if exercise != blocks[block].exercises[index] { blocks[block].exercises[index] = exercise }
      }
    }
  }
}
