import Foundation
import HealthKit
import os
import UserNotifications

/// iPhone companion HealthKit. The Watch owns the live workout (optical HR +
/// Fitness heart-rate zones). This manager hands the session off to Watch via
/// `startWatchApp`. A workout that starts on the Watch comes back through
/// `WorkoutMirroring`, which is registered at launch.
class HealthKitManager: NSObject, ObservableObject {
  @Published var heartRate: Double? {
    didSet {
      if let heartRate { liveReadings.append(.init(date: Date(), bpm: heartRate)) }
    }
  }
  /// Every reading that arrived during this workout. Apple Health on the iPhone can be
  /// minutes behind the Watch, and the finish screen cannot wait for it.
  private(set) var liveReadings: [HeartRateZoneBreakdown.Sample] = []
  @Published var activeCalories: Double?
  @Published private(set) var heartRateZone: HeartRateZone?
  @Published private(set) var workoutStartDate: Date?

  private let store = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  private var isFinishing = false
  private var discardsWorkout = false
#if DEBUG
  // DEBUG ONLY: tap BPM / rest timer to climb zones 1...5, then live again;
  // press and hold to walk back down. Testing the rest detector needs the heart
  // rate to FALL, which a one-way cycle cannot do.
  private var debugHeartRateZone: HeartRateZone?

  /// Drops the fake zone the moment the switch goes off, so live data comes back
  /// without needing a tap.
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

  func clearDebugHeartRateZone() {
    debugHeartRateZone = nil
  }
#endif

  var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  /// Share access for workouts. Read-only denials stay hidden by HealthKit.
  var isWorkoutSharingAuthorized: Bool {
    guard isAvailable else { return false }
    return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
  }

  /// Settings reads `isWorkoutSharingAuthorized` again after returning from the Health screen.
  func refreshSharingAuthorization() {
    objectWillChange.send()
  }

