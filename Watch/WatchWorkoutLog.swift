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
  /// Exercise of each logged set, oldest first, or the warmup's own id. Undo takes back
  /// the last one.
  private var order: [UUID] = []
  /// Sets as changed on the iPhone mid-workout. Optional, like the next one, so a workout
  /// saved by an older build still opens.
  private var plans: [UUID: [SetTarget]]?
  /// When the numbers of an exercise were last changed by hand, here or on the iPhone.
  private var changedAt: [UUID: Date]?
  /// Warmups by exercise, once one was changed or logged, here or on the iPhone. Until then
  /// an exercise has the ones of the routine.
  private(set) var warmups: [UUID: WarmupList]?

  /// Exercise of the last set logged.
  var lastExercise: UUID? { order.last.map { warmupOwner($0) ?? $0 } }

  var isEmpty: Bool { order.isEmpty }
  var totalSets: Int { counts.values.reduce(0, +) }

  func completed(_ exercise: ExerciseTemplate) -> Int { counts[exercise.id] ?? 0 }

  func isDone(_ exercise: ExerciseTemplate) -> Bool { completed(exercise) >= exercise.targetSets }

  func completedExercises(in routine: WorkoutRoutine) -> Int {
    routine.exercises.count { $0.targetSets > 0 && isDone($0) }
  }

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

  /// Numbers of the next set, or of the last one when the exercise is done. A warmup still
  /// to do comes first.
  func nextTarget(_ exercise: ExerciseTemplate) -> SetTarget {
    if let warmup = nextWarmup(exercise) {
      return SetTarget(reps: warmup.reps, weightKg: warmup.weightKg, restSeconds: warmup.restSeconds ?? exercise.restSeconds)
    }
    return target(exercise, set: nextIndex(exercise))
  }

  mutating func changeReps(of exercise: ExerciseTemplate, by steps: Int) {
    changeNext(exercise) { $0.reps = min(max($0.reps + steps, 1), 100) }
  }

  mutating func changeWeight(of exercise: ExerciseTemplate, by steps: Int) {
    changeNext(exercise) { $0.weightKg = Self.weight($0.weightKg, of: exercise, by: steps) }
  }

  static func weight(_ kg: Double, of exercise: ExerciseTemplate, by steps: Int) -> Double {
    min(max(WeightStep.value(from: kg, by: Double(steps), step: WeightStep.kg(for: exercise.name)), 0), 500)
  }

  /// Numbers of every logged set, as the iPhone saves them.
  func loggedSets(in routine: WorkoutRoutine) -> [UUID: [SetTarget]] {
    var sets: [UUID: [SetTarget]] = [:]
    for exercise in routine.exercises where completed(exercise) > 0 {
      sets[exercise.id] = (0..<completed(exercise)).map { target(exercise, set: $0) }
    }
    return sets
  }

  /// The routine with what was changed on the iPhone since the workout started.
  func updated(_ routine: WorkoutRoutine) -> WorkoutRoutine {
    guard let plans else { return routine }
    var routine = routine
    for index in routine.exercises.indices {
      guard let sets = plans[routine.exercises[index].id] else { continue }
      routine.exercises[index].plannedSets = sets
    }
    return routine
  }

  /// Numbers changed by hand, for the iPhone.
  func setNumbers(in routine: WorkoutRoutine) -> [UUID: SetNumbers] {
    var numbers: [UUID: SetNumbers] = [:]
    for exercise in routine.exercises {
      guard let date = changedAt?[exercise.id] else { continue }
      numbers[exercise.id] = SetNumbers(
        sets: (0..<max(0, exercise.targetSets)).map { target(exercise, set: $0) },
        changedAt: date
      )
    }
    return numbers
  }

  /// Numbers from the iPhone. Older than the last change made here, they are ignored.
  mutating func take(_ numbers: [UUID: SetNumbers], in routine: WorkoutRoutine) {
    for exercise in routine.exercises {
      guard let new = numbers[exercise.id], !new.sets.isEmpty,
        new.changedAt > changedAt?[exercise.id] ?? .distantPast
      else { continue }
      // What was lifted stays. Everything after it follows the new numbers.
      var lifted: [Int: SetTarget] = [:]
      var sets = new.sets
      for index in 0..<completed(exercise) {
        let mine = target(exercise, set: index)
        lifted[index] = mine
        // In the plan too, or the last weight lifted would carry over the new one.
        if sets.indices.contains(index) {
          sets[index].reps = mine.reps
          sets[index].weightKg = mine.weightKg
        }
      }
      typed[exercise.id] = lifted
      plans = (plans ?? [:]).merging([exercise.id: sets]) { $1 }
      stamp(exercise.id, at: new.changedAt)
    }
  }

  private mutating func stamp(_ id: UUID, at date: Date = Date()) {
    changedAt = (changedAt ?? [:]).merging([id: date]) { $1 }
  }

  private func nextIndex(_ exercise: ExerciseTemplate) -> Int {
    min(completed(exercise), max(exercise.targetSets - 1, 0))
  }

  private mutating func changeNext(_ exercise: ExerciseTemplate, _ change: (inout SetTarget) -> Void) {
    guard !isDone(exercise) else { return }
    var target = nextTarget(exercise)
    change(&target)
    if let warmup = nextWarmup(exercise) {
      changeWarmup(warmup.id, of: exercise) {
        if $0.weightKg != target.weightKg { $0.hasOwnWeight = true }
        $0.reps = target.reps
        $0.weightKg = target.weightKg
      }
      return
    }
    typed[exercise.id, default: [:]][completed(exercise)] = target
    stamp(exercise.id)
  }

  // MARK: Warmups

  func warmupSets(_ exercise: ExerciseTemplate) -> [WarmupSet] {
    warmups?[exercise.id]?.sets ?? exercise.plannedWarmups()
  }

  func nextWarmup(_ exercise: ExerciseTemplate) -> WarmupSet? {
    isDone(exercise) ? nil : warmupSets(exercise).first { !$0.isDone }
  }

  mutating func logWarmup(_ warmup: WarmupSet, of exercise: ExerciseTemplate) {
    changeWarmup(warmup.id, of: exercise) { $0.isDone = true }
    order.append(warmup.id)
  }

  /// Warmups from the iPhone. Says whether one was logged there.
  mutating func take(warmups new: [UUID: WarmupList]) -> Bool {
    var logged = false
    for (id, list) in new where list.changedAt > warmups?[id]?.changedAt ?? .distantPast {
      let before = Set((warmups?[id]?.sets ?? []).filter(\.isDone).map(\.id))
      let after = list.sets.filter(\.isDone).map(\.id)
      order.removeAll { before.contains($0) && !after.contains($0) }
      let added = after.filter { !before.contains($0) }
      order += added
      logged = logged || !added.isEmpty
      warmups = (warmups ?? [:]).merging([id: list]) { $1 }
    }
    return logged
  }

  /// Something here the iPhone has not heard about, going by what it just sent.
  func isAhead(of numbers: [UUID: SetNumbers], warmups theirs: [UUID: WarmupList]) -> Bool {
    (changedAt ?? [:]).contains { $0.value > numbers[$0.key]?.changedAt ?? .distantPast }
      || (warmups ?? [:]).contains { $0.value.changedAt > theirs[$0.key]?.changedAt ?? .distantPast }
  }

  private func warmupOwner(_ id: UUID) -> UUID? {
    warmups?.first { $0.value.sets.contains { $0.id == id } }?.key
  }

  private mutating func changeWarmup(_ id: UUID, of exercise: ExerciseTemplate, _ change: (inout WarmupSet) -> Void) {
    if warmups?[exercise.id] == nil {
      let list = WarmupList(sets: warmupSets(exercise), changedAt: Date())
      warmups = (warmups ?? [:]).merging([exercise.id: list]) { $1 }
    }
    changeWarmup(id, of: exercise.id, change)
  }

  private mutating func changeWarmup(_ id: UUID, of exercise: UUID, _ change: (inout WarmupSet) -> Void) {
    guard var list = warmups?[exercise], let index = list.sets.firstIndex(where: { $0.id == id }) else { return }
    change(&list.sets[index])
    list.changedAt = Date()
    warmups?[exercise] = list
  }

  // MARK: Logging

  mutating func add(_ exercise: ExerciseTemplate) {
    guard !isDone(exercise) else { return }
    setCount(completed(exercise) + 1, for: exercise.id)
  }

  /// Takes back the last set, whatever exercise it was in, and says which one.
  mutating func undoLast() -> UUID? {
    guard let id = order.last else { return nil }
    if let owner = warmupOwner(id) {
      order.removeLast()
      changeWarmup(id, of: owner) { $0.isDone = false }
      return owner
    }
    setCount((counts[id] ?? 1) - 1, for: id)
    // The set taken back keeps its numbers here, so the iPhone has to offer the same.
    stamp(id)
    return id
  }

  /// Sets logged on the iPhone. A late message (`isFresh` false) can add a set but never
  /// takes one away, and its numbers are not trusted. `known` are the changes by hand the
  /// iPhone had heard about.
  mutating func merge(
    counts remote: [UUID: Int],
    numbers: [UUID: [SetTarget]]?,
    known: [UUID: SetNumbers]? = nil,
    isFresh: Bool,
    in routine: WorkoutRoutine
  ) {
    // Changed here while the iPhone was logging that very set: meant for the next one now.
    var pending: [UUID: SetTarget] = [:]
    for exercise in routine.exercises {
      guard let mine = changedAt?[exercise.id], mine > known?[exercise.id]?.changedAt ?? .distantPast else { continue }
      pending[exercise.id] = typed[exercise.id]?[completed(exercise)]
    }
    let before = counts
    defer {
      for exercise in routine.exercises where completed(exercise) > before[exercise.id] ?? 0 {
        guard let target = pending[exercise.id], !isDone(exercise) else { continue }
        typed[exercise.id, default: [:]][completed(exercise)] = target
      }
    }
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
