import Foundation

// Shared between the iPhone (App) and Watch targets — Foundation only on purpose:
// the state machine has to compile and run off-device (shell harness, Button lab)
// with no HealthKit or WatchKit in the way. See `Models.swift` for the same pattern.

/// Every tunable in one place, so retuning never means reading the state machine.
struct IntelligentRestConfig: Equatable {
  /// Zone that counts as "lifting".
  var activeZone: Int = 3
  /// Sustained time in `activeZone` before the effort counts as started.
  var activeDwell: TimeInterval = 15
  /// Fall from the running max that confirms the peak and ends the effort.
  var peakDropBPM: Double = 8
  /// Climb from the lowest point of the rest that counts as lifting again. A heart
  /// still coming down through `activeZone` is recovery, not a new effort.
  var rearmRiseBPM: Double = 8
  /// Zone that counts as recovered.
  var readyZone: Int = 1
  /// Sustained time in `readyZone` before the ready buzz.
  var readyDwell: TimeInterval = 5
  /// A longer gap between samples is a dead sensor: no transition, no buzz.
  var gapTolerance: TimeInterval = 10
  /// Next effort before zone 1: a rest shorter than this is the same round
  /// continuing (superset A -> B), a longer one is a new set.
  var minRestToCommit: TimeInterval = 30
  /// Median window that strips single-sample optical spikes.
  var medianWindow: Int = 3
  /// Safety valve: an effort that never confirms a peak is closed here.
  var activeTimeout: TimeInterval = 180
  /// Zone 1 may never come late in a workout. The set counts after this anyway.
  var readyCap: TimeInterval = 180

  static let `default` = IntelligentRestConfig()
}

enum IntelligentRestReadyReason: String, Equatable {
  /// Heart came down to `readyZone` and stayed there.
  case recovered
  /// `readyCap` ran out before the heart got there.
  case cap
}

enum IntelligentRestEvent: Equatable {
  /// Sustained effort seen: a set has started.
  case armed(at: Date)
  /// Heart fell off the peak: the effort is over, rest begins.
  case roundEnded(peakAt: Date, peakBPM: Double)
  /// Rest is over: count the set and buzz the lifter. Fires once per round.
  case ready(reason: IntelligentRestReadyReason)
  /// Heart went back up after a real rest that never reached `ready`: the
  /// previous round is a set, and the next one is already on.
  case roundCommitted
  /// Heart went back up too soon: same round continues (superset A -> B).
  case sameRound
  /// Samples went missing; nothing was decided from them.
  case stale
}

/// The rest being followed by heart rate, as both devices show it. The Watch owns
/// it and sends it to the iPhone; there is no countdown behind it.
struct IntelligentRestRound: Codable, Equatable {
  enum Stage: String, Codable {
    /// Heart still coming down. The set is not counted yet.
    case recovering
    /// Set counted, ready for the next one.
    case done
  }

  var id = UUID()
  var stage: Stage = .recovering
  /// Exercises that get one set from this round. A superset pair shares it.
  var exerciseIds: [UUID]
  var setNumber: Int
  var startedAt = Date()

  /// How long "Resting activated" stays up before the heart takes over.
  static let introDuration: TimeInterval = 3
  /// No rest outlives the detector's cap; anything older is a late message.
  static let lifetime = IntelligentRestConfig.default.readyCap + 30

  func introRemaining(at date: Date = Date()) -> TimeInterval {
    guard stage == .recovering else { return 0 }
    return min(Self.introDuration, max(0, Self.introDuration - date.timeIntervalSince(startedAt)))
  }

  func remainingLifetime(at date: Date = Date()) -> TimeInterval {
    max(0, Self.lifetime - date.timeIntervalSince(startedAt))
  }
}

/// Heart-rate-only set detector: Idle -> Active -> Resting -> Active...
///
/// A set counts when the heart is back in `readyZone`. Two fallbacks keep it from
/// getting lost: the next effort starting first, and `readyCap`.
struct IntelligentRestDetector {
  enum Phase: Equatable {
    case idle
    case active
    case resting
  }

  private(set) var phase: Phase = .idle
  private(set) var peakBPM: Double = 0
  /// Smoothed heart rate of the newest sample, for the status line.
  private(set) var smoothedBPM: Double?

  let config: IntelligentRestConfig

