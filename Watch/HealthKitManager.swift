import Foundation
import HealthKit

class HealthKitManager: NSObject, ObservableObject {
  @Published var heartRate: Double?
  @Published var activeCalories: Double?
  @Published private(set) var isSessionRunning = false
  @Published private(set) var heartRateZone: HeartRateZone?
  /// Wall-clock start of the live HK workout (source of truth for elapsed).
  @Published private(set) var workoutStartDate: Date?

  private let store = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  private var restingHeartRate: Double?
  private var estimatedMaximumHeartRate: Double?
  private var isFinishing = false
  private var isRecovering = false
  /// The workout being finished was started by mistake: Health does not keep it.
  private var discardsWorkout = false
  /// A start that came while the last workout was still being saved.
  private var pendingStart: HKWorkoutConfiguration?
  private var heartRateQuery: HKQuery?
  private var didBeginActivity = false
  private var didStartMirroring = false
  private var lastPublishedHeartRateAt = Date.distantPast
  /// When the sensor last delivered anything, even a reading equal to the one on screen.
  private var lastHeartRateSampleAt = Date.distantPast
#if DEBUG
  // DEBUG ONLY: tap BPM to climb zones 1...5, then live again; press and hold to
  // walk back down. Testing the rest detector needs the heart rate to FALL.
  private var debugHeartRateZone: HeartRateZone?

  /// The switch lives on the iPhone and is mirrored over by WatchConnectivity;
  /// once it is off, the fake zone has to let live samples through again.
  private func dropDebugHeartRateZoneIfDisabled() {
    guard debugHeartRateZone != nil, !HeartRateZoneDebug.cyclingEnabled else { return }
    debugHeartRateZone = nil
  }

  /// +1 climbs a zone (past zone 5 goes back to live data), -1 walks back down
  /// (below zone 1 goes back to live data).
  func cycleDebugHeartRateZone(by step: Int = 1) {
    guard HeartRateZoneDebug.cyclingEnabled else { return }
    let current = debugHeartRateZone?.rawValue ?? 0
    let nextRaw = current == 0 && step < 0 ? 5 : current + step
    guard let next = HeartRateZone(rawValue: nextRaw) else {
      debugHeartRateZone = nil
      heartRateZone = nil
      heartRate = nil
      return
    }
    debugHeartRateZone = next
    heartRateZone = next
    heartRate = [110, 140, 155, 170, 185][next.rawValue - 1]
  }
#endif

  var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  /// False once the sensor goes quiet. `heartRate` keeps its last value on screen,
  /// so anything that decides from it has to check this first.
  func hasHeartRateSample(within seconds: TimeInterval) -> Bool {
#if DEBUG
    // A fake zone is set once and holds until the next tap.
    if debugHeartRateZone != nil { return true }
#endif
    return Date().timeIntervalSince(lastHeartRateSampleAt) <= seconds
  }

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
  /// Watch owns the HealthKit workout so optical HR + zone time are recorded.
  func startWorkout(configuration: HKWorkoutConfiguration? = nil) {
    guard isAvailable else { return }
    if isFinishing {
      pendingStart = configuration ?? Self.defaultConfiguration()
      return
    }
    if session != nil {
      isSessionRunning = true
      if heartRateQuery == nil {
        startHeartRateQuery(from: workoutStartDate ?? Date())
      }
      return
    }

    let config = configuration ?? Self.defaultConfiguration()
    do {
      session = try HKWorkoutSession(healthStore: store, configuration: config)
      builder = session?.associatedWorkoutBuilder()
      let dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
      // Ensure HR is collected — required for Apple Fitness heart-rate zones.
      dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
      dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
      builder?.dataSource = dataSource
      session?.delegate = self
      builder?.delegate = self
      // startActivity before the session is prepared blocks the main thread.
      // The delegate starts the activity once HealthKit reports .prepared.
      session?.prepare()
    } catch {
      print("HealthKit workout start failed: \(error)")
      cleanupSessionState()
    }
  }

