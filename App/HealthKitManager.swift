import Foundation
import HealthKit

class HealthKitManager: NSObject, ObservableObject {
  @Published var heartRate: Double?
  @Published var activeCalories: Double?
  @Published private(set) var heartRateZone: HeartRateZone?

  private let store = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?

  var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  func requestAuthorization() async {
    guard isAvailable else { return }
    let share: Set<HKSampleType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.activeEnergyBurned),
      HKObjectType.workoutType(),
    ]
    let read: Set<HKObjectType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.activeEnergyBurned),
      HKObjectType.workoutType(),
    ]
    try? await store.requestAuthorization(toShare: share, read: read)
  }

  func startWorkout() {
    guard isAvailable else { return }
    let config = Self.defaultConfiguration()
    do {
      session = try HKWorkoutSession(healthStore: store, configuration: config)
      builder = session?.associatedWorkoutBuilder()
      builder?.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
      session?.delegate = self
      builder?.delegate = self
      let now = Date()
      session?.startActivity(with: now)
      builder?.beginCollection(withStart: now) { _, _ in }
    } catch {
      print("HealthKit workout start failed: \(error)")
    }
  }

  /// Launches the Watch companion into the foreground for this workout.
  /// Native HealthKit handoff — this is what puts the Watch app "on top".
  func launchWatchAppForWorkout() {
    guard isAvailable else { return }
    let config = Self.defaultConfiguration()
    Task {
      do {
        try await store.startWatchApp(toHandle: config)
      } catch {
        print("startWatchApp failed: \(error)")
      }
    }
  }

  private static func defaultConfiguration() -> HKWorkoutConfiguration {
    let config = HKWorkoutConfiguration()
    config.activityType = .traditionalStrengthTraining
    config.locationType = .indoor
    return config
  }

  func stopWorkout() {
    guard let session else { return }
    session.end()
    builder?.endCollection(withEnd: Date()) { [weak self] _, _ in
      self?.builder?.finishWorkout { _, _ in }
    }
    self.session = nil
    self.builder = nil
  }

  private static func sanitize(_ value: Double, max: Double) -> Double? {
    guard value.isFinite, value >= 0, value <= max else { return nil }
    return value
  }
}

extension HealthKitManager: HKWorkoutSessionDelegate {
  func workoutSession(
    _ workoutSession: HKWorkoutSession,
    didChangeTo toState: HKWorkoutSessionState,
    from fromState: HKWorkoutSessionState,
    date: Date
  ) {}

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}
}

extension HealthKitManager: HKLiveWorkoutBuilderDelegate {
  func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

  func workoutBuilder(
    _ workoutBuilder: HKLiveWorkoutBuilder,
    didCollectDataOf collectedTypes: Set<HKSampleType>
  ) {
    for type in collectedTypes {
      guard let qty = type as? HKQuantityType else { continue }
      let stats = workoutBuilder.statistics(for: qty)
      DispatchQueue.main.async {
        switch qty {
        case HKQuantityType(.heartRate):
          let bpm = HKUnit.count().unitDivided(by: .minute())
          if let raw = stats?.mostRecentQuantity()?.doubleValue(for: bpm) {
            self.heartRate = Self.sanitize(raw, max: 300)
            if let hr = self.heartRate {
              self.heartRateZone = .estimated(from: hr)
            }
          }
        case HKQuantityType(.activeEnergyBurned):
          if let raw = stats?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            self.activeCalories = Self.sanitize(raw, max: 50_000)
          }
        default: break
        }
      }
    }
  }
}
