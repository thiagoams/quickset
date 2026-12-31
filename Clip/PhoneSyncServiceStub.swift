import Foundation
import Observation

/// App Clip stub — no WatchConnectivity. Watch always unavailable.
final class PhoneSyncService: NSObject {
  static let shared = PhoneSyncService()

  static var isWatchAvailable: Bool { false }

  func markSessionEndListenerReady() {}
  func takePendingSessionEnds() -> [SessionEndPayload] { [] }

  func bind(
    routinesProvider: @escaping () -> [WorkoutRoutine],
    weeklySessionsProvider: @escaping () -> Int
  ) {
    _ = routinesProvider
    _ = weeklySessionsProvider
  }

  func activate() {}
  func pushRoutines(_ routines: [WorkoutRoutine]) { _ = routines }
  func pushPreferences() {}
  func pushSession(_ payload: SessionSyncPayload) { _ = payload }
  func pushSessionStart(_ routine: WorkoutRoutine) { _ = routine }
  func pushSessionEnd(routineId: UUID, activeCalories: Double? = nil, isDiscarded: Bool = false) {
    _ = isDiscarded
    _ = routineId
    _ = activeCalories
  }
}
