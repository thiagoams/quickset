import SwiftUI

// Shared between the iPhone and the Watch. Each one learns on its own: here the number is
// dragged, there it is the crown that turns it.

/// Shows, without a tutorial, that a number can be changed: it rolls halfway to the next one
/// and springs back, with a short line. Gone for good after the first change by hand.
@MainActor @Observable
final class NumberHint {
  static let shared = NumberHint()
  /// Whoever ignores it in this many workouts does not need it.
  private static let workoutLimit = 3

  private(set) var isLearned: Bool
  /// How far the number has rolled to the next one, in steps.
  private(set) var roll = 0.0
  /// What to say, while there is something to say.
  private(set) var line: String?
  @ObservationIgnored private let defaults = UserDefaults.standard

  private init() {
    isLearned = defaults.bool(forKey: AppPreferenceKey.numberHintLearned)
  }

  /// A number was changed by hand. Nothing left to teach.
  func learn() {
    if line != nil {
      line = nil
      roll = 0
    }
    guard !isLearned else { return }
    isLearned = true
    defaults.set(true, forKey: AppPreferenceKey.numberHintLearned)
  }

  /// Never writes the number: it only looks as if it moved. Cancelling puts everything back.
  func show(_ text: String, in workout: UUID, reduceMotion: Bool) async {
    guard !isLearned, counts(workout) else { return }
    await show(text, reduceMotion: reduceMotion)
  }

  /// The same, whatever was learned before. The onboarding always shows it.
  func show(_ text: String, reduceMotion: Bool) async {
    line = text
    await pause(0.7)
    if !reduceMotion, line != nil, !Task.isCancelled {
      withAnimation(.easeOut(duration: 0.38)) { roll = 0.5 }
      await pause(0.62)
      withAnimation(.spring(duration: 0.5, bounce: 0.35)) { roll = 0 }
    }
    await pause(4.5)
    line = nil
  }

  /// Counts the workout the first time, and says no once there were enough of them.
  private func counts(_ workout: UUID) -> Bool {
    var seen = defaults.stringArray(forKey: AppPreferenceKey.numberHintWorkouts) ?? []
    guard !seen.contains(workout.uuidString) else { return true }
    guard seen.count < Self.workoutLimit else { return false }
    seen.append(workout.uuidString)
    defaults.set(seen, forKey: AppPreferenceKey.numberHintWorkouts)
    return true
  }

  private func pause(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
  }
}

extension View {
  /// The next number peeks in from below while the hint rolls this one.
  func numberHintRoll(_ next: Text, travel: CGFloat, alignment: Alignment, isOn: Bool) -> some View {
    let roll = isOn ? NumberHint.shared.roll : 0
    return offset(y: -roll * travel)
      .overlay(alignment: alignment) {
        // Only while the hint is up: it hangs below the box, over the button there.
        if isOn, NumberHint.shared.line != nil {
          next
            .fixedSize()
            .offset(y: (1 - roll) * travel)
            .opacity(min(1, max(0, roll * 3)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
  }
}