  private func beginActivity(at date: Date) {
    guard !didBeginActivity, !isFinishing, let session else { return }
    didBeginActivity = true
    let start = workoutStartDate ?? date
    workoutStartDate = start
    session.startActivity(with: start)
    builder?.beginCollection(withStart: start) { _, _ in }
    startMirroring(session)
    startHeartRateQuery(from: start)
    isSessionRunning = true
  }

  /// After `startActivity`. Mirroring is what launches the iPhone in the background.
  /// WatchConnectivity stays in place as the fallback if this fails.
  private func startMirroring(_ session: HKWorkoutSession) {
    guard !didStartMirroring else { return }
    didStartMirroring = true
    Task {
      do {
        try await session.startMirroringToCompanionDevice()
        print("Workout mirroring started")
      } catch {
        print("Workout mirroring failed: \(error.localizedDescription)")
      }
    }
  }

  /// Ends the live session. Uses stopActivity → finish builder → end so HR samples
  /// are flushed into the saved workout (zones won't appear otherwise).
  func stopWorkout(discarding: Bool = false) {
    pendingStart = nil
    guard let session else {
      cleanupSessionState()
      return
    }
    guard !isFinishing else { return }
    isFinishing = true
    discardsWorkout = discarding
    // Or a workout started while this one is being saved would take its start time.
    workoutStartDate = nil
    // Activity never started (still preparing). stopActivity does not emit
    // .stopped, so the session stays alive and the next home launch recovers
    // it on the main thread.
    if !didBeginActivity {
      session.end()
      cleanupSessionState()
      return
    }
    session.stopActivity(with: Date())
  }

  /// Picks up the workout session the app left behind, after a crash or a restart.
  /// With `startsIfGone`, the lifter is mid-workout and gets a new one if there is none.
  func recoverActiveWorkoutIfNeeded(startsIfGone: Bool = false) {
    guard isAvailable, session == nil, !isRecovering else { return }
    isRecovering = true
    store.recoverActiveWorkoutSession { [weak self] recovered, error in
      guard let self else { return }
      if let error {
        print("Workout recovery failed: \(error)")
      }
      DispatchQueue.main.async {
        self.isRecovering = false
        guard self.session == nil else { return }
        guard let recovered else {
          if startsIfGone { self.startWorkout() }
          return
        }
        self.session = recovered
        self.builder = recovered.associatedWorkoutBuilder()
        let dataSource = HKLiveWorkoutDataSource(
          healthStore: self.store,
          workoutConfiguration: recovered.workoutConfiguration
        )
        dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
        dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
        self.builder?.dataSource = dataSource
        self.session?.delegate = self
        self.builder?.delegate = self
        self.workoutStartDate = self.builder?.startDate ?? recovered.startDate
        self.isSessionRunning = recovered.state == .running || recovered.state == .prepared
        // Without this, stopping would drop the workout instead of saving it.
        self.didBeginActivity = recovered.state != .prepared && recovered.state != .notStarted
        self.startHeartRateQuery(from: self.workoutStartDate ?? Date())
        if recovered.state == .running {
          self.startMirroring(recovered)
        }
      }
    }
  }

  private func finishBuilder(endDate: Date) {
    guard let builder else {
      session?.end()
      DispatchQueue.main.async { self.cleanupSessionState() }
      return
    }
    let discards = discardsWorkout
    builder.endCollection(withEnd: endDate) { [weak self] _, error in
      if let error {
        print("HealthKit endCollection failed: \(error)")
      }
      if discards {
        builder.discardWorkout()
        self?.session?.end()
        DispatchQueue.main.async { self?.cleanupSessionState() }
        return
      }
      builder.finishWorkout { [weak self] workout, error in
        if let error {
          print("HealthKit finishWorkout failed: \(error)")
        } else if workout == nil {
          print("HealthKit finishWorkout returned nil workout")
        }
        self?.session?.end()
        DispatchQueue.main.async {
          self?.cleanupSessionState()
        }
      }
    }
  }

