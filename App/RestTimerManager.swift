import Foundation
import UIKit

@Observable
class RestTimerManager {
  var timeRemaining: TimeInterval = 0
  var isActive: Bool = false
  var isFinished: Bool = false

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
      if !didFireHaptic {
        didFireHaptic = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
      }
    } else {
      timeRemaining = remaining
    }
  }

  var formattedTime: String {
    guard timeRemaining.isFinite, timeRemaining >= 0 else { return "0:00" }
    let capped = min(ceil(timeRemaining), Double(24 * 3600))
    let total = capped <= Double(Int.max) ? Int(capped) : 24 * 3600
    let mins = total / 60
    let secs = total % 60
    return String(format: "%d:%02d", mins, secs)
  }

  /// Remaining rest duration for WatchConnectivity sync (receiver uses local clock).
  var restRemainingForSync: TimeInterval? {
    guard isActive, let end = endDate else { return nil }
    let r = end.timeIntervalSinceNow
    return r > 0 ? r : nil
  }
}
