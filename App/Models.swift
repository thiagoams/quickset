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
}

struct ExerciseTemplate: Codable, Identifiable, Hashable {
  var id: UUID = UUID()
  var name: String
  var targetSets: Int = 3
  var targetReps: Int = 12
  var targetWeightKg: Double = 16
  var restSeconds: Int = 60
}

struct WorkoutSession: Codable, Identifiable {
  var id: UUID = UUID()
  var routineId: UUID
  var routineName: String
  var startDate: Date = Date()
  var endDate: Date?
  var entries: [SetEntry] = []
}

struct SetEntry: Codable, Identifiable {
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
  var restRemaining: TimeInterval?
  var restExerciseId: UUID?
  /// When this payload was sent (drops stale WatchConnectivity messages).
  var sentAt: Date?
  /// Increments each time a device starts a new rest period.
  var restGeneration: UInt64?
}

struct RoutinesWirePayload: Codable {
  var routines: [WorkoutRoutine]
}

extension Notification.Name {
  static let quickSetInboundSession = Notification.Name("quickSet.inbound.session")
  static let quickSetRemoteSessionStart = Notification.Name("quickSet.remote.sessionStart")
  static let quickSetRemoteSessionEnd = Notification.Name("quickSet.remote.sessionEnd")
}
