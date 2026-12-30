import SwiftUI

/// Bensinho's pose and line for one rest. A new `id` plays it again.
struct WatchRestCheer: Equatable {
  var id = 0
  var pose = CharacterArt.rest
  var line = CharacterSpeechLine.logSet
  var startedAt = Date.distantPast

  /// How long he celebrates before he starts to recover too.
  static let duration: TimeInterval = 2.6

  static func next(after last: WatchRestCheer) -> WatchRestCheer {
    WatchRestCheer(id: last.id + 1, pose: CharacterArt.nextRestPose(), line: CharacterSpeechLine.nextLogSetLine(), startedAt: Date())
  }

  /// Nothing once he is done, so coming back to this page does not play it again.
  var remaining: TimeInterval { Self.duration - Date().timeIntervalSince(startedAt) }
}

/// Resting, with the next set always in sight. The screen takes the color of the heart
/// rate zone. Counts down, or follows the heart when Intelligent Rest is on.
struct WatchRestPage: View {
  enum Reading {
    /// Seconds left.
    case countdown(Int)
    case heart(IntelligentRestRound)
  }

  let reading: Reading
  let cheer: WatchRestCheer
  /// Exercise of the set that was just logged.
  let exercise: ExerciseTemplate?
  let next: ExerciseTemplate?
  let log: WatchWorkoutLog
  let isFront: Bool
  var onEndRest: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var isCheering = false
  @State private var showsIntro = false
  /// The tap that logged the set must not also skip the rest it started.
  @State private var openedAt = Date()
  @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 54

  private var zone: HeartRateZone? { hkManager.heartRateZone }
  private var ink: Color { zone?.usesDarkForeground == true ? .black : .white }

  private var round: IntelligentRestRound? {
    if case let .heart(round) = reading { return round }
    return nil
  }

