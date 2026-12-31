// Run it from the project root:
//   ./scripts/check-watch-log.sh
import Foundation

var failed = 0
func check(_ name: String, _ passes: Bool) {
  print("\(passes ? "PASS" : "FAIL")  \(name)")
  if !passes { failed += 1 }
}

func exercise(_ name: String, sets: Int = 3, reps: Int = 10, kg: Double = 45, group: UUID? = nil) -> ExerciseTemplate {
  ExerciseTemplate(name: name, targetSets: sets, targetReps: reps, targetWeightKg: kg, supersetGroupId: group)
}

let bench = exercise("Bench")
let fly = exercise("Fly", kg: 14)
let dips = exercise("Dips", kg: 5)
let curls = exercise("Dumbbell Curl", kg: 12.5)
let routine = WorkoutRoutine(name: "Chest", exercises: [bench, fly, dips])

do {
  var log = WatchWorkoutLog()
  log.add(bench); log.add(fly); log.add(bench)
  check("Undo takes back the last set, not the last of an exercise", log.undoLast() == bench.id && log.completed(bench) == 1)
  check("Undo follows the order across exercises", log.undoLast() == fly.id && log.completed(fly) == 0 && log.completed(bench) == 1)
  check("Undo down to nothing", log.undoLast() == bench.id && log.isEmpty && log.undoLast() == nil)
}

do {
  var log = WatchWorkoutLog()
  log.changeWeight(of: curls, by: 1)
  check("Dumbbells go by 2 and land on real ones", log.nextTarget(curls).weightKg == 14)
  log.changeWeight(of: curls, by: 2)
  check("Dumbbells: 14 to 18", log.nextTarget(curls).weightKg == 18)
  check("Down from between two", WeightStep.value(from: 12.5, by: -1, step: 2) == 12 && WeightStep.value(from: 12.5, by: -2, step: 2) == 10)
  check("Cables and bars go by 2.5", WeightStep.kg(for: "Cable Lateral Raise") == 2.5 && WeightStep.kg(for: "Barbell Curl") == 2.5)
  check("Dumbbells without the word", WeightStep.kg(for: "Lateral Raise") == 2 && WeightStep.kg(for: "Hammer Curl") == 2)
}

do {
  var log = WatchWorkoutLog()
  for _ in 0..<5 { log.add(bench) }
  check("No more sets than planned", log.completed(bench) == 3 && log.totalSets == 3)
  check("One exercise done is not a workout done", !log.isComplete(routine))
  for _ in 0..<3 { log.add(fly); log.add(dips) }
  check("Workout done", log.isComplete(routine))
  _ = log.undoLast()
  check("Undo reopens the workout", !log.isComplete(routine))
  check("A routine with no exercises is never done", !WatchWorkoutLog().isComplete(WorkoutRoutine(name: "Empty", exercises: [])))
}

do {
  var log = WatchWorkoutLog()
  log.changeWeight(of: bench, by: 1)
  check("Crown moves the weight 2.5 kg", log.nextTarget(bench).weightKg == 47.5)
  log.add(bench)
  check("The new weight carries to the next set", log.nextTarget(bench).weightKg == 47.5)
  log.changeReps(of: bench, by: -2)
  log.add(bench)
  let sets = log.loggedSets(in: routine)[bench.id] ?? []
  check("Each set keeps its own numbers", sets.map(\.reps) == [10, 8] && sets.map(\.weightKg) == [47.5, 47.5])
  _ = log.undoLast()
  check("Undo keeps the numbers for the redo", log.nextTarget(bench).reps == 8)
  check("Other exercises stay as planned", log.nextTarget(fly).weightKg == 14)
}

do {
  var pyramid = bench
  pyramid.plannedSets = [
    SetTarget(reps: 12, weightKg: 45, restSeconds: 60),
    SetTarget(reps: 10, weightKg: 47.5, restSeconds: 60),
    SetTarget(reps: 8, weightKg: 47.5, restSeconds: 60),
  ]
  var log = WatchWorkoutLog()
  log.changeWeight(of: pyramid, by: 1)
  log.changeWeight(of: pyramid, by: 1)
  log.add(pyramid)
  check("Turning past the next set's weight does not drag it along", log.nextTarget(pyramid).weightKg == 47.5)
}

do {
  var log = WatchWorkoutLog()
  log.changeWeight(of: dips, by: -9)
  log.changeReps(of: dips, by: -50)
  check("Never below 0 kg or 1 rep", log.nextTarget(dips).weightKg == 0 && log.nextTarget(dips).reps == 1)
}

do {
  var log = WatchWorkoutLog()
  log.add(fly); log.add(fly); log.add(fly)
  check("Next is the exercise after this one", log.next(after: fly, in: routine)?.id == dips.id)
  log.add(dips); log.add(dips); log.add(dips)
  check("Goes around to one left behind", log.next(after: dips, in: routine)?.id == bench.id)
  check("Stays while there are sets left", log.next(after: bench, in: routine)?.id == bench.id)
  log.add(bench); log.add(bench); log.add(bench)
  check("Nothing left", log.next(after: bench, in: routine) == nil)
}

