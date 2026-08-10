import HealthKit
import WatchKit

/// Receives system workout handoff from iPhone (`startWatchApp`) and recovery after crash.
/// That path is what brings the Watch app to the front like an ongoing activity.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
  func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
    NotificationCenter.default.post(
      name: .quickSetHandleWorkoutConfiguration,
      object: workoutConfiguration
    )
  }

  func handleActiveWorkoutRecovery() {
    NotificationCenter.default.post(name: .quickSetRecoverActiveWorkout, object: nil)
  }
}
