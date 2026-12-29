import Foundation

// Shared between the iPhone (App) and Watch targets — Foundation only on purpose:
// the rule has to compile and run off-device (shell harness, Button lab) with no
// HealthKit or WatchKit in the way. See `Models.swift` for the same pattern.

/// Every tunable in one place, so retuning never means reading the rule.
struct IntelligentRestConfig: Equatable {
  /// Zone that counts as recovered.
  var readyZone: Int = 1
  /// Time in or above `readyZone` before it is believed.
  var dwell: TimeInterval = 5
  /// The heart lags behind the set. It gets this long to leave `readyZone`; past
  /// that it has nothing to say, and the countdown takes over.
  var riseWindow: TimeInterval = 30
  /// An older reading says nothing about right now.
  var readingLifetime: TimeInterval = 10
  /// No reading for this long is a dead sensor: the countdown takes over.
  var signalTimeout: TimeInterval = 30
  /// Zone 1 may never come late in a workout. The rest ends here anyway, unless a
  /// longer one was planned.
  var cap: TimeInterval = 180

  static let `default` = IntelligentRestConfig()
}

/// A rest with no countdown, as both devices show it. Log Set starts it on either
/// one; the Watch has the sensor, so the Watch says when it is over.
struct IntelligentRestRound: Codable, Equatable {
  enum Stage: String, Codable {
    /// Heart still coming down.
    case recovering
    /// Rest is up, time to lift.
    case done
  }

  var id = UUID()
  var stage: Stage = .recovering
  /// Exercise of the set that was just logged.
  var exerciseId: UUID
  /// Rest planned for that set, for when the heart has nothing to say.
  var plannedRest: TimeInterval
  var startedAt = Date()

  /// How long "Resting activated" stays up before the heart takes over.
  static let introDuration: TimeInterval = 3
  /// How long "Time to lift" stays up.
  static let doneDuration: TimeInterval = 5
  /// How long the iPhone waits for the Watch to pick up a rest started there.
  static let answerTimeout: TimeInterval = 10

  /// Counts up from Log Set, for a clock on screen. Only a reference: it never ends the rest.
  var clock: ClosedRange<Date> { startedAt...startedAt.addingTimeInterval(3600) }

  func elapsed(at date: Date = Date()) -> TimeInterval {
    max(0, date.timeIntervalSince(startedAt))
  }

  func introRemaining(at date: Date = Date()) -> TimeInterval {
    guard stage == .recovering else { return 0 }
    return max(0, Self.introDuration - elapsed(at: date))
  }

  /// What a countdown started at Log Set would still show.
  func plannedRemaining(at date: Date = Date()) -> TimeInterval {
    max(0, plannedRest - elapsed(at: date))
  }

  /// No rest outlives the detector's cap; anything older is a late message.
  func remainingLifetime(at date: Date = Date()) -> TimeInterval {
    max(0, max(IntelligentRestConfig.default.cap, plannedRest) + 30 - elapsed(at: date))
  }
}

enum IntelligentRestVerdict: Equatable {
  /// Heart still up, or still being read.
  case resting
  /// Rest is over: buzz the lifter.
  case ready
  /// The heart cannot tell. Finish the planned rest on the clock.
  case countdown(remaining: TimeInterval)
}

/// Follows the heart from Log Set until it is back in zone 1.
///
/// Log Set is the only thing that says a set happened. This only answers "recovered
/// yet?", and hands over to the countdown when it has no way of knowing: a set that
/// never took the heart out of zone 1, or a sensor that went quiet.
struct IntelligentRestDetector {
  let round: IntelligentRestRound
  let config: IntelligentRestConfig

  /// The heart was seen above zone 1. Before that, zone 1 is not a recovery.
  private var didRise = false
  private var raisedSince: Date?
  private var calmSince: Date?
  private var lastReadingAt: Date

  init(round: IntelligentRestRound, config: IntelligentRestConfig = .default) {
    self.round = round
    self.config = config
    lastReadingAt = round.startedAt
  }

  /// Call about once a second. `zone` is the app's own zone for the current heart
  /// rate, never recomputed here; nil when there is no fresh reading.
  mutating func update(zone: Int?, at date: Date) -> IntelligentRestVerdict {
    if let zone {
      lastReadingAt = date
      if zone > config.readyZone {
        calmSince = nil
        raisedSince = raisedSince ?? date
      } else {
        raisedSince = nil
        calmSince = calmSince ?? date
      }
    } else {
      // Nothing is decided from a gap, so no streak survives one.
      raisedSince = nil
      calmSince = nil
    }

    if lasted(raisedSince, at: date) { didRise = true }
    if didRise, lasted(calmSince, at: date) { return .ready }

    let elapsed = round.elapsed(at: date)
    if elapsed >= max(config.cap, round.plannedRest) { return .ready }

    let neverRose = !didRise && raisedSince == nil
      && elapsed >= min(config.riseWindow, round.plannedRest)
    let lostSignal = date.timeIntervalSince(lastReadingAt) >= config.signalTimeout
    guard neverRose || lostSignal else { return .resting }
    let remaining = round.plannedRemaining(at: date)
    return remaining >= 1 ? .countdown(remaining: remaining) : .ready
  }

