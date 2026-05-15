import Foundation

extension Double {
  /// Converts to `Int` for UI without trapping on non-finite or oversized values.
  func safeDisplayInt(cap: Int = 999_999) -> Int? {
    guard isFinite, self >= 0 else { return nil }
    let clamped = min(self, Double(cap))
    guard clamped <= Double(Int.max) else { return cap }
    return Int(clamped.rounded(.towardZero))
  }
}

extension TimeInterval {
  var safeElapsedComponents: (minutes: Int, seconds: Int) {
    guard isFinite, self >= 0 else { return (0, 0) }
    let total = min(Int(self.rounded(.towardZero)), 24 * 3600)
    return (total / 60, total % 60)
  }
}
