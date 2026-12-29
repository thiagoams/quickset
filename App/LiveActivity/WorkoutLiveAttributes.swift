import Foundation
import ActivityKit

enum WorkoutLiveDeepLink {
  static let scheme = "quickset"
  static let host = "session"

  static func url(routineId: UUID) -> URL {
    URL(string: "\(scheme)://\(host)/\(routineId.uuidString)")!
  }

  static func matches(_ url: URL) -> Bool {
    url.scheme?.lowercased() == scheme && url.host?.lowercased() == host
  }
}

/// Intelligent Rest on the Lock Screen. There is no BPM here on purpose: the system
/// limits how often an activity updates, and a zone stays right for longer.
struct WorkoutLiveRecovery: Codable, Hashable {
  enum Stage: String, Codable, Hashable {
    case started
    case recovering
    case done
  }

  var stage: Stage
  /// Log Set, for the time since. Optional so an activity started by an older build still decodes.
  var startedAt: Date? = nil
}

struct WorkoutLiveAttributes: ActivityAttributes {
  var routineId: UUID
  var routineName: String

  struct ContentState: Codable, Hashable {
    var exerciseName: String
    var exerciseId: UUID
    var exerciseIndex: Int
    var exerciseCount: Int
    var nextExerciseName: String
    var completedSets: Int
    var targetSets: Int
    var sessionCompletedSets: Int
    var sessionTargetSets: Int
    var restSeconds: Int
    var restStartDate: Date?
    var restEndDate: Date?
    var isResting: Bool
    var isRestFinished: Bool
    var allExercisesDone: Bool
    /// Rest kicker from `RestTimerCopy` (plain / easter egg).
    var restCaption: String
    /// `HeartRateZone.rawValue` when known — drives Lock Screen tint.
    var heartRateZoneRaw: Int?
    /// Optional so an activity started by an older build still decodes.
    var recovery: WorkoutLiveRecovery?

    /// The rest is not over yet: the button is Go now.
    var isRecovering: Bool {
      recovery.map { $0.stage != .done } ?? false
    }

    var restRange: ClosedRange<Date>? {
      guard isResting, let start = restStartDate, let end = restEndDate, start < end else { return nil }
      return start...end
    }

    var heartRateZone: HeartRateZone? {
      guard let heartRateZoneRaw else { return nil }
      return HeartRateZone(rawValue: heartRateZoneRaw)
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
    var restCaption: String = RestTimerCopy.plain
    var heartRateZoneRaw: Int? = nil
    var recovery: WorkoutLiveRecovery? = nil
    /// Log Set starts a rest that follows the heart, not a countdown.
    var followsHeart: Bool? = nil
    var lastRestEgg: String? = nil
    var restCopyCount: Int = 0
    var nextRestEggAt: Int = 2

    struct Exercise: Codable, Hashable, Identifiable {
      var id: UUID
      var name: String
      var targetSets: Int
      var restSeconds: Int
      var completedSets: Int
      /// Rest after each set, when they differ. Zero is a drop set: no rest.
      var setRests: [Int]? = nil

      /// Rest after the next set to log.
      var nextRestSeconds: Int {
        guard let setRests, let last = setRests.last else { return restSeconds }
        return setRests.indices.contains(completedSets) ? setRests[completedSets] : last
      }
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

    var sessionCompletedSets: Int {
      exercises.reduce(0) { $0 + min($1.completedSets, $1.targetSets) }
    }

    var sessionTargetSets: Int {
      exercises.reduce(0) { $0 + max(0, $1.targetSets) }
    }

    var nextExerciseName: String {
      guard !exercises.isEmpty else { return "" }
      let start = min(currentIndex + 1, exercises.count)
      if let nextOpen = exercises[start...].first(where: { $0.completedSets < $0.targetSets }) {
        return nextOpen.name
      }
      if let next = exercises[start...].first {
        return next.name
      }
      return ""
    }

    mutating func rollRestCaption() {
      restCopyCount += 1
      if restCopyCount < nextRestEggAt {
        restCaption = RestTimerCopy.plain
        return
      }
      restCaption = RestTimerCopy.egg(avoiding: lastRestEgg)
      lastRestEgg = restCaption
      nextRestEggAt = restCopyCount + Int.random(in: 2...3)
    }

    func contentState() -> WorkoutLiveAttributes.ContentState {
      let ex = current
      return .init(
        exerciseName: ex?.name ?? routineName,
        exerciseId: ex?.id ?? currentExerciseId,
        exerciseIndex: currentIndex,
        exerciseCount: exercises.count,
        nextExerciseName: nextExerciseName,
        completedSets: ex?.completedSets ?? 0,
        targetSets: max(ex?.targetSets ?? 1, 1),
        sessionCompletedSets: sessionCompletedSets,
        sessionTargetSets: max(sessionTargetSets, 1),
        restSeconds: max(ex?.nextRestSeconds ?? 60, 0),
        restStartDate: restStartDate,
        restEndDate: restEndDate,
        isResting: isResting,
        isRestFinished: isRestFinished,
        allExercisesDone: allExercisesDone,
        restCaption: restCaption,
        heartRateZoneRaw: heartRateZoneRaw,
        recovery: recovery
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
