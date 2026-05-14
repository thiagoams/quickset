import Foundation

@Observable
class WatchStore {
  var routines: [WorkoutRoutine] = []

  @ObservationIgnored private let storeURL: URL

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch.json")
    load()
    if routines.isEmpty { seedDefaults() }
  }

  private func seedDefaults() {
    routines = [
      WorkoutRoutine(name: "Chest", exercises: [
        ExerciseTemplate(name: "Bench Press", targetSets: 3, targetReps: 12, targetWeightKg: 16),
        ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 12, targetWeightKg: 16),
      ]),
      WorkoutRoutine(name: "Back day", exercises: [
        ExerciseTemplate(name: "Pull-ups", targetSets: 3, targetReps: 10, targetWeightKg: 0),
        ExerciseTemplate(name: "Barbell Row", targetSets: 3, targetReps: 12, targetWeightKg: 40),
      ]),
      WorkoutRoutine(name: "Upper body", exercises: [
        ExerciseTemplate(name: "Overhead Press", targetSets: 3, targetReps: 10, targetWeightKg: 30),
        ExerciseTemplate(name: "Lateral Raises", targetSets: 3, targetReps: 15, targetWeightKg: 8),
      ]),
    ]
    save()
  }

  func markSessionStarted(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
      save()
    }
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode([WorkoutRoutine].self, from: data)
    else { return }
    routines = stored
  }

  func save() {
    try? JSONEncoder().encode(routines).write(to: storeURL)
  }
}
