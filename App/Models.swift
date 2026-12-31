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
  /// Only there when the sets differ, as in a drop set. The four fields above then
  /// hold the number of sets and the first one. Read and write through `plannedSets`.
  var setTargets: [SetTarget]? = nil
  /// Reminder written during a workout. Optional so old persisted/synced JSON keeps decoding.
  var note: String? = nil
  /// Warmups the routine asks for, before the sets. They never count as sets.
  /// Optional so old persisted/synced JSON keeps decoding.
  var warmups: [WarmupPlan]? = nil
}

/// Equal warmup sets of a routine.
struct WarmupPlan: Codable, Hashable {
  static let maximum = 2

  var sets: Int = 1
  var reps: Int
  /// Follows the weight of the first set. Nil once the warmup has a weight of its own.
  var percent: Int?
  /// Used without a percentage.
  var weightKg: Double = 0
  var restSeconds: Int = 60

  func weightKg(of working: Double, step: Double) -> Double {
    guard let percent else { return weightKg }
    return (working * Double(percent) / 100 / step).rounded() * step
  }
}

/// What one set of an exercise asks for.
struct SetTarget: Codable, Hashable {
  var reps: Int
  var weightKg: Double
  /// Rest after this set. Zero goes straight into the next one, as in a drop set.
  var restSeconds: Int
}

// MARK: - Set plan

extension ExerciseTemplate {
  /// One target per set, always `targetSets` long.
  var plannedSets: [SetTarget] {
    get { (0..<max(0, targetSets)).map(plannedSet) }
    set {
      targetSets = newValue.count
      guard let first = newValue.first else {
        setTargets = nil
        return
      }
      targetReps = first.reps
      targetWeightKg = first.weightKg
      restSeconds = first.restSeconds
      setTargets = newValue.allSatisfy { $0 == first } ? nil : newValue
    }
  }

  /// Target of the set at `index` (0-based). Past the end it repeats the last one.
  func plannedSet(_ index: Int) -> SetTarget {
    guard let setTargets, let last = setTargets.last else {
      return SetTarget(reps: targetReps, weightKg: targetWeightKg, restSeconds: restSeconds)
    }
    return setTargets.indices.contains(index) ? setTargets[index] : last
  }

  /// Target of the set at `index` for a lifter who typed other numbers on the set at
  /// `start`: each number carries over until the plan itself changes it.
  func plannedSet(_ index: Int, carrying reps: Int, weightKg: Double, from start: Int) -> SetTarget {
    var target = plannedSet(index)
    let between = (min(start, index)...index).map(plannedSet)
    if between.allSatisfy({ $0.reps == target.reps }) { target.reps = reps }
    if between.allSatisfy({ $0.weightKg == target.weightKg }) { target.weightKg = weightKg }
    return target
  }

  /// Next time opens with the reps and weight lifted, set by set. The sets left undone,
  /// the rests and the number of sets stay as planned.
  mutating func keepNumbers(of logged: [SetEntry]) {
    guard !logged.isEmpty else { return }
    plannedSets = zip(plannedSets.indices, plannedSets).map { index, planned in
      guard logged.indices.contains(index) else { return planned }
      return SetTarget(
        reps: logged[index].reps,
        weightKg: logged[index].weightKg,
        restSeconds: planned.restSeconds
      )
    }
  }
}

// MARK: - Weight steps

/// How far apart the weights of a gym are. Shared by the iPhone and the Watch.
enum WeightStep {
  /// Dumbbells go 10, 12, 14 kg. Plates and machines go by 2.5.
  static func kg(for exercise: String) -> Double { usesDumbbells(exercise) ? 2 : 2.5 }

  /// `steps` up or down from `value`, always landing on a weight there is: up from 12.5 by 2 is 14.
  static func value(from value: Double, by steps: Double, step: Double) -> Double {
    let place = value / step
    // Pounds saved as kg come back a hair off.
    let isThere = abs(place - place.rounded()) < 0.01
    let start = isThere ? place.rounded() : steps > 0 ? place.rounded(.down) : place.rounded(.up)
    return steps == 0 ? value : (start + steps) * step
  }

  /// There is no field for the equipment, so the name tells.
  private static func usesDumbbells(_ exercise: String) -> Bool {
    let name = exercise.lowercased()
    func has(_ words: [String]) -> Bool { words.contains { name.contains($0) } }
    if has(["dumbbell", "dumbell", "halter"]) { return true }
    if has(["cable", "machine", "barbell", "smith", "kettlebell", "plate", "band", "landmine"]) { return false }
    return has([
      "lateral raise", "front raise", "hammer curl", "arnold press", "concentration curl", "goblet squat",
      "rear delt fly", "reverse fly", "kickback"
    ])
  }
}

// MARK: - Warmups

extension ExerciseTemplate {
  /// The warmups of the plan as sets to do. Their ids come from the exercise, so the iPhone
  /// and the Watch call each one the same without having talked. `step` is what the weight
  /// is rounded to, in kg.
  func plannedWarmups(step: Double? = nil) -> [WarmupSet] {
    let step = step ?? WeightStep.kg(for: name)
    var sets: [WarmupSet] = []
    for warmup in warmups ?? [] {
      for _ in 0..<max(0, warmup.sets) {
        sets.append(WarmupSet(
          id: warmupID(sets.count),
          reps: warmup.reps,
          weightKg: warmup.weightKg(of: targetWeightKg, step: step),
          isDone: false,
          restSeconds: warmup.restSeconds
        ))
      }
    }
    return sets
  }