  private var recent: [(bpm: Double, date: Date)] = []
  private var lastDate: Date?
  private var highStart: Date?
  private var lowStart: Date?
  private var armedAt: Date?
  private var restStartedAt: Date?
  /// Lowest smoothed heart rate since the effort ended.
  private var restLowBPM: Double = 0
  /// The set behind the current rest is already counted: the next effort is new.
  private var isRoundCounted = false
  /// After Log Set the lifter is already resting; wait for a dip before re-arming.
  private var waitingForDip = false

  init(config: IntelligentRestConfig = .default) {
    self.config = config
  }

  /// One short line for the session screen: what the detector thinks right now.
  var statusLine: String {
    let bpm = Int(smoothedBPM ?? 0)
    switch phase {
    case .idle:
      return waitingForDip ? "Rest — manual" : "Listening"
    case .active:
      return "Set · \(bpm)"
    case .resting:
      return isRoundCounted ? "Listening" : "Recovering · \(bpm)"
    }
  }

  mutating func reset() {
    phase = .idle
    peakBPM = 0
    smoothedBPM = nil
    recent = []
    lastDate = nil
    highStart = nil
    lowStart = nil
    armedAt = nil
    restStartedAt = nil
    restLowBPM = 0
    isRoundCounted = false
    waitingForDip = false
  }

  /// Go now was tapped: the caller counted the set without waiting for zone 1.
  mutating func skipRest() {
    guard phase == .resting else { return }
    isRoundCounted = true
  }

  /// Ends a rest that outlasted `readyCap`. Runs on the clock, not on samples, so
  /// a sensor that dies mid-rest cannot hold the set forever.
  mutating func expireRest(at date: Date) -> [IntelligentRestEvent] {
    guard phase == .resting, !isRoundCounted, let restStartedAt,
      date.timeIntervalSince(restStartedAt) >= config.readyCap
    else { return [] }
    isRoundCounted = true
    return [.ready(reason: .cap)]
  }

  /// Log Set was pressed: that effort is already counted. Stay out of the way
  /// until the heart comes back down.
  mutating func noteManualLog(at date: Date) {
    reset()
    lastDate = date
    waitingForDip = true
  }

  /// Feeds one heart-rate sample. `zone` is the app's own zone for that BPM
  /// (`HealthKitManager.heartRateZone`), never recomputed here.
  /// `minimumRest` holds `ready` back: a superset passes `minRestToCommit`, because
  /// a quick dip on the way from A to B is not the end of the round.
  mutating func ingest(
    bpm rawBPM: Double?,
    zone: Int?,
    at date: Date,
    minimumRest: TimeInterval = 0
  ) -> [IntelligentRestEvent] {
    guard let rawBPM, rawBPM.isFinite, rawBPM > 0, let zone, (1...5).contains(zone) else {
      return []
    }

    let previousDate = lastDate
    let gap = previousDate.map { date.timeIntervalSince($0) } ?? 0
    let fresh = previousDate != nil && gap >= 0 && gap <= config.gapTolerance
    lastDate = date

    recent.append((rawBPM, date))
    if recent.count > max(config.medianWindow, 1) {
      recent.removeFirst()
    }
    let bpm = medianBPM()
    smoothedBPM = bpm

    // Sensor gap: dwells do not survive it, and nothing is decided from it.
    if previousDate != nil, !fresh {
      highStart = nil
      lowStart = nil
      if phase == .active {
        // The pre-gap peak is not trustworthy anymore; restart it here.
        peakBPM = bpm
        armedAt = date
      }
      return [.stale]
    }

    var isLifting = zone >= config.activeZone
    if phase == .resting {
      restLowBPM = min(restLowBPM, bpm)
      isLifting = isLifting && bpm >= restLowBPM + config.rearmRiseBPM
    }
    if isLifting {
      if highStart == nil { highStart = date }
    } else {
      highStart = nil
    }
    if zone <= config.readyZone {
      if lowStart == nil { lowStart = date }
    } else {
      lowStart = nil
    }

    switch phase {
    case .idle:
      if waitingForDip {
        guard zone < config.activeZone else { return [] }
        waitingForDip = false
      }
      guard let highStart, date.timeIntervalSince(highStart) >= config.activeDwell else {
        return []
      }
      phase = .active
      armedAt = date
      peakBPM = bpm
      isRoundCounted = false
      return [.armed(at: date)]

    case .active:
      if bpm > peakBPM { peakBPM = bpm }
      let timedOut = armedAt.map { date.timeIntervalSince($0) >= config.activeTimeout } ?? false
      guard timedOut || bpm <= peakBPM - config.peakDropBPM else { return [] }
      let peakAt = peakDate(fallingTo: bpm)
      let peak = peakBPM
      phase = .resting
      restStartedAt = date
      restLowBPM = bpm
      isRoundCounted = false
      // Both dwells restart here: a streak from before the peak must not be
      // read as "already back at it" the second the effort ends.
      lowStart = nil
      highStart = nil
      return [.roundEnded(peakAt: peakAt, peakBPM: peak)]

    case .resting:
      let elapsed = restStartedAt.map { date.timeIntervalSince($0) } ?? 0
      var events = expireRest(at: date)

      if !isRoundCounted, elapsed >= minimumRest,
        let lowStart, date.timeIntervalSince(lowStart) >= config.readyDwell
      {
        isRoundCounted = true
        events.append(.ready(reason: .recovered))
      }

      if let highStart, date.timeIntervalSince(highStart) >= config.activeDwell {
        phase = .active
        armedAt = date
        let wasCounted = isRoundCounted
        isRoundCounted = false
        restStartedAt = nil
        lowStart = nil
        // The new effort gets its own peak; carrying the old one over would
        // re-confirm a drop on the very next sample.
        peakBPM = bpm
        if wasCounted {
          events.append(.armed(at: date))
        } else if elapsed >= config.minRestToCommit {
          events.append(.roundCommitted)
        } else {
          // Same round: A went straight into B.
          events.append(.sameRound)
        }
      }
      return events
    }
  }

