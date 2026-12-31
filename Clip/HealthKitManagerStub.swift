import Foundation
import SwiftUI

/// App Clip stub — no HealthKit framework / no permission prompts.
final class HealthKitManager: NSObject, ObservableObject {
  @Published var heartRate: Double?
  @Published var activeCalories: Double?
  @Published private(set) var heartRateZone: HeartRateZone?
  @Published private(set) var workoutStartDate: Date?

  var isAvailable: Bool { false }
  var isWorkoutSharingAuthorized: Bool { false }

  func requestAuthorization() async {}
  func resetLiveMetrics() {
    heartRate = nil
    heartRateZone = nil
    activeCalories = nil
  }
  func startWorkout() { resetLiveMetrics() }
  func stopWorkout(discarding: Bool = false) { resetLiveMetrics() }
  func applyMirroredHeartRate(_ bpm: Double?, zone: Int? = nil) { _ = bpm }

  func fetchTraditionalStrengthSessions(yearsBack: Int = 2) async throws -> [WorkoutSession] {
    _ = yearsBack
    return []
  }

#if DEBUG
  func cycleDebugHeartRateZone(by step: Int = 1) {}
  func clearDebugHeartRateZone() {}
#endif
}
