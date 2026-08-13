import Foundation
import WidgetKit

/// Shared App Group bridge between the Watch app and the rest-timer complication.
enum RestTimerComplicationBridge {
  static let kind = "QuickSetRestTimer"
  static let appGroupID = "group.app.quickset.shared"

  private enum Key {
    static let endDate = "qs.rest.endDate"
    static let duration = "qs.rest.duration"
    static let isActive = "qs.rest.isActive"
  }

  struct Snapshot: Equatable {
    var endDate: Date?
    var duration: TimeInterval
    var isActive: Bool

    var startDate: Date? {
      guard let endDate, duration > 0 else { return nil }
      return endDate.addingTimeInterval(-duration)
    }
  }

  private static var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroupID)
  }

  static func publish(endDate: Date?, duration: TimeInterval, isActive: Bool) {
    let defaults = defaults
    if isActive, let endDate, duration > 0 {
      defaults?.set(endDate.timeIntervalSince1970, forKey: Key.endDate)
      defaults?.set(duration, forKey: Key.duration)
      defaults?.set(true, forKey: Key.isActive)
    } else {
      defaults?.removeObject(forKey: Key.endDate)
      defaults?.removeObject(forKey: Key.duration)
      defaults?.set(false, forKey: Key.isActive)
    }
    defaults?.synchronize()
    WidgetCenter.shared.reloadTimelines(ofKind: kind)
  }

  static func load() -> Snapshot {
    let defaults = defaults
    let isActive = defaults?.bool(forKey: Key.isActive) ?? false
    let duration = defaults?.double(forKey: Key.duration) ?? 0
    let endInterval = defaults?.double(forKey: Key.endDate) ?? 0
    let endDate = endInterval > 0 ? Date(timeIntervalSince1970: endInterval) : nil

    if isActive, let endDate, endDate > Date(), duration > 0 {
      return Snapshot(endDate: endDate, duration: duration, isActive: true)
    }
    return Snapshot(endDate: nil, duration: 0, isActive: false)
  }
}
