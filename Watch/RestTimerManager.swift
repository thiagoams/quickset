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
    timer?.invalidate()
    endDate = Date().addingTimeInterval(duration)
    timeRemaining = duration
    isActive = true
    isFinished = false
    didFireHaptic = false
    scheduleTimer()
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

  var formattedTime: String {
    let total = Int(ceil(timeRemaining))
    return String(format: "%d:%02d", total / 60, total % 60)
  }

  var watchFormattedTime: String {
    let total = Int(ceil(timeRemaining))
    if total >= 60 {
      return String(format: "%d:%02d", total / 60, total % 60)
    }
    return String(format: "%02d", total)
  }
}
