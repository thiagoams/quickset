import Foundation

@Observable
class WorkoutStore {
  var exercises: [Exercise]
  var session: WorkoutSession
  var restDuration: TimeInterval = 90

  @ObservationIgnored private let storeURL: URL

  private struct StoreData: Codable {
    var exercises: [Exercise]
    var session: WorkoutSession
    var restDuration: TimeInterval
  }

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset.json")

    if let data = try? Data(contentsOf: storeURL),
       let stored = try? JSONDecoder().decode(StoreData.self, from: data) {
      exercises = stored.exercises
      session = stored.session
      restDuration = stored.restDuration
    } else {
      exercises = [Exercise(name: "Bench Press")]
      session = WorkoutSession()
    }
  }

  var currentExercise: Exercise {
    exercises.first ?? Exercise(name: "Bench Press")
  }

  var setsForCurrentExercise: [SetEntry] {
    session.sets.filter { $0.exerciseId == currentExercise.id }
  }

  var lastSet: SetEntry? {
    setsForCurrentExercise.last
  }

  func logSet(reps: Int, weightKg: Double) {
    let number = setsForCurrentExercise.count + 1
    let entry = SetEntry(
      exerciseId: currentExercise.id,
      setNumber: number,
      reps: reps,
      weightKg: weightKg
    )
    session.sets.append(entry)
    save()
  }

  func startNewSession() {
    session = WorkoutSession()
    save()
  }

  private func save() {
    let data = StoreData(exercises: exercises, session: session, restDuration: restDuration)
    try? JSONEncoder().encode(data).write(to: storeURL)
  }
}