  private func cleanupSessionState() {
    if let heartRateQuery {
      store.stop(heartRateQuery)
      self.heartRateQuery = nil
    }
    session = nil
    builder = nil
    isSessionRunning = false
    isFinishing = false
    discardsWorkout = false
    didBeginActivity = false
    didStartMirroring = false
    lastPublishedHeartRateAt = .distantPast
    lastHeartRateSampleAt = .distantPast
    workoutStartDate = nil
    heartRate = nil
    activeCalories = nil
    heartRateZone = nil
    if let pendingStart {
      self.pendingStart = nil
      startWorkout(configuration: pendingStart)
    }
  }

  private func startHeartRateQuery(from start: Date) {
    if let heartRateQuery {
      store.stop(heartRateQuery)
      self.heartRateQuery = nil
    }
    let type = HKQuantityType(.heartRate)
    let predicate = HKQuery.predicateForSamples(
      withStart: start.addingTimeInterval(-30),
      end: nil,
      options: .strictStartDate
    )
    let query = HKAnchoredObjectQuery(
      type: type,
      predicate: predicate,
      anchor: nil,
      limit: HKObjectQueryNoLimit
    ) { [weak self] _, samples, _, _, _ in
      self?.applyLatestHeartRate(from: samples)
    }
    query.updateHandler = { [weak self] _, samples, _, _, _ in
      self?.applyLatestHeartRate(from: samples)
    }
    heartRateQuery = query
    store.execute(query)
  }

  private func applyLatestHeartRate(from samples: [HKSample]?) {
    let unit = HKUnit.count().unitDivided(by: .minute())
    guard let sample = (samples as? [HKQuantitySample])?.last else { return }
    let raw = sample.quantity.doubleValue(for: unit)
    DispatchQueue.main.async {
#if DEBUG
      if self.debugHeartRateZone != nil { return }
#endif
      self.publishHeartRate(raw)
    }
  }

  /// Heart-rate samples arrive many times a second. Each publish rebuilds the
  /// whole session, so the screen only moves when the number actually changes.
  private func publishHeartRate(_ raw: Double) {
    guard let sanitized = Self.sanitize(raw, max: 300) else { return }
    let now = Date()
    lastHeartRateSampleAt = now
    if let heartRate,
       now.timeIntervalSince(lastPublishedHeartRateAt) < 1,
       abs(heartRate - sanitized) < 2 {
      return
    }
    lastPublishedHeartRateAt = now
    heartRate = sanitized
    updateHeartRateZone()
  }

  private static func defaultConfiguration() -> HKWorkoutConfiguration {
    let config = HKWorkoutConfiguration()
    // Indoor traditional strength matches the product; Apple Fitness zones still
    // compute when enough HR samples are attached to the finished workout.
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
#if DEBUG
    dropDebugHeartRateZoneIfDisabled()
    if let debugHeartRateZone {
      heartRateZone = debugHeartRateZone
      return
    }
#endif
    guard let heartRate,
          let restingHeartRate,
          let estimatedMaximumHeartRate,
          estimatedMaximumHeartRate > restingHeartRate
    else {
      // Fall back so the UI still shows a zone while resting HR loads.
      if let heartRate {
        heartRateZone = .estimated(from: heartRate)
      } else {
        heartRateZone = nil
      }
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
      guard workoutSession === self.session else { return }
      switch toState {
      case .prepared:
        self.beginActivity(at: date)
      case .running:
        self.isSessionRunning = true
        if self.workoutStartDate == nil {
          self.workoutStartDate = self.builder?.startDate ?? date
        }
      case .stopped:
        // Apple's required order: stop → endCollection → finishWorkout → end.
        self.finishBuilder(endDate: date)
      case .ended:
        self.isSessionRunning = false
      default:
        break
      }
    }
  }

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
    print("HealthKit workout session failed: \(error)")
    DispatchQueue.main.async {
      self.cleanupSessionState()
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
#if DEBUG
            if self.debugHeartRateZone == nil {
              self.publishHeartRate(raw)
            }
#else
            self.publishHeartRate(raw)
#endif
          }
        case HKQuantityType(.activeEnergyBurned):
          if let raw = stats?.sumQuantity()?.doubleValue(for: .kilocalorie()),
             let kcal = Self.sanitize(raw, max: 50_000),
             self.activeCalories.map({ Int($0) }) != Int(kcal) {
            self.activeCalories = kcal
          }
        default: break
        }
      }
    }
  }
}
