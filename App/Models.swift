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
  /// Two exercises sharing the same id form a superset pair (always exactly 2).
  /// Optional so old persisted/synced JSON keeps decoding.
  var supersetGroupId: UUID? = nil
}

extension WorkoutRoutine {
  var targetSetsPerSession: Int {
    exercises.reduce(0) { $0 + max(0, $1.targetSets) }
  }
}

// MARK: - Superset helpers (pairs of exercises trained back-to-back)

extension WorkoutRoutine {
  /// The other member of `exercise`'s superset pair, if any.
  func supersetPartner(of exercise: ExerciseTemplate) -> ExerciseTemplate? {
    guard let group = exercise.supersetGroupId else { return nil }
    return exercises.first { $0.id != exercise.id && $0.supersetGroupId == group }
  }

  /// True when `exercise` comes before its partner in routine order.
  func isFirstOfPair(_ exercise: ExerciseTemplate) -> Bool {
    guard let partner = supersetPartner(of: exercise),
      let myIndex = exercises.firstIndex(where: { $0.id == exercise.id }),
      let partnerIndex = exercises.firstIndex(where: { $0.id == partner.id })
    else { return false }
    return myIndex < partnerIndex
  }

  /// Cleans up superset state so invariants hold. See `Array.normalizeSupersets`.
  mutating func normalizeSupersets() {
    exercises.normalizeSupersets()
  }
}

extension Array where Element == ExerciseTemplate {
  /// Display rows preserving order: singles as `[exercise]`, superset pairs as `[first, second]`.
  /// Assumes pairs are adjacent (see `normalizeSupersets`).
  var supersetRows: [[ExerciseTemplate]] {
    var rows: [[ExerciseTemplate]] = []
    var index = 0
    while index < count {
      let exercise = self[index]
      if let group = exercise.supersetGroupId,
        index + 1 < count,
        self[index + 1].supersetGroupId == group
      {
        rows.append([exercise, self[index + 1]])
        index += 2
      } else {
        rows.append([exercise])
        index += 1
      }
    }
    return rows
  }

  /// Cleans up superset state so invariants hold:
  /// - groups always have exactly 2 members (orphans are unlinked)
  /// - pair members sit adjacent in the list (partner is pulled up next to the first member)
  mutating func normalizeSupersets() {
    var counts: [UUID: Int] = [:]
    for exercise in self {
      if let group = exercise.supersetGroupId {
        counts[group, default: 0] += 1
      }
    }
    // Unlink orphans / over-full groups.
    for index in indices {
      if let group = self[index].supersetGroupId, counts[group] != 2 {
        self[index].supersetGroupId = nil
      }
    }
    // Make pairs adjacent, preserving the first member's position.
    var index = 0
    while index < count {
      let exercise = self[index]
      if let group = exercise.supersetGroupId,
        let partnerIndex = firstIndex(where: {
          $0.id != exercise.id && $0.supersetGroupId == group
        }),
        partnerIndex != index + 1, partnerIndex > index
      {
        let partner = remove(at: partnerIndex)
        insert(partner, at: index + 1)
        index += 2
      } else {
        index += 1
      }
    }
  }
}

struct WorkoutSession: Identifiable, Equatable {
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
  /// Song the user put on the share card. Kept so History can show it again.
  var songTitle: String? = nil
  var songArtist: String? = nil

  /// Wall-clock length. Unfinished sessions count up to now.
  var duration: TimeInterval {
    (endDate ?? Date()).timeIntervalSince(startDate)
  }

  /// Short enough to treat as a QA/test run, not a real workout.
  var isTestSession: Bool { duration < 15 * 60 }
}

extension WorkoutSession: Codable {
  enum CodingKeys: String, CodingKey {
    case id, routineId, routineName, startDate, endDate, entries
    case activeCalories, healthKitUUID, songTitle, songArtist
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
    routineId = try c.decode(UUID.self, forKey: .routineId)
    routineName = try c.decode(String.self, forKey: .routineName)
    startDate = try c.decodeIfPresent(Date.self, forKey: .startDate) ?? Date()
    endDate = try c.decodeIfPresent(Date.self, forKey: .endDate)
    entries = try c.decodeIfPresent([SetEntry].self, forKey: .entries) ?? []
    activeCalories = try c.decodeIfPresent(Double.self, forKey: .activeCalories)
    healthKitUUID = try c.decodeIfPresent(UUID.self, forKey: .healthKitUUID)
    songTitle = try c.decodeIfPresent(String.self, forKey: .songTitle)
    songArtist = try c.decodeIfPresent(String.self, forKey: .songArtist)
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(routineId, forKey: .routineId)
    try c.encode(routineName, forKey: .routineName)
    try c.encode(startDate, forKey: .startDate)
    try c.encodeIfPresent(endDate, forKey: .endDate)
    try c.encode(entries, forKey: .entries)
    try c.encodeIfPresent(activeCalories, forKey: .activeCalories)
    try c.encodeIfPresent(healthKitUUID, forKey: .healthKitUUID)
    try c.encodeIfPresent(songTitle, forKey: .songTitle)
    try c.encodeIfPresent(songArtist, forKey: .songArtist)
  }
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
  /// Stage backdrop for this session. Both devices keep the same pick.
  var workoutScene: String?
}

/// End-of-workout handoff so the phone History can store a Watch finish
/// even when the in-memory iPhone session is already gone.
/// New fields stay optional so an older Watch build still decodes.
struct SessionEndPayload: Codable, Equatable {
  var routineId: UUID
  var activeCalories: Double?
  var completedByExercise: [UUID: Int]?
  var startedAt: Date?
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
  /// Watch: phone just became reachable during a workout — resend the live session.
  static let quickSetResendWatchSession = Notification.Name("quickSet.resendWatchSession")
  static let quickSetWatchAvailability = Notification.Name("quickSet.watch.availability")
}

