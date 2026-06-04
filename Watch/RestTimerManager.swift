import Foundation
import WatchKit

@Observable
class RestTimerManager {
  var timeRemaining: TimeInterval = 0
  var isActive: Bool = false
  var isFinished: Bool = false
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
        WKInterfaceDevice.current().play(.notification)
      }
    } else {
      timeRemaining = remaining
    }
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

  var watchFormattedTime: String {
    let total = displaySeconds
    if total >= 60 {
      return String(format: "%d:%02d", total / 60, total % 60)
    }
    return String(format: "%02d", total)
  }

  var restRemainingForSync: TimeInterval? {
    guard isActive, let end = endDate else { return nil }
    let r = end.timeIntervalSinceNow
    return r > 0 ? r : nil
  }
}