do {
  let group = UUID()
  let a = exercise("A", group: group), b = exercise("B", group: group)
  let pair = WorkoutRoutine(name: "Pair", exercises: [a, b])
  var log = WatchWorkoutLog()
  log.add(a); log.add(b)
  check("A superset rests into its partner", log.next(after: b, in: pair)?.id == a.id)
}

do {
  var log = WatchWorkoutLog()
  log.add(bench)
  let typed = [bench.id: [SetTarget(reps: 10, weightKg: 45, restSeconds: 0), SetTarget(reps: 6, weightKg: 60, restSeconds: 0)]]
  log.merge(counts: [bench.id: 2], numbers: typed, isFresh: true, in: routine)
  check("A set from the iPhone brings its numbers", log.nextTarget(bench).weightKg == 60 && log.nextTarget(bench).reps == 6)
  check("And can be undone here", log.undoLast() == bench.id && log.completed(bench) == 1)
  log.merge(counts: [bench.id: 0], numbers: nil, isFresh: false, in: routine)
  check("A late message takes no set away", log.completed(bench) == 1)
  log.merge(counts: [bench.id: 0], numbers: nil, isFresh: true, in: routine)
  check("A set undone on the iPhone goes away here", log.isEmpty)
}

do {
  // Changed on the Watch, not logged: the iPhone has to hear about it.
  var log = WatchWorkoutLog()
  check("Nothing to send before a change", log.setNumbers(in: routine).isEmpty)
  log.changeWeight(of: bench, by: 2)
  let sent = log.setNumbers(in: routine)[bench.id]
  check("A weight changed and not logged is sent", sent?.sets.map(\.weightKg) == [50, 50, 50])
  check("Only the exercise that changed is sent", log.setNumbers(in: routine).count == 1)

  // Changed on the iPhone.
  let kg60 = Array(repeating: SetTarget(reps: 8, weightKg: 60, restSeconds: 90), count: 4)
  log.take([bench.id: SetNumbers(sets: kg60, changedAt: Date(timeIntervalSinceNow: -60))], in: log.updated(routine))
  check("An older change from the iPhone is ignored", log.nextTarget(log.updated(routine).exercises[0]).weightKg == 50)
  log.add(bench)
  log.take([bench.id: SetNumbers(sets: kg60, changedAt: Date(timeIntervalSinceNow: 1))], in: log.updated(routine))
  let after = log.updated(routine).exercises[0]
  check("A newer one takes over the next set", log.nextTarget(after).weightKg == 60 && log.nextTarget(after).reps == 8)
  check("With its rest and number of sets", after.targetSets == 4 && after.plannedSet(1).restSeconds == 90)
  check("The set already lifted keeps its weight", log.loggedSets(in: log.updated(routine))[bench.id]?.first?.weightKg == 50)
  check("Counts exercises, not sets", log.completedExercises(in: log.updated(routine)) == 0)
  for _ in 0..<3 { log.add(after) }
  check("One exercise done", log.completedExercises(in: log.updated(routine)) == 1)
  let copy = try JSONDecoder().decode(WatchWorkoutLog.self, from: JSONEncoder().encode(log))
  check("Changes from the iPhone survive being saved", copy == log)
}

do {
  var log = WatchWorkoutLog()
  log.changeWeight(of: bench, by: 6)
  let lifted = [bench.id: [SetTarget(reps: 10, weightKg: 45, restSeconds: 0)]]
  let changes = log.setNumbers(in: routine)
  var heard = log
  log.merge(counts: [bench.id: 1], numbers: lifted, isFresh: true, in: routine)
  check("Logged there before hearing of a change here: the change goes to the next set", log.nextTarget(bench).weightKg == 60)
  check("And the set keeps what was logged", log.loggedSets(in: routine)[bench.id]?.first?.weightKg == 45)
  heard.merge(counts: [bench.id: 1], numbers: lifted, known: changes, isFresh: true, in: routine)
  check("Had it heard, what was lifted carries on", heard.nextTarget(bench).weightKg == 45)
}

