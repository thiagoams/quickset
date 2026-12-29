import SwiftUI

/// Log Set and the rest countdown that live inside each exercise card.
struct WorkoutInlineExerciseAction: View {
  enum Mode {
    case logSet(enabled: Bool)
    case rest(timer: RestTimerManager, caption: String)
  }

  let mode: Mode
  let action: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static func restCaption(avoiding last: String?) -> String {
    let phrases = RestTimerCopy.eggs + ["PRETEND TO BE ALIVE FOR"]
    return phrases.filter { $0 != last }.randomElement() ?? RestTimerCopy.plain
  }

  var body: some View {
    switch mode {
    case let .logSet(enabled):
      Button(action: action) {
        Label("Log Set", systemImage: "play.fill")
          .qsFont(15, weight: .bold)
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(FocusedWorkoutChrome.liftGreen, in: .capsule)
          .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .disabled(!enabled)
      .opacity(enabled ? 1 : 0.45)
    case let .rest(timer, caption):
      let time = timer.formattedTime
      let finished = timer.isFinished
      Button(action: action) {
        HStack(spacing: 10) {
          Label {
            Text(finished ? "Go lift" : Self.sentenceCase(caption))
          } icon: {
            Image(systemName: finished ? "checkmark" : "forward.fill")
          }
          .qsFont(15, weight: .bold)
          .lineLimit(1)
          .minimumScaleFactor(0.65)
          .foregroundStyle(Color.brand)
          .padding(.horizontal, 10)
          .frame(maxWidth: .infinity, minHeight: 40)
          .background(.white, in: .capsule)

          Text(time)
            .qsNumberFont(24, weight: .black)
            .monospacedDigit()
            .lineLimit(1)
            .contentTransition(.numericText(countsDown: true))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: time)
            .foregroundStyle(.white)
            .padding(.trailing, 10)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color.brand, in: .capsule)
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(finished ? "Go lift" : "Skip rest")
      .accessibilityValue(finished ? "" : time)
    }
  }

  static func sentenceCase(_ text: String) -> String {
    text.prefix(1).uppercased() + text.dropFirst().lowercased()
  }
}

/// Intelligent Rest inside the exercise card. The heart and the zone color say how it is
/// going and the clock counts up where the countdown would be. The Watch ends the rest.
struct WorkoutInlineRecovery: View {
  let round: IntelligentRestRound
  let bpm: Double?
  let zone: HeartRateZone?
  let onGoNow: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var showsIntro = false

  private var fill: Color { zone?.restColor ?? .brand }
  private var ink: Color { zone?.usesDarkForeground == true ? .black : .white }

  private var bpmText: String {
    guard let bpm, bpm.isFinite, bpm > 0 else { return "--" }
    return "\(Int(min(bpm, 300).rounded()))"
  }

  var body: some View {
    Group {
      if round.stage == .done {
        banner("TIME TO LIFT", systemImage: "checkmark")
      } else if showsIntro {
        banner("RESTING ACTIVATED", systemImage: "heart.fill")
      } else {
        recovering
      }
    }
    .frame(maxWidth: .infinity, minHeight: 50)
    .background(fill, in: .capsule)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: zone)
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: showsIntro)
    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: round.stage)
    .task(id: round.id) {
      let remaining = round.introRemaining()
      guard remaining > 0 else { return }
      showsIntro = true
      try? await Task.sleep(for: .seconds(remaining))
      showsIntro = false
    }
  }

  private func banner(_ text: String, systemImage: String) -> some View {
    Label(text, systemImage: systemImage)
      .qsFont(16, weight: .black)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(ink)
      .padding(.horizontal, 16)
  }

  private var recovering: some View {
    HStack(spacing: 10) {
      Button(action: onGoNow) {
        Label("Go now", systemImage: "forward.fill")
          .qsFont(15, weight: .bold)
          .lineLimit(1)
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity, minHeight: 40)
          .background(.white, in: .capsule)
          .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .accessibilityHint("Ends the rest without waiting for your heart to recover")

      HStack(spacing: 5) {
        BeatingHeart(bpm: bpm, size: 14)
        Text(bpmText)
          .qsNumberFont(17, weight: .black)
          .monospacedDigit()
          .contentTransition(.numericText())
          .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: bpmText)
        if let zone {
          Text(zone.shortLabel)
            .qsFont(13, weight: .heavy)
        }
      }
      .lineLimit(1)
      .fixedSize()
      .foregroundStyle(ink)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Recovering")
      .accessibilityValue("\(bpmText) beats per minute, \(zone?.title ?? "zone unknown")")

      let clock = Text(timerInterval: round.clock, countsDown: false)
      clock
        .qsNumberFont(24, weight: .black)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(ink)
        .padding(.trailing, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time since your set")
        .accessibilityValue(clock)
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 5)
  }
}