  func requestAuthorization() async {
    guard isAvailable else { return }
    let share: Set<HKSampleType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.activeEnergyBurned),
      HKObjectType.workoutType(),
    ]
    var read: Set<HKObjectType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.restingHeartRate),
      HKQuantityType(.activeEnergyBurned),
      HKObjectType.workoutType(),
    ]
    if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) {
      read.insert(dob)
    }
    try? await store.requestAuthorization(toShare: share, read: read)
  }

  func resetLiveMetrics() {
#if DEBUG
    if debugHeartRateZone != nil { return }
#endif
    heartRate = nil
    liveReadings = []
    heartRateZone = nil
    activeCalories = nil
  }

  /// Prefer Watch as the HealthKit workout owner. Falls back to a local session
  /// only if `startWatchApp` fails (no Watch / not reachable).
  func startWorkout() {
    resetLiveMetrics()
    launchWatchAppForWorkout(fallbackToLocal: true)
  }

  /// Heart rate mirrored from Watch during a companion workout (no local HK session).
  func applyMirroredHeartRate(_ bpm: Double?, zone: Int? = nil) {
#if DEBUG
    dropDebugHeartRateZoneIfDisabled()
    if debugHeartRateZone != nil { return }
#endif
    guard let bpm, let sanitized = Self.sanitize(bpm, max: 300) else { return }
    heartRate = sanitized
    heartRateZone = zone.flatMap(HeartRateZone.init(rawValue:)) ?? .estimated(from: sanitized)
  }

  /// Reads Traditional Strength Training workouts from Apple Health for History.
  /// Skips samples written by this app (already logged via `finishSession`).
  func fetchTraditionalStrengthSessions(yearsBack: Int = 2) async throws -> [WorkoutSession] {
    guard isAvailable else { return [] }

    let start = Calendar.current.date(byAdding: .year, value: -yearsBack, to: Date()) ?? .distantPast
    let typePredicate = HKQuery.predicateForWorkouts(with: .traditionalStrengthTraining)
    let datePredicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
    let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [typePredicate, datePredicate])
    let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
    let ourBundle = Bundle.main.bundleIdentifier

    let samples: [HKSample] = try await withCheckedThrowingContinuation { continuation in
      let query = HKSampleQuery(
        sampleType: .workoutType(),
        predicate: predicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [sort]
      ) { _, results, error in
        if let error {
          continuation.resume(throwing: error)
          return
        }
        continuation.resume(returning: results ?? [])
      }
      store.execute(query)
    }

    return samples.compactMap { sample -> WorkoutSession? in
      guard let workout = sample as? HKWorkout else { return nil }
      if let ourBundle,
         workout.sourceRevision.source.bundleIdentifier == ourBundle {
        return nil
      }

      let brand = (workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let sourceName = workout.sourceRevision.source.name
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let name: String = {
        if let brand, !brand.isEmpty { return brand }
        if !sourceName.isEmpty { return sourceName }
        return "Strength Training"
      }()

      return WorkoutSession(
        id: UUID(),
        routineId: workout.uuid,
        routineName: name,
        startDate: workout.startDate,
        endDate: workout.endDate,
        entries: [],
        activeCalories: nil,
        healthKitUUID: workout.uuid
      )
    }
  }

  /// Enriches imported sessions with active energy (statistics can be empty until queried).
  func enrichSessionsWithCalories(_ sessions: [WorkoutSession]) async -> [WorkoutSession] {
    var result: [WorkoutSession] = []
    for var session in sessions {
      if session.activeCalories == nil {
        let end = session.endDate ?? session.startDate.addingTimeInterval(3600)
        session.activeCalories = await activeEnergy(
          from: session.startDate.addingTimeInterval(-30),
          to: end.addingTimeInterval(30)
        )
      }
      result.append(session)
    }
    return result
  }

  /// Active energy for a time window (used to backfill History after Watch saves).
  func activeEnergy(from start: Date, to end: Date) async -> Double? {
    guard isAvailable, end > start else { return nil }
    let type = HKQuantityType(.activeEnergyBurned)
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    return await withCheckedContinuation { continuation in
      let query = HKStatisticsQuery(
        quantityType: type,
        quantitySamplePredicate: predicate,
        options: .cumulativeSum
      ) { _, stats, _ in
        let value = stats?.sumQuantity()?.doubleValue(for: .kilocalorie())
        continuation.resume(returning: value.flatMap { Self.sanitize($0, max: 50_000) })
      }
      store.execute(query)
    }
  }

  /// Average BPM for a window. Returns nil when no samples exist.
  func averageHeartRate(from start: Date, to end: Date) async -> Double? {
    guard isAvailable, end > start else { return nil }
    let type = HKQuantityType(.heartRate)
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    let unit = HKUnit.count().unitDivided(by: .minute())
    return await withCheckedContinuation { continuation in
      let query = HKStatisticsQuery(
        quantityType: type,
        quantitySamplePredicate: predicate,
        options: .discreteAverage
      ) { _, stats, _ in
        let value = stats?.averageQuantity()?.doubleValue(for: unit)
        continuation.resume(returning: value.flatMap { Self.sanitize($0, max: 300) })
      }
      store.execute(query)
    }
  }

  /// Fitness-style time-in-zone for a workout window (from Health heart-rate samples).
  /// `live` fills in what Apple Health has not received yet.
  func heartRateZoneBreakdown(
    from start: Date,
    to end: Date,
    live: [HeartRateZoneBreakdown.Sample] = []
  ) async -> HeartRateZoneBreakdown? {
    guard isAvailable, end > start else { return nil }

    var samples = await heartRateSamples(from: start, to: end)
    samples += live.filter { $0.date >= start && $0.date <= end }.map { ($0.date, $0.bpm) }
    samples.sort { $0.date < $1.date }
    guard !samples.isEmpty else { return nil }

    let profile = await heartRateZoneProfile()
    let times = Self.timeInZones(samples: samples, end: end, boundaries: profile.boundaries)
    let average = await averageHeartRate(from: start, to: end)
      ?? samples.map(\.bpm).reduce(0, +) / Double(samples.count)

    let rows: [HeartRateZoneBreakdown.Row] = HeartRateZone.allCases.map { zone in
      let idx = zone.rawValue - 1
      let lower: Int?
      let upper: Int?
      switch zone {
      case .one:
        lower = nil
        upper = Int(profile.boundaries[0].rounded(.down))
      case .two, .three, .four:
        lower = Int(profile.boundaries[idx - 1].rounded(.down)) + 1
        upper = Int(profile.boundaries[idx].rounded(.down))
      case .five:
        lower = Int(profile.boundaries[3].rounded(.down)) + 1
        upper = nil
      }
      return HeartRateZoneBreakdown.Row(
        zone: zone,
        duration: times[idx],
        lowerBPM: lower,
        upperBPM: upper
      )
    }

    return HeartRateZoneBreakdown(
      averageBPM: average,
      rows: rows,
      samples: samples.map { .init(date: $0.date, bpm: $0.bpm) },
      limits: profile.boundaries
    )
  }

  private func heartRateSamples(from start: Date, to end: Date) async -> [(date: Date, bpm: Double)] {
    let type = HKQuantityType(.heartRate)
    let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
    let unit = HKUnit.count().unitDivided(by: .minute())

    let samples: [HKSample] = await withCheckedContinuation { continuation in
      let query = HKSampleQuery(
        sampleType: type,
        predicate: predicate,
        limit: HKObjectQueryNoLimit,
        sortDescriptors: [sort]
      ) { _, results, _ in
        continuation.resume(returning: results ?? [])
      }
      store.execute(query)
    }

    return samples.compactMap { sample -> (Date, Double)? in
      guard let quantity = sample as? HKQuantitySample else { return nil }
      let bpm = quantity.quantity.doubleValue(for: unit)
      guard let sanitized = Self.sanitize(bpm, max: 300) else { return nil }
      return (quantity.startDate, sanitized)
    }
  }

  private struct ZoneProfile {
    /// Upper bounds for zones 1…4 (zone 5 is unbounded above).
    var boundaries: [Double]
  }

  /// Prefer Karvonen (resting + max), else % of estimated max HR — same spirit as Watch / Fitness.
  private func heartRateZoneProfile() async -> ZoneProfile {
    let maxHR = estimatedMaximumHeartRate() ?? 190
    let resting = await recentRestingHeartRate()

    if let resting, maxHR > resting {
      let reserve = maxHR - resting
      let boundaries = [0.6, 0.7, 0.8, 0.9].map { resting + reserve * $0 }
      return ZoneProfile(boundaries: boundaries)
    }

    return ZoneProfile(boundaries: [0.6, 0.7, 0.8, 0.9].map { maxHR * $0 })
  }

  private func estimatedMaximumHeartRate() -> Double? {
    guard let components = try? store.dateOfBirthComponents(),
          let birth = Calendar.current.date(from: components),
          let age = Calendar.current.dateComponents([.year], from: birth, to: Date()).year,
          (10...120).contains(age)
    else { return nil }
    return Double(220 - age)
  }

  private func recentRestingHeartRate() async -> Double? {
    let type = HKQuantityType(.restingHeartRate)
    let start = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? .distantPast
    let predicate = HKQuery.predicateForSamples(withStart: start, end: Date())
    let unit = HKUnit.count().unitDivided(by: .minute())
    return await withCheckedContinuation { continuation in
      let query = HKStatisticsQuery(
        quantityType: type,
        quantitySamplePredicate: predicate,
        options: .discreteAverage
      ) { _, stats, _ in
        let value = stats?.averageQuantity()?.doubleValue(for: unit)
        continuation.resume(returning: value.flatMap { Self.sanitize($0, max: 220) })
      }
      store.execute(query)
    }
  }

  /// Attribute each sample→next gap to the zone of the sample (Fitness-style estimate).
  private static func timeInZones(
    samples: [(date: Date, bpm: Double)],
    end: Date,
    boundaries: [Double]
  ) -> [TimeInterval] {
    var times = Array(repeating: TimeInterval(0), count: 5)
    guard !samples.isEmpty, boundaries.count >= 4 else { return times }

    for index in samples.indices {
      let sample = samples[index]
      let nextDate = index + 1 < samples.count ? samples[index + 1].date : end
      let dt = max(0, nextDate.timeIntervalSince(sample.date))
      guard dt > 0 else { continue }
      times[zoneIndex(for: sample.bpm, boundaries: boundaries)] += dt
    }
    return times
  }

  private static func zoneIndex(for bpm: Double, boundaries: [Double]) -> Int {
    switch bpm {
    case ..<boundaries[0]: return 0
    case ..<boundaries[1]: return 1
    case ..<boundaries[2]: return 2
    case ..<boundaries[3]: return 3
    default: return 4
    }
  }

  /// Fills missing kcal on already-imported / finished sessions.
  func backfillMissingCalories(for sessions: [WorkoutSession]) async -> [(UUID, Double)] {
    guard isAvailable else { return [] }
    var updates: [(UUID, Double)] = []
    for session in sessions where session.activeCalories == nil {
      let end = session.endDate ?? session.startDate.addingTimeInterval(3600)
      if let kcal = await activeEnergy(
        from: session.startDate.addingTimeInterval(-60),
        to: end.addingTimeInterval(60)
      ) {
        updates.append((session.id, kcal))
      }
    }
    return updates
  }

  /// Launches the Watch companion into the foreground for this workout.
  func launchWatchAppForWorkout(fallbackToLocal: Bool = false) {
    guard isAvailable else {
      return
    }
    let config = Self.defaultConfiguration()
    Task {
      do {
        try await store.startWatchApp(toHandle: config)
      } catch {
        print("startWatchApp failed: \(error)")
        if fallbackToLocal {
          await MainActor.run { self.startLocalWorkout() }
        }
      }
    }
  }

  /// Local iPhone session — no optical HR, so Fitness won't show zone time.
  /// Only used when Watch handoff fails.
  private func startLocalWorkout() {
    guard isAvailable, session == nil else { return }
    let config = Self.defaultConfiguration()
    do {
      session = try HKWorkoutSession(healthStore: store, configuration: config)
      builder = session?.associatedWorkoutBuilder()
      let dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
      dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
      dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
      builder?.dataSource = dataSource
      session?.delegate = self
      builder?.delegate = self
      let now = Date()
      workoutStartDate = now
      session?.startActivity(with: now)
      builder?.beginCollection(withStart: now) { _, _ in }
    } catch {
      print("HealthKit local workout start failed: \(error)")
      cleanupSessionState()
    }
  }

  private static func defaultConfiguration() -> HKWorkoutConfiguration {
    let config = HKWorkoutConfiguration()
    config.activityType = .traditionalStrengthTraining
    config.locationType = .indoor
    return config
  }

  func stopWorkout(discarding: Bool = false) {
    guard let session else {
      cleanupSessionState()
      return
    }
    guard !isFinishing else { return }
    isFinishing = true
    discardsWorkout = discarding
    session.stopActivity(with: Date())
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
      builder.finishWorkout { [weak self] _, error in
        if let error {
          print("HealthKit finishWorkout failed: \(error)")
        }
        self?.session?.end()
        DispatchQueue.main.async {
          self?.cleanupSessionState()
        }
      }
    }
  }

  private func cleanupSessionState() {
    session = nil
    builder = nil
    isFinishing = false
    discardsWorkout = false
    workoutStartDate = nil
    heartRate = nil
    activeCalories = nil
    heartRateZone = nil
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
  ) {
    DispatchQueue.main.async {
      switch toState {
      case .stopped:
        self.finishBuilder(endDate: date)
      case .running where self.workoutStartDate == nil:
        self.workoutStartDate = self.builder?.startDate ?? date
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
            if self.debugHeartRateZone != nil { return }
#endif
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

/// Receives a workout the Watch mirrored with `startMirroringToCompanionDevice`.
///
/// Registered from `App.init`, not from a view: HealthKit launches this app in
/// the background and only delivers the session if the handler is already set.
/// That launch includes a one-time permission to start a Live Activity from
/// the background, so `Activity.request` has to happen here, before the
/// permission expires.
final class WorkoutMirroring: NSObject, HKWorkoutSessionDelegate {
  static let shared = WorkoutMirroring()

  private let store = HKHealthStore()
  private let pendingLock = NSLock()
  private var pendingRoutine: WorkoutRoutine?
  private var session: HKWorkoutSession?
  private let log = Logger(subsystem: "com.thiagoaugusto.gymset", category: "mirroring")

  private override init() {
    super.init()
  }

  func register() {
    guard HKHealthStore.isHealthDataAvailable() else { return }
    store.workoutSessionMirroringStartHandler = { [weak self] mirrored in
      self?.receive(mirrored)
    }
  }

  /// WatchConnectivity still carries the routine. Remember it so the mirrored
  /// session can name the Live Activity if that message won the race.
  func rememberRoutine(_ routine: WorkoutRoutine) {
    pendingLock.lock()
    pendingRoutine = routine
    pendingLock.unlock()
  }

  private func receive(_ mirrored: HKWorkoutSession) {
    log.log("mirrored session received, state=\(mirrored.state.rawValue, privacy: .public)")
    session = mirrored
    mirrored.delegate = self
    let routine = takePendingRoutine()
      ?? WorkoutRoutine(name: "Workout", exercises: [])
    Task { @MainActor in
      let error = WorkoutLiveActivityController.shared.start(routine: routine, completed: [:])
      if let error {
        self.log.error("Activity.request failed: \(error.localizedDescription, privacy: .public)")
        self.postFollowNotification()
      } else {
        self.log.log("Activity.request succeeded")
      }
    }
  }

  private func takePendingRoutine() -> WorkoutRoutine? {
    pendingLock.lock()
    let routine = pendingRoutine
    pendingLock.unlock()
    return routine
  }

  private func postFollowNotification() {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized
        || settings.authorizationStatus == .provisional
        || settings.authorizationStatus == .ephemeral
      else {
        self.log.error("follow notification skipped: notifications not authorized")
        return
      }
      let content = UNMutableNotificationContent()
      content.title = "Treino iniciado no Watch"
      content.body = "Toque pra acompanhar"
      content.sound = .default
      let request = UNNotificationRequest(
        identifier: "qs.watch-workout-started",
        content: content,
        trigger: nil
      )
      center.add(request) { error in
        if let error {
          self.log.error("follow notification failed: \(error.localizedDescription, privacy: .public)")
        } else {
          self.log.log("follow notification posted")
        }
      }
    }
  }

  func workoutSession(
    _ workoutSession: HKWorkoutSession,
    didChangeTo toState: HKWorkoutSessionState,
    from fromState: HKWorkoutSessionState,
    date: Date
  ) {}

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
    log.error("mirrored session failed: \(error.localizedDescription, privacy: .public)")
  }

  func workoutSession(
    _ workoutSession: HKWorkoutSession,
    didDisconnectFromRemoteDeviceWithError error: Error?
  ) {
    if workoutSession === session {
      session = nil
    }
  }
}
