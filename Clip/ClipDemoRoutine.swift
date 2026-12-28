import Foundation

/// Fixed demo routine: 3 exercises × 3 sets, short rests.
/// Stable UUIDs so persisted Clip state and the live session always match.
enum ClipDemoRoutine {
  static let routineID = UUID(uuidString: "C1A00000-0000-4000-8000-000000000001")!
  static let benchID = UUID(uuidString: "C1A00000-0000-4000-8000-000000000011")!
  static let ohpID = UUID(uuidString: "C1A00000-0000-4000-8000-000000000012")!
  static let raiseID = UUID(uuidString: "C1A00000-0000-4000-8000-000000000013")!

  static let routine = WorkoutRoutine(
    id: routineID,
    name: "Push Demo",
    exercises: [
      ExerciseTemplate(
        id: benchID,
        name: "Bench Press",
        targetSets: 3,
        targetReps: 8,
        targetWeightKg: 40,
        restSeconds: 30
      ),
      ExerciseTemplate(
        id: ohpID,
        name: "Overhead Press",
        targetSets: 3,
        targetReps: 8,
        targetWeightKg: 25,
        restSeconds: 30
      ),
      ExerciseTemplate(
        id: raiseID,
        name: "Lateral Raise",
        targetSets: 3,
        targetReps: 12,
        targetWeightKg: 8,
        restSeconds: 20
      ),
    ]
  )
}