  private func warmupID(_ index: Int) -> UUID {
    var bytes = id.uuid
    bytes.14 ^= 0xA5
    bytes.15 = bytes.15 &+ UInt8(truncatingIfNeeded: index + 1)
    return UUID(uuid: bytes)
  }

  /// Next time opens with the warmups as they were lifted. One whose weight was not
  /// changed by hand keeps following the first set.
  mutating func keepWarmups(of logged: [SetEntry]) {
    guard var plans = warmups else { return }
    let ids = plannedWarmups().map(\.id)
    var index = 0
    for position in plans.indices {
      for _ in 0..<max(0, plans[position].sets) {
        defer { index += 1 }
        guard let entry = logged.last(where: { $0.id == ids[index] }) else { continue }
        plans[position].reps = entry.reps
        guard plans[position].percent == nil || entry.hasOwnWeight == true else { continue }
        plans[position].percent = nil
        plans[position].weightKg = entry.weightKg
      }
    }
    warmups = plans
  }
}

extension Array where Element == Int {
  /// Rest times after changing the one at `index`. A time also fills the sets below
  /// that had the same one. "No rest" is a drop into the next set, so it stays put.
  func settingRest(_ seconds: Int, at index: Int) -> [Int] {
    guard indices.contains(index) else { return self }
    var next = self
    next[index] = seconds
    guard seconds > 0 else { return next }
    for below in indices.dropFirst(index + 1) {
      guard self[below] == self[index] else { break }
      next[below] = seconds
    }
    return next
  }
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

  /// The partner, when it has the next set after `exercise` rests. A rest that follows a
  /// warmup is still this exercise's turn: its working set of the round is yet to come.
  func partnerAfterRest(
    of exercise: ExerciseTemplate,
    completed: (ExerciseTemplate) -> Int
  ) -> ExerciseTemplate? {
    guard let partner = supersetPartner(of: exercise), completed(partner) < partner.targetSets else { return nil }
    let done = completed(exercise)
    return done > 0 && done >= completed(partner) ? partner : nil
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
  /// Nil is a regular working set, preserving compatibility with existing saves.
  var kind: SetEntryKind? = nil
  /// A warmup whose weight was changed by hand, away from the one the routine worked out.
  var hasOwnWeight: Bool? = nil
}

enum SetEntryKind: String, Codable {
  case warmup
}

// MARK: - WatchConnectivity wire payloads (shared by PhoneSyncService and WatchSyncService)

/// Reps, weight and rest of every set of an exercise, as one device shows them. Whoever
/// changed them last wins, on both devices.
struct SetNumbers: Codable, Equatable {
  var sets: [SetTarget]
  var changedAt: Date
}

/// One warmup set of a workout, planned in the routine or added on the iPhone on the way.
struct WarmupSet: Codable, Equatable, Identifiable {
  var id: UUID
  var reps: Int
  var weightKg: Double
  var isDone: Bool
  /// Nil from builds where a warmup rested as long as the first set.
  var restSeconds: Int? = nil
  /// Its weight was changed by hand during the workout.
  var hasOwnWeight: Bool? = nil
}

/// The warmups of an exercise, as one device shows them. The last change wins.
struct WarmupList: Codable, Equatable {
  var sets: [WarmupSet]
  var changedAt: Date
}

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
  /// Zone the sender shows for `heartRate` (1...5). The Watch may know the lifter's
  /// age and resting rate; the iPhone must not guess a different color.
  var heartRateZone: Int?
  /// Stage backdrop for this session. Both devices keep the same pick.
  var workoutScene: String?
  /// Rest that follows the heart instead of a countdown. The iPhone only sends the
  /// ones it started, until the Watch answers. Nil when there is none.
  var intelligentRest: IntelligentRestRound?
  /// Last such rest that was ended on the iPhone, by its `id`.
  var settledRestId: UUID?
  /// Reps and weight of every logged set, in order. Nil from builds that only count.
  var loggedSets: [UUID: [SetTarget]]?
  /// Exercises whose numbers were changed by hand, so the next set is the same on both
  /// devices before anyone logs it.
  var setNumbers: [UUID: SetNumbers]?
  /// Exercises that had warmups added, changed or logged. The others still have the ones of
  /// the routine. The counts above leave them out.
  var warmups: [UUID: WarmupList]?

  /// Rest left by now: the message took a while to get here, and the rest went on
  /// meanwhile. Nil when there is none, or it ended on the way.
  func restLeft(at date: Date = Date()) -> TimeInterval? {
    guard let restRemaining else { return nil }
    let left = restRemaining - max(0, date.timeIntervalSince(sentAt ?? date))
    return left >= 1 ? left : nil
  }
}

/// End-of-workout handoff so the phone History can store a Watch finish
/// even when the in-memory iPhone session is already gone.
/// New fields stay optional so an older Watch build still decodes.
struct SessionEndPayload: Codable, Equatable {
  var routineId: UUID
  var activeCalories: Double?
  var completedByExercise: [UUID: Int]?
  var startedAt: Date?
  /// Reps and weight of every logged set, in order.
  var loggedSets: [UUID: [SetTarget]]?
  /// When it ended. A late copy of this message must not close the next workout.
  var endedAt: Date?
  /// Started by mistake and left right away with nothing logged: nothing to save.
  var isDiscarded: Bool?
  /// The lifter chose to throw the workout away, logged sets and all.
  var dropsLoggedSets: Bool?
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

