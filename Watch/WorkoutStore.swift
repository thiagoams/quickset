import Foundation

@MainActor
@Observable
class WatchStore {
  var routines: [WorkoutRoutine] = []
  /// The workout in progress. On disk from start to end, so a crash or a dead battery
  /// comes back to the same set.
  private(set) var workout: WatchWorkout?

  @ObservationIgnored private let storeURL: URL
  @ObservationIgnored private let workoutURL: URL

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch.json")
    workoutURL = docs.appendingPathComponent("quickset_watch_workout.json")
    load()
    loadWorkout()
  }

#if DEBUG
  /// Canvas-only store — does not touch the on-device routine cache.
  init(previewRoutines: [WorkoutRoutine]) {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch_preview.json")
    workoutURL = docs.appendingPathComponent("quickset_watch_workout_preview.json")
    routines = previewRoutines
  }
#endif

  func startWorkout(_ routine: WorkoutRoutine, at date: Date = Date()) {
    workout = WatchWorkout(routine: routine, startedAt: date)
    saveWorkout()
  }

  func saveProgress(_ log: WatchWorkoutLog) {
    guard workout != nil, workout?.log != log else { return }
    workout?.log = log
    saveWorkout()
  }

  /// `counts` is false for a start by mistake: the routine is still the next one.
  func endWorkout(counts: Bool) {
    guard let routine = workout?.routine else { return }
    workout = nil
    saveWorkout()
    guard counts, let idx = routines.firstIndex(where: { $0.id == routine.id }) else { return }
    routines[idx].lastSessionDate = Date()
    save()
  }

  func replaceRoutinesFromPhone(_ new: [WorkoutRoutine]) {
    routines = new
    save()
  }

  func ensureRoutineFromRemote(_ r: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == r.id }) {
      routines[idx] = r
    } else {
      routines.append(r)
    }
    save()
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode([WorkoutRoutine].self, from: data)
    else { return }
    routines = stored
  }

  private func loadWorkout() {
    guard let data = try? Data(contentsOf: workoutURL),
          let stored = try? JSONDecoder().decode(WatchWorkout.self, from: data),
          Date().timeIntervalSince(stored.startedAt) < WatchWorkout.lifetime
    else { return }
    workout = stored
  }

  private func saveWorkout() {
    guard let workout else {
      try? FileManager.default.removeItem(at: workoutURL)
      return
    }
    try? JSONEncoder().encode(workout).write(to: workoutURL, options: .atomic)
  }

  func save() {
    try? JSONEncoder().encode(routines).write(to: storeURL)
  }
}