  private func lasted(_ start: Date?, at date: Date) -> Bool {
    start.map { date.timeIntervalSince($0) >= config.dwell } ?? false
  }
}

// MARK: - Fixtures (DEBUG only)

#if DEBUG
/// Scripted heart-rate zones, second by second from Log Set. Same cases drive the
/// Button lab on the iPhone and the shell harness (`scripts/check-rest-detector.sh`).
struct IntelligentRestFixture: Identifiable {
  let name: String
  var plannedRest: TimeInterval = 60
  /// Seconds spent in each zone. Nil is a sensor that says nothing.
  let zones: [(seconds: Int, zone: Int?)]
  let expected: (verdict: IntelligentRestVerdict, second: Int)

  var id: String { name }

  /// First verdict that ends the rest, with the second it came at.
  var outcome: (verdict: IntelligentRestVerdict, second: Int)? {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    var detector = IntelligentRestDetector(
      round: IntelligentRestRound(exerciseId: UUID(), plannedRest: plannedRest, startedAt: start)
    )
    let trace = zones.flatMap { Array(repeating: $0.zone, count: $0.seconds) }
    for (second, zone) in trace.enumerated() {
      let verdict = detector.update(zone: zone, at: start.addingTimeInterval(TimeInterval(second)))
      if verdict != .resting { return (verdict, second) }
    }
    return nil
  }

  var passes: Bool {
    guard let outcome else { return false }
    return outcome == expected
  }

  static func describe(_ result: (verdict: IntelligentRestVerdict, second: Int)?) -> String {
    guard let result else { return "still resting" }
    switch result.verdict {
    case .resting: return "still resting"
    case .ready: return "ready @ \(result.second) s"
    case let .countdown(remaining): return "countdown of \(Int(remaining)) s @ \(result.second) s"
    }
  }

  static let all: [IntelligentRestFixture] = [
    IntelligentRestFixture(
      name: "Heavy squat comes down to zone 1",
      zones: [(10, 4), (20, 3), (20, 2), (20, 1)],
      expected: (.ready, 55)
    ),
    IntelligentRestFixture(
      name: "Heart still climbing at Log Set",
      zones: [(10, 1), (20, 3), (15, 2), (20, 1)],
      expected: (.ready, 50)
    ),
    IntelligentRestFixture(
      name: "Light curl never leaves zone 1",
      zones: [(90, 1)],
      expected: (.countdown(remaining: 30), 30)
    ),
    IntelligentRestFixture(
      name: "Never leaves zone 1, planned rest under 30 s",
      plannedRest: 20,
      zones: [(90, 1)],
      expected: (.ready, 20)
    ),
    IntelligentRestFixture(
      name: "One stray high reading is not a rise",
      zones: [(8, 1), (3, 2), (90, 1)],
      expected: (.countdown(remaining: 30), 30)
    ),
    IntelligentRestFixture(
      name: "Rises right at the end of the window",
      zones: [(28, 1), (20, 2), (20, 1)],
      expected: (.ready, 53)
    ),
    IntelligentRestFixture(
      name: "Bounces on the line, then settles",
      zones: [(20, 3), (3, 1), (3, 2), (3, 1), (3, 2), (20, 1)],
      expected: (.ready, 37)
    ),
    IntelligentRestFixture(
      name: "Never comes back to zone 1",
      zones: [(300, 2)],
      expected: (.ready, 180)
    ),
    IntelligentRestFixture(
      name: "Never comes back, longer rest planned",
      plannedRest: 240,
      zones: [(300, 2)],
      expected: (.ready, 240)
    ),
    IntelligentRestFixture(
      name: "No heart rate at all",
      zones: [(90, nil)],
      expected: (.countdown(remaining: 30), 30)
    ),
    IntelligentRestFixture(
      name: "Sensor dies mid-rest",
      plannedRest: 90,
      zones: [(20, 3), (120, nil)],
      expected: (.countdown(remaining: 41), 49)
    ),
    IntelligentRestFixture(
      name: "Sensor dies, planned rest already over",
      plannedRest: 45,
      zones: [(20, 3), (120, nil)],
      expected: (.ready, 49)
    ),
    IntelligentRestFixture(
      name: "Short gap does not count as zone 1",
      zones: [(20, 3), (3, 1), (8, nil), (20, 1)],
      expected: (.ready, 36)
    ),
  ]
}
#endif
