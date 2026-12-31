import Foundation
import UserNotifications

/// Feedback for the intelligent rest detector. Kept apart from the state machine
/// so `IntelligentRestDetector.swift` stays Foundation-only (both targets, testable).
enum IntelligentRestAlert {
  private static let notificationId = "qs.intelligent.rest.ready"

  /// "Rest is up, it's time to lift." Fires once per round.
  static func playReady() {
    RestHaptics.playLift()

    let notificationsOn =
      UserDefaults.standard.object(forKey: AppPreferenceKey.restNotificationsEnabled) as? Bool ?? true
    guard notificationsOn else { return }
    let content = UNMutableNotificationContent()
    content.title = "Rest over"
    content.body = "Time to lift."
    content.sound = .default
    let request = UNNotificationRequest(
      identifier: notificationId,
      content: content,
      trigger: nil
    )
    UNUserNotificationCenter.current().add(request)
  }
}
