import Foundation

// Shared between the iPhone (App) and Watch targets — this file is a single physical
// source included in both target memberships (see Color+Brand.swift for the same pattern).
// Keep it that way: any field added here is automatically available on both ends of the
// WatchConnectivity sync, avoiding silent Codable decode failures from drifted structs.

struct WorkoutRoutine: Codable, Identifiable, Hashable {
  var id: UUID = UUID()
  var name: String
  var exercises: [ExerciseTemplate]
  var lastSessionDate: Date?
  /// Used to merge iCloud copies of the same routine.
  var updatedAt: Date? = nil
}

struct ExerciseTemplate: Codable, Identifiable, Hashable {
  var id: UUID = UUID()
  var name: String
  var targetSets: Int = 3
  var targetReps: Int = 12
  var targetWeightKg: Double = 16
  var restSeconds: Int = 60
}

extension WorkoutRoutine {
  var targetSetsPerSession: Int {
    exercises.reduce(0) { $0 + max(0, $1.targetSets) }
  }
}

struct WorkoutSession: Codable, Identifiable, Equatable {
  var id: UUID = UUID()
  var routineId: UUID
  var routineName: String
  var startDate: Date = Date()
  var endDate: Date?
  var entries: [SetEntry] = []
  /// Active energy burned during the session (from HealthKit), if available.
  var activeCalories: Double? = nil
  /// Apple Health workout UUID — used to dedupe imports.
  var healthKitUUID: UUID? = nil

  /// Wall-clock length. Unfinished sessions count up to now.
  var duration: TimeInterval {
    (endDate ?? Date()).timeIntervalSince(startDate)
  }

  /// Short enough to treat as a QA/test run, not a real workout.
  var isTestSession: Bool { duration < 15 * 60 }
}

struct SetEntry: Codable, Identifiable, Equatable {
  var id: UUID = UUID()
  var exerciseId: UUID
  var exerciseName: String
  var setNumber: Int
  var reps: Int
  var weightKg: Double
  var timestamp: Date = Date()
}

// MARK: - WatchConnectivity wire payloads (shared by PhoneSyncService and WatchSyncService)

struct SessionSyncPayload: Codable, Equatable {
  var routineId: UUID
  var completedByExercise: [UUID: Int]
  /// Remaining rest seconds. Nil when no rest is running.
  var restRemaining: TimeInterval?
  /// Exercise that owns the rest, or `nil` for a free timer (home REST tile).
  var restExerciseId: UUID?
  /// When this payload was sent (drops stale WatchConnectivity messages).
  var sentAt: Date?
  /// Increments each time a device starts a new rest period.
  var restGeneration: UInt64?
  /// Live BPM from the device that owns HealthKit (usually Watch).
  var heartRate: Double?
}

/// End-of-workout handoff so the phone History can store Watch-collected calories.
struct SessionEndPayload: Codable, Equatable {
  var routineId: UUID
  var activeCalories: Double?
}

struct RoutinesWirePayload: Codable {
  var routines: [WorkoutRoutine]
}

extension Notification.Name {
  static let quickSetInboundSession = Notification.Name("quickSet.inbound.session")
  static let quickSetRemoteSessionStart = Notification.Name("quickSet.remote.sessionStart")
  static let quickSetRemoteSessionEnd = Notification.Name("quickSet.remote.sessionEnd")
  /// Watch: iPhone called `startWatchApp(toHandle:)` — system brings Watch app frontmost.
  static let quickSetHandleWorkoutConfiguration = Notification.Name("quickSet.handle.workoutConfiguration")
  /// Watch: app relaunched after crash during an active HK workout.
  static let quickSetRecoverActiveWorkout = Notification.Name("quickSet.recover.activeWorkout")
  /// iPhone: Live Activity "Start Rest" was tapped.
  static let quickSetLiveStartRest = Notification.Name("quickSet.live.startRest")
  /// iPhone: Live Activity "Skip Rest" was tapped.
  static let quickSetLiveSkipRest = Notification.Name("quickSet.live.skipRest")
  static let quickSetWatchAvailability = Notification.Name("quickSet.watch.availability")
}

// #region agent log
enum QSAgentDebug {
  static func log(
    location: String,
    message: String,
    data: [String: Any] = [:],
    hypothesisId: String
  ) {
    let payload: [String: Any] = [
      "sessionId": "07c303",
      "location": location,
      "message": message,
      "data": data,
      "timestamp": Date().timeIntervalSince1970 * 1000,
      "hypothesisId": hypothesisId,
      "runId": "pre-fix"
    ]
    guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
    if let url = URL(string: "http://127.0.0.1:7312/ingest/f1b6e856-c71d-486d-acf9-71412521d8a6") {
      var req = URLRequest(url: url)
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue("07c303", forHTTPHeaderField: "X-Debug-Session-Id")
      req.httpBody = body
      URLSession.shared.dataTask(with: req).resume()
    }
    let path = "/Users/thiagoams/Documents/SwfitUit-projects/QuickSet/.cursor/debug-07c303.log"
    var line = body
    line.append(contentsOf: Data("\n".utf8))
    if FileManager.default.fileExists(atPath: path), let handle = FileHandle(forWritingAtPath: path) {
      handle.seekToEndOfFile()
      handle.write(line)
      try? handle.close()
    } else {
      try? line.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
  }
}
// #endregion
