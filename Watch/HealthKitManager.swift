import Foundation
import HealthKit

enum HeartRateZone: Int {
  case one = 1
  case two
  case three
  case four
  case five
}

class HealthKitManager: NSObject, ObservableObject {
  @Published var heartRate: Double?
  @Published var activeCalories: Double?
  @Published private(set) var isSessionRunning = false
  @Published private(set) var heartRateZone: HeartRateZone?

  private let store = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  private var restingHeartRate: Double?
  private var estimatedMaximumHeartRate: Double?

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
      HKQuantityType(.restingHeartRate),
      HKQuantityType(.activeEnergyBurned),
      HKObjectType.workoutType(),
    ]
    try? await store.requestAuthorization(toShare: share, read: read)
    loadHeartRateZoneProfile()
  }

  /// Starts (or no-ops if already running) an HK workout session.
  /// An active session is what keeps QuickSet in the Dock / Always On as the
  /// current workout — the Watch equivalent of a Live Activity.
  func startWorkout(configuration: HKWorkoutConfiguration? = nil) {
    guard isAvailable else { return }
    if session != nil {
      isSessionRunning = true
      return
    }

    let config = configuration ?? Self.defaultConfiguration()
    do {
      session = try HKWorkoutSession(healthStore: store, configuration: config)
      builder = session?.associatedWorkoutBuilder()
      builder?.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
      session?.delegate = self
      builder?.delegate = self
      session?.prepare()
      let now = Date()
      session?.startActivity(with: now)
      builder?.beginCollection(withStart: now) { _, _ in }
      isSessionRunning = true
    } catch {
      print("HealthKit workout start failed: \(error)")
      isSessionRunning = false
    }
  }

  func stopWorkout() {
    guard let session else {
      isSessionRunning = false
      return
    }
    session.end()
    builder?.endCollection(withEnd: Date()) { [weak self] _, _ in
      self?.builder?.finishWorkout { _, _ in }
      DispatchQueue.main.async {
        self?.session = nil
        self?.builder = nil
        self?.isSessionRunning = false
        self?.heartRate = nil
        self?.activeCalories = nil
      }
    }
  }

  /// Restores a workout session after the app crashed mid-workout.
  func recoverActiveWorkoutIfNeeded() {
    guard isAvailable, session == nil else { return }
    store.recoverActiveWorkoutSession { [weak self] recovered, error in
      guard let self else { return }
      if let error {
        print("Workout recovery failed: \(error)")
        return
      }
      guard let recovered else { return }
      DispatchQueue.main.async {
        self.session = recovered
        self.builder = recovered.associatedWorkoutBuilder()
        self.builder?.dataSource = HKLiveWorkoutDataSource(
          healthStore: self.store,
          workoutConfiguration: recovered.workoutConfiguration
        )
        self.session?.delegate = self
        self.builder?.delegate = self
        self.isSessionRunning = recovered.state == .running || recovered.state == .prepared
      }
    }
  }

  private static func defaultConfiguration() -> HKWorkoutConfiguration {
    let config = HKWorkoutConfiguration()
    config.activityType = .traditionalStrengthTraining
    config.locationType = .indoor
    return config
  }

  private static func sanitize(_ value: Double, max: Double) -> Double? {
    guard value.isFinite, value >= 0, value <= max else { return nil }
    return value
  }

  /// Mirrors Apple Watch's automatic five-zone model: heart-rate reserve
  /// (estimated maximum minus resting HR), split at 60/70/80/90%.
  private func loadHeartRateZoneProfile() {
    if let birthComponents = try? store.dateOfBirthComponents(),
       let birthDate = Calendar.current.date(from: birthComponents),
       let age = Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year,
       (10...120).contains(age) {
      estimatedMaximumHeartRate = Double(220 - age)
    }

    let type = HKQuantityType(.restingHeartRate)
    let start = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? .distantPast
    let predicate = HKQuery.predicateForSamples(withStart: start, end: Date())
    let query = HKStatisticsQuery(
      quantityType: type,
      quantitySamplePredicate: predicate,
      options: .discreteAverage
    ) { [weak self] _, result, _ in
      let unit = HKUnit.count().unitDivided(by: .minute())
      guard let value = result?.averageQuantity()?.doubleValue(for: unit),
            let resting = Self.sanitize(value, max: 220)
      else { return }
      DispatchQueue.main.async {
        self?.restingHeartRate = resting
        self?.updateHeartRateZone()
      }
    }
    store.execute(query)
  }

  private func updateHeartRateZone() {
    guard let heartRate,
          let restingHeartRate,
          let estimatedMaximumHeartRate,
          estimatedMaximumHeartRate > restingHeartRate
    else {
      heartRateZone = nil
      return
    }

    let reserve = estimatedMaximumHeartRate - restingHeartRate
    let boundaries = [0.6, 0.7, 0.8, 0.9].map {
      restingHeartRate + reserve * $0
    }

    switch heartRate {
    case ..<boundaries[0]: heartRateZone = .one
    case ..<boundaries[1]: heartRateZone = .two
    case ..<boundaries[2]: heartRateZone = .three
    case ..<boundaries[3]: heartRateZone = .four
    default: heartRateZone = .five
    }
  }
}

extension HealthKitManager: HKWorkoutSessionDelegate {
  func workoutSession(
    _ workoutSession: HKWorkoutSession,
    didChangeTo toState: HKWorkoutSessionState,
    from fromState: HKWorkoutSessionState,
    date: Date
  ) {
    DispatchQueue.main.async {
      self.isSessionRunning = (toState == .running || toState == .prepared)
      if toState == .ended {
        self.session = nil
        self.builder = nil
        self.isSessionRunning = false
      }
    }
  }

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
    print("HealthKit workout session failed: \(error)")
    DispatchQueue.main.async {
      self.isSessionRunning = false
    }
  }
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
            self.updateHeartRateZone()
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