  var body: some View {
    content
      .watchPage()
      .foregroundStyle(ink)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        (zone?.restColor ?? .brand)
          .ignoresSafeArea()
          .animation(.easeInOut(duration: 0.4), value: zone)
      }
      // Bigger text would push the button off a screen that cannot scroll.
      .dynamicTypeSize(...DynamicTypeSize.xLarge)
      .task(id: cheer.id) {
        let remaining = cheer.remaining
        guard remaining > 0, characterEnabled else { return }
        isCheering = true
        try? await Task.sleep(for: .seconds(remaining))
        isCheering = false
      }
      .task(id: round?.id) {
        guard let remaining = round?.introRemaining(), remaining > 0 else { return }
        showsIntro = true
        try? await Task.sleep(for: .seconds(remaining))
        showsIntro = false
      }
  }

  @ViewBuilder
  private var content: some View {
    if round?.stage == .done {
      liftPage
    } else if showsIntro {
      introPage
    } else {
      restingPage
    }
  }

  // MARK: Resting

  private var restingPage: some View {
    GeometryReader { geo in
      VStack(alignment: .leading, spacing: 0) {
        if let exercise {
          WatchSetSquares(
            count: exercise.targetSets,
            completed: log.completed(exercise),
            width: geo.size.width - 28,
            lightsNext: false,
            warmups: log.warmupSets(exercise)
          )
          .padding(.leading, 3)
        }

        HStack(spacing: 0) {
          // The 40 mm: smaller, or the button ends up under the page dots.
          number(size: geo.size.height < 165 ? numberSize * 0.8 : numberSize)
          Spacer(minLength: 2)
          if characterEnabled {
            // Whatever the texts and the button leave him.
            character(height: min(72, max(36, geo.size.height - 114)))
          }
        }
        .padding(.leading, 3)
        .frame(maxHeight: .infinity)

        nextSet(.leading)
          .padding(.leading, 4)

        Spacer(minLength: 4)

        actionButton(round == nil ? "Skip rest" : "Go now", clock: round?.clock)
      }
      .padding(.horizontal, 7)
    }
  }

  @ViewBuilder
  private func number(size: CGFloat) -> some View {
    switch reading {
    case .countdown(let seconds):
      bigNumber("\(seconds)", size: size)
        .contentTransition(.numericText(countsDown: true))
        .animation(reduceMotion ? nil : .linear(duration: 0.15), value: seconds)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest")
        .accessibilityValue("\(seconds) seconds")
    case .heart:
      let bpm = hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
      HStack(alignment: .top, spacing: 2) {
        bigNumber(bpm, size: size)
          .contentTransition(.numericText())
          .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: bpm)
        BeatingHeart(bpm: hkManager.heartRate, size: 15)
          .padding(.top, 8)
      }
      .debugHeartRateZoneControl(hkManager)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Heart rate")
      .accessibilityValue(bpm)
    }
  }

  private func bigNumber(_ text: String, size: CGFloat) -> some View {
    Text(text)
      .font(.system(size: size, weight: .black, design: .rounded))
      .monospacedDigit()
      .tracking(-2)
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      // The digits alone, without the empty line above and below them.
      .fixedSize(horizontal: false, vertical: true)
      .frame(height: size * 0.86)
  }

  private func character(height: CGFloat) -> some View {
    let art = isCheering ? cheer.pose : CharacterArt.resting
    return CharacterGIFArt(name: art, fit: true)
      .id(art)
      .frame(width: height * 0.92, height: height)
      .overlay(alignment: .topTrailing) {
        if isCheering {
          Text(cheer.line)
            .qsFont(12, weight: .black)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.white, in: Capsule())
            .frame(width: 90, alignment: .trailing)
            // Beside the squares, over his head.
            .offset(x: 3, y: -24)
            .transition(.scale(scale: 0.4, anchor: .bottomTrailing).combined(with: .opacity))
        }
      }
      .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.6), value: isCheering)
      .accessibilityHidden(true)
  }

  /// "NEXT · SET 2 OF 3" over "10 × 45 kg". Another exercise says its name instead.
  @ViewBuilder
  private func nextSet(_ alignment: HorizontalAlignment) -> some View {
    if let next {
      VStack(alignment: alignment, spacing: 0) {
        Text(nextTitle(next))
          .qsFont(12, weight: .heavy)
          .textCase(.uppercase)
          .lineLimit(1)
        Text(log.nextTarget(next).watchLabel)
          .qsFont(17, weight: .black)
          .lineLimit(1)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func nextTitle(_ next: ExerciseTemplate) -> String {
    guard next.id == exercise?.id else { return "Next · \(next.name)" }
    if log.nextWarmup(next) != nil { return "Next · warmup" }
    return "Next · set \(log.completed(next) + 1) of \(next.targetSets)"
  }

  /// `clock` is the time since Log Set: a reference, not a target.
  private func actionButton(_ title: String, clock: ClosedRange<Date>? = nil) -> some View {
    QSGlassButton(
      title: title,
      tint: .white,
      ink: zone?.onWhiteFill ?? .black,
      controlSize: .regular,
      clock: clock
    ) {
      guard Date().timeIntervalSince(openedAt) > 0.7 else { return }
      onEndRest()
    }
    .doubleTapAction(isFront)
  }

  // MARK: Intelligent Rest

  private var introPage: some View {
    VStack(spacing: 10) {
      BeatingHeart(bpm: hkManager.heartRate, size: 46)
      Text("RESTING\nACTIVATED")
        .qsFont(24, weight: .black)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
    }
    .accessibilityElement(children: .combine)
  }

  private var liftPage: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)

      Text("TIME'S UP")
        .qsFont(13, weight: .heavy)

      Text("TIME TO LIFT")
        .qsFont(30, weight: .black)
        .lineLimit(1)
        .minimumScaleFactor(0.6)

      nextSet(.center)
        .padding(.top, 6)

      Spacer(minLength: 4)

      actionButton("Go lift")
    }
    .padding(.horizontal, 7)
  }
}