do {
  var log = WatchWorkoutLog()
  let warmup = WarmupSet(id: UUID(), reps: 12, weightKg: 20, isDone: false)
  let sent = [bench.id: WarmupList(sets: [warmup], changedAt: Date(timeIntervalSinceNow: -5))]
  check("A warmup added on the iPhone is next here", !log.take(warmups: sent) && log.nextTarget(bench).weightKg == 20)
  log.changeWeight(of: bench, by: 1)
  check("The crown changes the warmup, not the set", log.nextTarget(bench).weightKg == 22.5 && log.target(bench, set: 0).weightKg == 45)
  check("The iPhone is told", log.isAhead(of: [:], warmups: sent))
  log.logWarmup(log.nextWarmup(bench)!, of: bench)
  check("A warmup is not one of the sets", log.completed(bench) == 0 && log.totalSets == 0 && !log.isEmpty)
  check("The first set comes after it", log.nextWarmup(bench) == nil && log.nextTarget(bench).weightKg == 45)
  check("It knows whose warmup it was", log.lastExercise == bench.id)
  check("An older list is ignored", !log.take(warmups: sent) && log.nextWarmup(bench) == nil)
  check("Undo takes back a warmup", log.undoLast() == bench.id && log.nextWarmup(bench) != nil && log.isEmpty)
  var done = warmup
  done.isDone = true
  check("Logged on the iPhone", log.take(warmups: [bench.id: WarmupList(sets: [done], changedAt: Date(timeIntervalSinceNow: 1))]) && !log.isEmpty)
  _ = log.take(warmups: [bench.id: WarmupList(sets: [], changedAt: Date(timeIntervalSinceNow: 2))])
  check("Removed on the iPhone", log.isEmpty && log.warmupSets(bench).isEmpty)
}

do {
  var squat = exercise("Squat", kg: 60)
  squat.warmups = [WarmupPlan(reps: 8, percent: 60), WarmupPlan(reps: 5, percent: 80, restSeconds: 45)]
  var log = WatchWorkoutLog()
  check("The warmups of the routine are there from the start", log.warmupSets(squat).map(\.weightKg) == [35, 47.5])
  check("Same warmups, same ids on both devices", squat.plannedWarmups().map(\.id) == squat.plannedWarmups(step: 2.268).map(\.id))
  check("Each with an id of its own", Set(squat.plannedWarmups().map(\.id) + [squat.id]).count == 3)
  check("Untouched, there is nothing to tell the iPhone", !log.isAhead(of: [:], warmups: [:]))
  log.changeWeight(of: squat, by: 1)
  check("The crown changes the first one only", log.warmupSets(squat).map(\.weightKg) == [37.5, 47.5])
  log.logWarmup(log.nextWarmup(squat)!, of: squat)
  check("The second comes next, with its own rest", log.nextTarget(squat) == SetTarget(reps: 5, weightKg: 47.5, restSeconds: 45))
  check("Undo brings the first back", log.undoLast() == squat.id && log.nextTarget(squat).weightKg == 37.5)

  let ids = squat.plannedWarmups().map(\.id)
  func entry(_ id: UUID, _ kg: Double, own: Bool? = nil) -> SetEntry {
    SetEntry(id: id, exerciseId: squat.id, exerciseName: "Squat", setNumber: 1, reps: 6, weightKg: kg, kind: .warmup, hasOwnWeight: own)
  }
  check("The iPhone hears it was by hand", log.warmupSets(squat).map(\.hasOwnWeight) == [true, nil])
  var next = squat
  next.targetWeightKg = 65
  next.keepWarmups(of: [entry(ids[0], 35), entry(ids[1], 50, own: true)])
  check("Done as planned, then the weight went up: it still follows", next.warmups?[0].percent == 60 && next.warmups?[0].reps == 6)
  check("Done with another weight, it keeps that weight", next.warmups?[1].percent == nil && next.warmups?[1].weightKg == 50)
  next.targetWeightKg = 80
  check("The weight goes up and only the first follows", next.plannedWarmups().map(\.weightKg) == [47.5, 50])
  let old = try JSONDecoder().decode(ExerciseTemplate.self, from: JSONEncoder().encode(bench))
  check("A routine without warmups still opens", old == bench && old.plannedWarmups().isEmpty)
}

do {
  let now = Date()
  func rest(_ left: TimeInterval?, sent ago: TimeInterval?) -> TimeInterval? {
    SessionSyncPayload(routineId: routine.id, completedByExercise: [:], restRemaining: left, sentAt: ago.map { now - $0 })
      .restLeft(at: now).map { $0.rounded() }
  }
  check("A rest that took 4 s to arrive has 4 s less", rest(90, sent: 4) == 86)
  check("One that ended on the way is over", rest(90, sent: 300) == nil)
  check("A clock running ahead adds nothing", rest(90, sent: -5) == 90)
  check("No rest, or no date", rest(nil, sent: 1) == nil && rest(90, sent: nil) == 90)
}

do {
  var workout = WatchWorkout(routine: routine)
  workout.log.changeWeight(of: bench, by: 2)
  workout.log.add(bench)
  let copy = try JSONDecoder().decode(WatchWorkout.self, from: JSONEncoder().encode(workout))
  check("Survives being saved", copy.log == workout.log && copy.id == workout.id)
  check("A set logged is not a mistake", !workout.isMistake(workout.log))
  check("Nothing logged in a minute is", workout.isMistake(WatchWorkoutLog(), at: workout.startedAt + 60))
  check("Nothing logged in half an hour is a workout", !workout.isMistake(WatchWorkoutLog(), at: workout.startedAt + 1800))
}

print(failed == 0 ? "\nAll pass." : "\n\(failed) failing.")
exit(failed == 0 ? 0 : 1)
