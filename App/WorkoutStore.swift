import Foundation

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?

  @ObservationIgnored private let storeURL: URL

  private struct StoreData: Codable {
    var routines: [WorkoutRoutine]
    var sessions: [WorkoutSession]
  }

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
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

  func startSession(routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
    }
    activeSession = WorkoutSession(routineId: routine.id, routineName: routine.name)
  }

  func finishSession() {
    guard var session = activeSession else { return }
    session.endDate = Date()
    sessions.append(session)
    activeSession = nil
    save()
  }

  func logSet(exercise: ExerciseTemplate, setNumber: Int, reps: Int, weightKg: Double) {
    let entry = SetEntry(
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      setNumber: setNumber,
      reps: reps,
      weightKg: weightKg
    )
    activeSession?.entries.append(entry)
  }

  func completedSets(for exercise: ExerciseTemplate) -> Int {
    activeSession?.entries.filter { $0.exerciseId == exercise.id }.count ?? 0
  }

  func addRoutine(_ routine: WorkoutRoutine) {
    routines.append(routine)
    save()
  }

  func updateRoutine(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx] = routine
      save()
    }
  }

  func deleteRoutine(at offsets: IndexSet) {
    routines.remove(atOffsets: offsets)
    save()
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode(StoreData.self, from: data)
    else { return }
    routines = stored.routines
    sessions = stored.sessions
  }

  func save() {
    let data = StoreData(routines: routines, sessions: sessions)
    try? JSONEncoder().encode(data).write(to: storeURL)
  }
}
