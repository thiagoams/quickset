import Foundation
#if os(watchOS)
import WatchKit
#else
import AudioToolbox
import UIKit
#endif

// Shared between the iPhone (App) and Watch targets — single physical file included in
// both target memberships (see Color+Brand.swift for the same pattern). Keep it that way
// so the two timers can't silently drift apart again.
@Observable
class RestTimerManager {
  var timeRemaining: TimeInterval = 0
  var isActive: Bool = false
  var isFinished: Bool = false
  /// Watch-only: lets the user mute the haptic buzz. Always true on iPhone.
  var alertEnabled: Bool = true

  @ObservationIgnored private var endDate: Date?
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var didFireHaptic: Bool = false

  func start(duration: TimeInterval) {
    let seconds = max(1, duration)
    timer?.invalidate()
    endDate = Date().addingTimeInterval(seconds)
    timeRemaining = seconds
    isActive = true
    isFinished = false
    didFireHaptic = false
    scheduleTimer()
    tick()
  }

  /// Nudges the end time forward/backward (iPhone ±30 buttons, Watch crown, etc.).
  func adjust(by seconds: TimeInterval) {
    guard let current = endDate, isActive else { return }
    endDate = max(current.addingTimeInterval(seconds), Date().addingTimeInterval(1))
    timeRemaining = max(0, endDate!.timeIntervalSinceNow)
  }

  func skip() {
    endDate = Date().addingTimeInterval(-0.5)
    tick()
  }

  func reset() {
    timer?.invalidate()
    timer = nil
    isActive = false
    isFinished = false
    timeRemaining = 0
    endDate = nil
    didFireHaptic = false
  }

  /// Watch-only: re-syncs the countdown after the app returns from the background,
  /// since watchOS suspends timers more aggressively than iOS.
  func checkOnForeground() {
    guard isActive else { return }
    tick()
  }

  private func scheduleTimer() {
    timer?.invalidate()
    let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func tick() {
    guard let end = endDate else { return }
    let remaining = end.timeIntervalSinceNow

    if remaining <= 0 {
      timeRemaining = 0
      guard !isFinished else { return }
      isFinished = true
      isActive = false
      timer?.invalidate()
      timer = nil
      if alertEnabled && !didFireHaptic {
        didFireHaptic = true
        playCompletionFeedback()
      }
    } else {
      timeRemaining = remaining
    }
  }

  private func playCompletionFeedback() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    let soundOn = UserDefaults.standard.object(forKey: AppPreferenceKey.soundEnabled) as? Bool ?? true

    #if os(watchOS)
    if hapticsOn || soundOn {
      WKInterfaceDevice.current().play(.notification)
    }
    #else
    if hapticsOn {
      UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    if soundOn {
      AudioServicesPlaySystemSound(1057)
    }
    #endif
  }

  private var displaySeconds: Int {
    guard timeRemaining.isFinite, timeRemaining >= 0 else { return 0 }
    let capped = min(ceil(timeRemaining), Double(24 * 3600))
    guard capped <= Double(Int.max) else { return 24 * 3600 }
    return Int(capped)
  }

  var formattedTime: String {
    let total = displaySeconds
    return String(format: "%d:%02d", total / 60, total % 60)
  }

  /// Watch-only: compact format that drops the leading "0:" while under a minute,
  /// since the watch's small screen has less room than the iPhone's.
  var watchFormattedTime: String {
    let total = displaySeconds
    if total >= 60 {
      return String(format: "%d:%02d", total / 60, total % 60)
    }
    return String(format: "%02d", total)
  }

  /// Remaining rest duration for WatchConnectivity sync (receiver uses local clock).
  var restRemainingForSync: TimeInterval? {
    guard isActive, let end = endDate else { return nil }
    let r = end.timeIntervalSinceNow
    return r > 0 ? r : nil
  }
}
