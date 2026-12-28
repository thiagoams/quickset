import Foundation

// Foundation only on purpose: `scripts/check-watch-log.sh` runs these rules off-device.

/// A workout in progress on the wrist. Saved on every change, so a crash loses no set.
struct WatchWorkout: Codable, Identifiable {
  var id = UUID()
  var routine: WorkoutRoutine
  var startedAt = Date()
  var log = WatchWorkoutLog()

  /// Same limit as the iPhone: an older one was forgotten, not paused.
  static let lifetime: TimeInterval = 12 * 60 * 60
  /// Ended this soon with no set logged, it was a tap by mistake. It leaves no trace.
  static let mistakeWindow: TimeInterval = 5 * 60

  func isMistake(_ log: WatchWorkoutLog, at date: Date = Date()) -> Bool {
    log.isEmpty && date.timeIntervalSince(startedAt) < Self.mistakeWindow
  }
}

/// What was lifted so far: sets per exercise, their numbers, and the order they came in.
struct WatchWorkoutLog: Codable, Equatable {
  private(set) var counts: [UUID: Int] = [:]
  /// Numbers set by hand, by set index: with the crown here, or typed on the iPhone.
  private var typed: [UUID: [Int: SetTarget]] = [:]
  /// Exercise of each logged set, oldest first. Undo takes back the last one.
  private var order: [UUID] = []

  static let weightStep = 2.5

  /// Exercise of the last set logged.
  var lastExercise: UUID? { order.last }

  var isEmpty: Bool { order.isEmpty }
  var totalSets: Int { order.count }

  func completed(_ exercise: ExerciseTemplate) -> Int { counts[exercise.id] ?? 0 }

  func isDone(_ exercise: ExerciseTemplate) -> Bool { completed(exercise) >= exercise.targetSets }

  func isComplete(_ routine: WorkoutRoutine) -> Bool {
    routine.targetSetsPerSession > 0 && routine.exercises.allSatisfy(isDone)
  }

  // MARK: Numbers

  /// Numbers of the set at `index` (0-based). One set by hand carries over to the sets
  /// after it until the plan itself changes, the same rule the iPhone follows.
  func target(_ exercise: ExerciseTemplate, set index: Int) -> SetTarget {
    let typed = typed[exercise.id] ?? [:]
    if let own = typed[index] { return own }
    guard let start = typed.keys.filter({ $0 < index }).max(), let last = typed[start] else {
      return exercise.plannedSet(index)
    }
    return exercise.plannedSet(index, carrying: last.reps, weightKg: last.weightKg, from: start)
  }

  /// Numbers of the next set, or of the last one when the exercise is done.
  func nextTarget(_ exercise: ExerciseTemplate) -> SetTarget {
    target(exercise, set: nextIndex(exercise))
  }

  mutating func changeReps(of exercise: ExerciseTemplate, by steps: Int) {
    changeNext(exercise) { $0.reps = min(max($0.reps + steps, 1), 100) }
  }

  mutating func changeWeight(of exercise: ExerciseTemplate, by steps: Int) {
    changeNext(exercise) { $0.weightKg = min(max($0.weightKg + Double(steps) * Self.weightStep, 0), 500) }
  }

  /// Numbers of every logged set, as the iPhone saves them.
  func loggedSets(in routine: WorkoutRoutine) -> [UUID: [SetTarget]] {
    var sets: [UUID: [SetTarget]] = [:]
    for exercise in routine.exercises where completed(exercise) > 0 {
      sets[exercise.id] = (0..<completed(exercise)).map { target(exercise, set: $0) }
    }
    return sets
  }

  private func nextIndex(_ exercise: ExerciseTemplate) -> Int {
    min(completed(exercise), max(exercise.targetSets - 1, 0))
  }

  private mutating func changeNext(_ exercise: ExerciseTemplate, _ change: (inout SetTarget) -> Void) {
    guard !isDone(exercise) else { return }
    var target = nextTarget(exercise)
    change(&target)
    typed[exercise.id, default: [:]][completed(exercise)] = target
  }

  // MARK: Logging

  mutating func add(_ exercise: ExerciseTemplate) {
    guard !isDone(exercise) else { return }
    setCount(completed(exercise) + 1, for: exercise.id)
  }

  /// Takes back the last set, whatever exercise it was in, and says which one.
  mutating func undoLast() -> UUID? {
    guard let id = order.last else { return nil }
    setCount((counts[id] ?? 1) - 1, for: id)
    return id
  }

  /// Sets logged on the iPhone. A late message (`isFresh` false) can add a set but never
  /// takes one away, and its numbers are not trusted.
  mutating func merge(
    counts remote: [UUID: Int],
    numbers: [UUID: [SetTarget]]?,
    isFresh: Bool,
    in routine: WorkoutRoutine
  ) {
    for (id, count) in remote {
      setCount(isFresh ? max(0, count) : max(counts[id] ?? 0, count), for: id)
    }
    guard isFresh, let numbers else { return }
    for exercise in routine.exercises {
      for (index, set) in (numbers[exercise.id] ?? []).prefix(completed(exercise)).enumerated() {
        let mine = target(exercise, set: index)
        guard mine.reps != set.reps || mine.weightKg != set.weightKg else { continue }
        typed[exercise.id, default: [:]][index] = SetTarget(
          reps: set.reps, weightKg: set.weightKg, restSeconds: exercise.plannedSet(index).restSeconds)
      }
    }
  }

  private mutating func setCount(_ count: Int, for id: UUID) {
    let before = counts[id] ?? 0
    counts[id] = count
    if count > before {
      order += Array(repeating: id, count: count - before)
    }
    for _ in 0..<max(0, before - count) {
      if let last = order.lastIndex(of: id) { order.remove(at: last) }
    }
  }

  // MARK: What comes next

  /// Exercise with the next set once `exercise` is done resting: its superset partner,
  /// itself, or the next one still open, going around. Nil when there is none.
  func next(after exercise: ExerciseTemplate, in routine: WorkoutRoutine) -> ExerciseTemplate? {
    if let partner = routine.partnerAfterRest(of: exercise, completed: completed) { return partner }
    let exercises = routine.exercises
    let start = exercises.firstIndex { $0.id == exercise.id } ?? 0
    return exercises.indices.lazy
      .map { exercises[(start + $0) % exercises.count] }
      .first { !isDone($0) }
  }
}
