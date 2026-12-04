import Foundation

extension Double {
  /// Converts to `Int` for UI without trapping on non-finite or oversized values.
  func safeDisplayInt(cap: Int = 999_999) -> Int? {
    guard isFinite, self >= 0 else { return nil }
    let clamped = min(self, Double(cap))
    guard clamped <= Double(Int.max) else { return cap }
    return Int(clamped.rounded(.towardZero))
  }
}

extension TimeInterval {
  var safeElapsedComponents: (minutes: Int, seconds: Int) {
    guard isFinite, self >= 0 else { return (0, 0) }
    let total = min(Int(self.rounded(.towardZero)), 24 * 3600)
    return (total / 60, total % 60)
  }
}

#if DEBUG
enum WatchPreviewData {
  static let deadlift = ExerciseTemplate(
    name: "Deadlift muito loko",
    targetSets: 3,
    targetReps: 10,
    targetWeightKg: 45,
    restSeconds: 120
  )

  static let chest = WorkoutRoutine(
    name: "Chest & Triceps",
    exercises: [
      deadlift,
      ExerciseTemplate(name: "Supino Reto inclinado", targetSets: 3, targetReps: 10, targetWeightKg: 40, restSeconds: 90),
      ExerciseTemplate(name: "Triceps corda", targetSets: 3, targetReps: 12, targetWeightKg: 16, restSeconds: 60),
    ],
    lastSessionDate: Calendar.current.date(byAdding: .day, value: -2, to: Date())
  )

  static let legs = WorkoutRoutine(
    name: "Leg Day",
    exercises: [
      ExerciseTemplate(name: "Squat", targetSets: 4, targetReps: 8, targetWeightKg: 80, restSeconds: 120),
    ],
    lastSessionDate: Calendar.current.date(byAdding: .day, value: -3, to: Date())
  )

  static let back = WorkoutRoutine(
    name: "Back & Biceps",
    exercises: [
      ExerciseTemplate(name: "Barbell row", targetSets: 3, targetReps: 10, targetWeightKg: 50, restSeconds: 90),
    ],
    lastSessionDate: Calendar.current.date(byAdding: .day, value: -1, to: Date())
  )

  static var routines: [WorkoutRoutine] { [chest, legs, back] }

  @MainActor
  static var store: WatchStore {
    WatchStore(previewRoutines: routines)
  }
}
#endif
