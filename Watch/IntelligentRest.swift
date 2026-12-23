import Foundation
import UserNotifications
import WatchKit

/// Feedback for the intelligent rest detector. Kept apart from the state machine
/// so `IntelligentRestDetector.swift` stays Foundation-only (both targets, testable).
enum IntelligentRestAlert {
  private static let notificationId = "qs.intelligent.rest.ready"

  /// The effort ended and the rest began. One tap, unlike the double buzz at the end.
  static func playResting() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    WKInterfaceDevice.current().play(.directionDown)
  }

  /// "Rest is up, it's time to lift." Fires once per round.
  static func playReady() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      let device = WKInterfaceDevice.current()
      device.play(.success)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        device.play(.success)
      }
    }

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