  /// The set ended at the last sample that was still at the peak, not at the
  /// sample where the drop was confirmed.
  private func peakDate(fallingTo bpm: Double) -> Date {
    guard let lastDate else { return Date() }
    guard let peakSample = recent.last(where: { $0.bpm >= bpm + config.peakDropBPM }) else {
      return lastDate
    }
    return peakSample.date
  }

  private func medianBPM() -> Double {
    let window = max(config.medianWindow, 1)
    let values = recent.suffix(window).map(\.bpm).sorted()
    guard !values.isEmpty else { return 0 }
    return values[values.count / 2]
  }
}

// MARK: - Fixtures (DEBUG only)

#if DEBUG
/// Scripted heart-rate traces. Same cases drive the Button lab on the iPhone and
/// the shell harness (`swiftc Watch/IntelligentRestDetector.swift main.swift`).
struct IntelligentRestFixture: Identifiable {
  let name: String
  var minimumRest: TimeInterval = 0
  let samples: [(time: TimeInterval, bpm: Double, zone: Int)]
  let expectation: [(kind: String, time: TimeInterval)]

  var id: String { name }

  /// Feeds the trace through a fresh detector at one sample per second.
  var events: [(kind: String, time: TimeInterval)] {
    var detector = IntelligentRestDetector()
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    var out: [(kind: String, time: TimeInterval)] = []
    for sample in samples {
      let events = detector.ingest(
        bpm: sample.bpm,
        zone: sample.zone,
        at: base.addingTimeInterval(sample.time),
        minimumRest: minimumRest
      )
      for event in events {
        out.append((Self.kind(of: event), sample.time))
      }
    }
    return out
  }

  /// Kinds and times have to line up; times within a second are close enough.
  var failures: [String] {
    let actual = events
    guard actual.count == expectation.count else {
      return ["expected \(expectation.count) events, got \(actual.count)"]
    }
    var problems: [String] = []
    for (expected, got) in zip(expectation, actual) {
      if expected.kind != got.kind {
        problems.append("expected \(expected.kind)@\(Int(expected.time)), got \(got.kind)@\(Int(got.time))")
      } else if abs(expected.time - got.time) > 1.5 {
        problems.append("\(got.kind) at \(Int(got.time)) s, expected \(Int(expected.time)) s")
      }
    }
    return problems
  }

  var passes: Bool { failures.isEmpty }

  private static func kind(of event: IntelligentRestEvent) -> String {
    switch event {
    case .armed: return "armed"
    case .roundEnded: return "roundEnded"
    case .ready(let reason): return "ready.\(reason.rawValue)"
    case .roundCommitted: return "roundCommitted"
    case .sameRound: return "sameRound"
    case .stale: return "stale"
    }
  }

  /// 1 Hz samples for each segment, starting at `start`.
  static func trace(
    _ segments: [(TimeInterval, Double, Int)],
    start: TimeInterval = 0
  ) -> [(time: TimeInterval, bpm: Double, zone: Int)] {
    var time = start
    var out: [(time: TimeInterval, bpm: Double, zone: Int)] = []
    for (duration, bpm, zone) in segments {
      for step in 0..<Int(duration) {
        out.append((time + TimeInterval(step), bpm, zone))
      }
      time += duration
    }
    return out
  }

