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
