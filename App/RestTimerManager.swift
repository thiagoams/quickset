import Foundation
import UserNotifications
#if os(watchOS)
import WatchKit
#else
import AudioToolbox
import CoreHaptics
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
  @ObservationIgnored private(set) var startedAt: Date?
  @ObservationIgnored private var totalDuration: TimeInterval = 0
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var didFireHaptic: Bool = false
  @ObservationIgnored private var lastCountdownSecond: Int = .max
  @ObservationIgnored private var ranOutAt: Date?
  @ObservationIgnored private let restNotificationId = "qs.rest.timer.done"

  func start(duration: TimeInterval) {
    let seconds = max(1, duration)
    timer?.invalidate()
    RestHaptics.stop()
    startedAt = Date()
    endDate = startedAt!.addingTimeInterval(seconds)
    totalDuration = seconds
    timeRemaining = seconds
    isActive = true
    isFinished = false
    didFireHaptic = false
    lastCountdownSecond = .max
    scheduleTimer()
    scheduleRestNotification(after: seconds)
    publishComplication()
    tick()
  }

  /// Nudges the end time forward/backward (iPhone ±30 buttons, Watch crown, etc.).
  func adjust(by seconds: TimeInterval) {
    guard let current = endDate, isActive else { return }
    endDate = max(current.addingTimeInterval(seconds), Date().addingTimeInterval(1))
    timeRemaining = max(0, endDate!.timeIntervalSinceNow)
    totalDuration = max(totalDuration, timeRemaining)
    scheduleRestNotification(after: timeRemaining)
    publishComplication()
  }

  func skip() {
    cancelRestNotification()
    endDate = Date().addingTimeInterval(-0.5)
    tick(isSkip: true)
  }

  /// The rest the other device is counting. It reports every second, and starting over
  /// each time would repeat the taps of the countdown.
  func follow(remaining: TimeInterval) {
    guard isActive, let endDate else {
      start(duration: remaining)
      return
    }
    let drift = remaining - endDate.timeIntervalSinceNow
    if abs(drift) > 3 {
      start(duration: remaining)
    } else if abs(drift) > 0.5 {
      adjust(by: drift)
    }
  }

  /// So close to zero that this clock finishes it, buzz included, whatever the other says.
  var isAboutToEnd: Bool {
    guard isActive, let endDate else { return false }
    return endDate.timeIntervalSinceNow <= 1.5
  }

  /// A late message about the rest that just ended here.
  func alreadyRanOut(remaining: TimeInterval) -> Bool {
    guard !isActive, let ranOutAt else { return false }
    return remaining <= 2 && Date().timeIntervalSince(ranOutAt) < 3
  }

  func reset() {
    cancelRestNotification()
    timer?.invalidate()
    timer = nil
    isActive = false
    isFinished = false
    timeRemaining = 0
    endDate = nil
    startedAt = nil
    totalDuration = 0
    didFireHaptic = false
    lastCountdownSecond = .max
    publishComplication()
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

  private func tick(isSkip: Bool = false) {
    guard let end = endDate else { return }
    let remaining = end.timeIntervalSinceNow

    if remaining <= 0 {
      timeRemaining = 0
      guard !isFinished else { return }
      isFinished = true
      isActive = false
      if !isSkip { ranOutAt = Date() }
      timer?.invalidate()
      timer = nil
      cancelRestNotification()
      publishComplication()
      if alertEnabled && !didFireHaptic {
        didFireHaptic = true
        // Long past zero, the app was asleep and the notification already said it.
        playCompletionFeedback(isStrong: !isSkip && remaining > -3)
      }
    } else {
      let displayed = Int(ceil(remaining))
      playCountdownHaptic(displayed)
      if displayed != Int(ceil(timeRemaining)) {
        // Publish once per displayed second so Watch views aren't rebuilt at 10 Hz.
        timeRemaining = remaining
      }
    }
  }

  private func publishComplication() {
    #if os(watchOS)
    RestTimerComplicationBridge.publish(
      endDate: endDate,
      duration: totalDuration,
      isActive: isActive && !isFinished
    )
    #endif
  }

  private func scheduleRestNotification(after seconds: TimeInterval) {
    cancelRestNotification()
    let notificationsOn =
      UserDefaults.standard.object(forKey: AppPreferenceKey.restNotificationsEnabled) as? Bool ?? true
    guard notificationsOn, seconds > 1 else { return }

    let content = UNMutableNotificationContent()
    content.title = "Rest over"
    content.body = "Time to lift."
    content.sound = .default

    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: max(1, seconds),
      repeats: false
    )
    let request = UNNotificationRequest(
      identifier: restNotificationId,
      content: content,
      trigger: trigger
    )
    UNUserNotificationCenter.current().add(request)
  }

  private func cancelRestNotification() {
    UNUserNotificationCenter.current()
      .removePendingNotificationRequests(withIdentifiers: [restNotificationId])
  }

  /// One tap a second over the last five.
  private func playCountdownHaptic(_ displayedSecond: Int) {
    guard displayedSecond <= RestHaptics.countdownSeconds else {
      lastCountdownSecond = .max
      return
    }
    // Only ever down: a small correction from the other device must not repeat a second.
    guard alertEnabled, displayedSecond < lastCountdownSecond else { return }
    lastCountdownSecond = displayedSecond
    RestHaptics.playCountdown(displayedSecond)
  }

  private func playCompletionFeedback(isStrong: Bool) {
    let hapticsOn = RestHaptics.isOn
    let soundOn = UserDefaults.standard.object(forKey: AppPreferenceKey.soundEnabled) as? Bool ?? true

    if hapticsOn {
      if isStrong { RestHaptics.playLift() } else { RestHaptics.playSkip() }
    }
    #if os(watchOS)
    if !hapticsOn, soundOn {
      WKInterfaceDevice.current().play(.notification)
    }
    #else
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

/// What the end of a rest feels like: a tap for each of the last five seconds, then a long,
/// strong buzz. Shared by the iPhone, the Watch and the onboarding.
enum RestHaptics {
  static let countdownSeconds = 5

  static var isOn: Bool {
    UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
  }

  #if os(watchOS)
  private static var lift: Task<Void, Never>?

  static func playCountdown(_ second: Int) {
    guard isOn, (1...countdownSeconds).contains(second) else { return }
    WKInterfaceDevice.current().play(.start)
  }

  /// "Time to lift." The strongest one the Watch has, three times.
  static func playLift() {
    guard isOn else { return }
    lift?.cancel()
    lift = Task { @MainActor in
      for pulse in 0..<3 {
        // Any closer and watchOS cuts the one before it short.
        if pulse > 0 { try? await Task.sleep(for: .seconds(0.8)) }
        guard !Task.isCancelled else { return }
        WKInterfaceDevice.current().play(.notification)
      }
    }
  }

  static func playSkip() {
    guard isOn else { return }
    WKInterfaceDevice.current().play(.success)
  }

  static func stop() {
    lift?.cancel()
    lift = nil
  }
  #else
  private static var engine: CHHapticEngine?
  private static var lift: CHHapticPatternPlayer?

  static func playCountdown(_ second: Int) {
    guard isOn, (1...countdownSeconds).contains(second) else { return }
    // Awake before zero, so the buzz is not late.
    if second == countdownSeconds { _ = try? startEngine() }
    let tap = UIImpactFeedbackGenerator(style: .heavy)
    // Harder as zero gets closer.
    tap.impactOccurred(intensity: 1 - 0.08 * CGFloat(second - 1))
  }

  /// "Time to lift." Three full-strength buzzes, the last one longer.
  static func playLift() {
    guard isOn, UIApplication.shared.applicationState != .background else { return }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
      return
    }
    do {
      let events = [(0.0, 0.3), (0.42, 0.3), (0.84, 0.7)].flatMap { start, duration in
        [
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7),
            ],
            relativeTime: start
          ),
          CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
              CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
            ],
            relativeTime: start,
            duration: duration
          ),
        ]
      }
      let player = try startEngine().makePlayer(with: CHHapticPattern(events: events, parameters: []))
      try player.start(atTime: CHHapticTimeImmediate)
      lift = player
    } catch {
      AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
  }

  static func playSkip() {
    guard isOn else { return }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
  }

  static func stop() {
    try? lift?.stop(atTime: CHHapticTimeImmediate)
    lift = nil
  }

  private static func startEngine() throws -> CHHapticEngine {
    let current: CHHapticEngine
    if let engine {
      current = engine
    } else {
      current = try CHHapticEngine()
      // Leaves the lifter's music alone.
      current.playsHapticsOnly = true
      current.isAutoShutdownEnabled = true
      engine = current
    }
    // It stops by itself when idle or in the background. Harmless when already running.
    try current.start()
    return current
  }
  #endif
}
