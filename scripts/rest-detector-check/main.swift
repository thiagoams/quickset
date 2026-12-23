// Runs the scripted heart-rate traces through the real detector source.
// Compile from the project root:
//   ./scripts/check-rest-detector.sh
import Foundation

var failed = 0
for fixture in IntelligentRestFixture.all {
  let actual = fixture.events
  let line = actual.map { "\($0.kind)@\(Int($0.time))" }.joined(separator: "  ")
  if fixture.passes {
    print("PASS  \(fixture.name)\n      \(line)")
  } else {
    failed += 1
    print("FAIL  \(fixture.name)\n      \(line)")
    for problem in fixture.failures {
      print("      -> \(problem)")
    }
  }
}

// Log Set is already counted: the detector must sit out the rest that follows
// and only re-arm after the heart comes back down.
var manual = IntelligentRestDetector()
let base = Date(timeIntervalSince1970: 1_700_000_000)
manual.noteManualLog(at: base)
var manualEvents: [String] = []
for second in 0..<30 {
  _ = manual.ingest(bpm: 170, zone: 3, at: base.addingTimeInterval(TimeInterval(second)))
}
for second in 30..<60 {
  _ = manual.ingest(bpm: 120, zone: 1, at: base.addingTimeInterval(TimeInterval(second)))
}
for second in 60..<80 {
  for event in manual.ingest(
    bpm: 175,
    zone: 3,
    at: base.addingTimeInterval(TimeInterval(second))
  ) {
    manualEvents.append("\(event)@\(second)")
  }
}
if manualEvents.count == 1, manualEvents[0].hasPrefix("armed") {
  print("PASS  Manual log stays out of the way\n      \(manualEvents.joined(separator: "  "))")
} else {
  failed += 1
  print("FAIL  Manual log stays out of the way: \(manualEvents)")
}

/// A detector that just finished one set and is resting, at second 40.
func restingDetector() -> IntelligentRestDetector {
  var detector = IntelligentRestDetector()
  for second in 0..<40 {
    let lifting = second < 38
    _ = detector.ingest(
      bpm: lifting ? 168 : 150,
      zone: 3,
      at: base.addingTimeInterval(TimeInterval(second))
    )
  }
  return detector
}

func check(_ name: String, _ passes: Bool, _ detail: String) {
  if !passes { failed += 1 }
  print("\(passes ? "PASS" : "FAIL")  \(name)\n      \(detail)")
}

// The sensor dies mid-rest: no more samples, only the clock. The set still counts, once.
var deaf = restingDetector()
var deafEvents: [String] = []
for second in 40..<400 {
  for event in deaf.expireRest(at: base.addingTimeInterval(TimeInterval(second))) {
    deafEvents.append("\(event)@\(second)")
  }
}
check(
  "Dead sensor still ends the rest",
  deafEvents.count == 1 && deafEvents[0].hasPrefix("ready"),
  deafEvents.joined(separator: "  ")
)

// Go now counted the set: zone 1 must not count it again, and the next effort is new.
var skipped = restingDetector()
skipped.skipRest()
var skippedEvents: [String] = []
for second in 40..<120 {
  let resting = second < 90
  for event in skipped.ingest(
    bpm: resting ? 105 : 170,
    zone: resting ? 1 : 4,
    at: base.addingTimeInterval(TimeInterval(second))
  ) {
    skippedEvents.append("\(event)@\(second)")
  }
}
check(
  "Go now is not counted twice",
  skippedEvents.count == 1 && skippedEvents[0].hasPrefix("armed"),
  skippedEvents.joined(separator: "  ")
)

print(failed == 0 ? "\nAll fixtures pass." : "\n\(failed) failing.")
exit(failed == 0 ? 0 : 1)
