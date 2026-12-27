import Foundation

/// App Clip stub — no ActivityKit / App Groups Live Activity.
@MainActor
final class WorkoutLiveActivityController {
  static let shared = WorkoutLiveActivityController()

  func ensureActivity(routine: WorkoutRoutine, completed: [UUID: Int]) {
    _ = routine
    _ = completed
  }

  func start(routine: WorkoutRoutine, completed: [UUID: Int]) {
    _ = routine
    _ = completed
  }

  func publish(
    routine: WorkoutRoutine,
    completed: [UUID: Int],
    restExerciseId: UUID?,
    restEndDate: Date?,
    restDuration: TimeInterval,
    isResting: Bool,
    isRestFinished: Bool,
    restCaption: String? = nil,
    heartRateZone: HeartRateZone? = nil,
    round: IntelligentRestRound? = nil,
    followsHeart: Bool = false
  ) {
    _ = routine
    _ = completed
    _ = restExerciseId
    _ = restEndDate
    _ = restDuration
    _ = isResting
    _ = isRestFinished
    _ = restCaption
    _ = heartRateZone
    _ = round
    _ = followsHeart
  }

  func end(routineId: UUID) {
    _ = routineId
  }
}

enum WorkoutLiveSnapshot {
  struct Payload: Codable, Hashable {
    var routineId: UUID
    var routineName: String
    var exercises: [Exercise]
    var currentExerciseId: UUID
    var restStartDate: Date?
    var restEndDate: Date?
    var isResting: Bool
    var isRestFinished: Bool
    var followsHeart: Bool? = nil

    struct Exercise: Codable, Hashable, Identifiable {
      var id: UUID
      var name: String
      var targetSets: Int
      var restSeconds: Int
      var completedSets: Int
    }

    var current: Exercise? {
      exercises.first(where: { $0.id == currentExerciseId }) ?? exercises.first
    }
  }

  static func save(_ payload: Payload) { _ = payload }
  static func load() -> Payload? { nil }
  static func clear() {}
}
