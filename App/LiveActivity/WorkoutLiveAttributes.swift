import Foundation
import ActivityKit

struct WorkoutLiveAttributes: ActivityAttributes {
  var routineId: UUID
  var routineName: String

  struct ContentState: Codable, Hashable {
    var exerciseName: String
    var exerciseId: UUID
    var exerciseIndex: Int
    var exerciseCount: Int
    var completedSets: Int
    var targetSets: Int
    var restSeconds: Int
    var restStartDate: Date?
    var restEndDate: Date?
    var isResting: Bool
    var isRestFinished: Bool
    var allExercisesDone: Bool

    var restRange: ClosedRange<Date>? {
      guard isResting, let start = restStartDate, let end = restEndDate, start < end else { return nil }
      return start...end
    }
  }
}

enum WorkoutLiveSnapshot {
  static let appGroupID = "group.app.quickset.shared"
  static let darwinName = "app.quickset.live.startRest" as CFString
  static let skipDarwinName = "app.quickset.live.skipRest" as CFString

  private enum Key {
    static let snapshot = "qs.live.snapshot"
  }

  struct Payload: Codable, Hashable {
    var routineId: UUID
    var routineName: String
    var exercises: [Exercise]
    var currentExerciseId: UUID
    var restStartDate: Date?
    var restEndDate: Date?
    var isResting: Bool
    var isRestFinished: Bool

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

    var currentIndex: Int {
      exercises.firstIndex(where: { $0.id == currentExerciseId }) ?? 0
    }

    var allExercisesDone: Bool {
      exercises.allSatisfy { $0.completedSets >= $0.targetSets }
    }

    func contentState() -> WorkoutLiveAttributes.ContentState {
      let ex = current
      return .init(
        exerciseName: ex?.name ?? routineName,
        exerciseId: ex?.id ?? currentExerciseId,
        exerciseIndex: currentIndex,
        exerciseCount: exercises.count,
        completedSets: ex?.completedSets ?? 0,
        targetSets: max(ex?.targetSets ?? 1, 1),
        restSeconds: max(ex?.restSeconds ?? 60, 1),
        restStartDate: restStartDate,
        restEndDate: restEndDate,
        isResting: isResting,
        isRestFinished: isRestFinished,
        allExercisesDone: allExercisesDone
      )
    }
  }

  private static var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroupID)
  }

  static func save(_ payload: Payload) {
    guard let data = try? JSONEncoder().encode(payload) else { return }
    defaults?.set(data, forKey: Key.snapshot)
  }

  static func load() -> Payload? {
    guard let data = defaults?.data(forKey: Key.snapshot) else { return nil }
    return try? JSONDecoder().decode(Payload.self, from: data)
  }

  static func clear() {
    defaults?.removeObject(forKey: Key.snapshot)
  }

  static func pingApp() {
    ping(darwinName)
  }

  static func pingAppSkip() {
    ping(skipDarwinName)
  }

  private static func ping(_ name: CFString) {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(name),
      nil,
      nil,
      true
    )
  }
}
