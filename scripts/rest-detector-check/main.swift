// Runs the scripted heart-rate zones through the real detector source.
// Run it from the project root:
//   ./scripts/check-rest-detector.sh
import Foundation

var failed = 0
for fixture in IntelligentRestFixture.all {
  let outcome = IntelligentRestFixture.describe(fixture.outcome)
  if fixture.passes {
    print("PASS  \(fixture.name)\n      \(outcome)")
  } else {
    failed += 1
    print("FAIL  \(fixture.name)\n      \(outcome)")
    print("      -> expected \(IntelligentRestFixture.describe(fixture.expected))")
  }
}

print(failed == 0 ? "\nAll fixtures pass." : "\n\(failed) failing.")
exit(failed == 0 ? 0 : 1)