  static let all: [IntelligentRestFixture] = [
    IntelligentRestFixture(
      name: "Heavy squat",
      samples: trace([(20, 95, 1), (18, 168, 3), (2, 150, 2), (70, 120, 1)]),
      expectation: [
        ("armed", 35),
        ("roundEnded", 39),
        ("ready.recovered", 45),
      ]
    ),
    IntelligentRestFixture(
      name: "Light curl, never zone 3",
      samples: trace([(20, 95, 1), (60, 132, 2)]),
      expectation: []
    ),
    IntelligentRestFixture(
      name: "Slow recovery hits the cap",
      samples: trace([(20, 95, 1), (20, 178, 3), (2, 160, 2), (200, 130, 2)]),
      expectation: [
        ("armed", 35),
        ("roundEnded", 41),
        ("ready.cap", 221),
      ]
    ),
    IntelligentRestFixture(
      name: "Heart comes down slowly through zone 3",
      samples: trace([
        (20, 95, 1), (20, 178, 4), (12, 166, 4), (12, 156, 4), (12, 146, 3), (10, 130, 2), (20, 110, 1),
      ]) + trace([(18, 172, 4)], start: 106),
      expectation: [
        ("armed", 35),
        ("roundEnded", 41),
        ("ready.recovered", 91),
        ("armed", 122),
      ]
    ),
    IntelligentRestFixture(
      name: "Sensor gap during rest",
      samples: trace([(20, 95, 1), (18, 168, 3), (2, 150, 2), (5, 120, 1)], start: 0)
        + trace([(60, 120, 1)], start: 60),
      expectation: [
        ("armed", 35),
        ("roundEnded", 39),
        ("stale", 60),
        ("ready.recovered", 66),
      ]
    ),
    IntelligentRestFixture(
      name: "Noisy optical sensor",
      samples: trace([(20, 95, 1)])
        + jitter(seconds: 20, values: [180, 175, 185], zone: 3, start: 20)
        + trace([(2, 150, 2), (70, 120, 1)], start: 40),
      expectation: [
        ("armed", 35),
        ("roundEnded", 41),
        ("ready.recovered", 47),
      ]
    ),
    IntelligentRestFixture(
      name: "Superset round, then a real rest",
      minimumRest: 30,
      samples: trace([(20, 95, 1), (18, 170, 3)])
        + trace([(2, 168, 3), (20, 176, 3), (2, 150, 2), (10, 120, 2), (12, 110, 1)], start: 38)
        + trace([(18, 172, 3)], start: 84),
      expectation: [
        ("armed", 35),
        ("roundEnded", 61),
        ("roundCommitted", 99),
      ]
    ),
    IntelligentRestFixture(
      name: "Two sets, each back in zone 1",
      samples: trace([
        (20, 95, 1), (18, 168, 3), (2, 150, 3), (30, 125, 2), (20, 108, 1),
        (18, 168, 3), (2, 150, 3), (30, 125, 2), (20, 108, 1),
      ]),
      expectation: [
        ("armed", 35),
        ("roundEnded", 39),
        ("ready.recovered", 76),
        ("armed", 106),
        ("roundEnded", 109),
        ("ready.recovered", 146),
      ]
    ),
    IntelligentRestFixture(
      name: "Next set starts before zone 1",
      samples: trace([(20, 95, 1), (18, 168, 3), (2, 150, 3), (45, 125, 2), (18, 168, 3)]),
      expectation: [
        ("armed", 35),
        ("roundEnded", 39),
        ("roundCommitted", 101),
      ]
    ),
    IntelligentRestFixture(
      name: "Went early (rest < 30 s)",
      samples: trace([(20, 95, 1), (18, 168, 3), (2, 150, 2), (8, 120, 2)])
        + trace([(18, 172, 3)], start: 48),
      expectation: [
        ("armed", 35),
        ("roundEnded", 39),
        ("sameRound", 63),
      ]
    ),
  ]

  /// Alternating values, for the median filter.
  static func jitter(
    seconds: TimeInterval,
    values: [Double],
    zone: Int,
    start: TimeInterval
  ) -> [(time: TimeInterval, bpm: Double, zone: Int)] {
    (0..<Int(seconds)).map { step in
      (start + TimeInterval(step), values[step % values.count], zone)
    }
  }
}
#endif
