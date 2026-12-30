import SwiftUI
import UIKit

enum FocusedWorkoutChrome {
  static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
  static let sessionBackground = Color(red: 16 / 255, green: 17 / 255, blue: 22 / 255)
  static let sessionCellFill = Color(red: 29 / 255, green: 30 / 255, blue: 34 / 255)
  /// Metric field on the exercise card. Lighter than `sessionCellFill` so the rounded well stays visible.
  static let sessionFieldFill = Color(red: 42 / 255, green: 42 / 255, blue: 45 / 255)
  static let sessionMint = Color(red: 112 / 255, green: 250 / 255, blue: 167 / 255)
  /// Workout lift chrome — Figma #00FFA1.
  static let liftGreen = Color(red: 0, green: 1, blue: 161 / 255)
  static let hpFill = Color.brandYellow
  static let hpBarInset: CGFloat = 3
  static let hpBarWidth: CGFloat = 24
  /// Swap this when stage backgrounds become dynamic.
  static let stageBackground = "SessionRingBackground"
  /// Figma hero art (~487pt) plus a little so the exercise title sits on the smoke.
  static let stageArtHeight: CGFloat = 520
  static let characterMinHeight: CGFloat = 240
  static let characterMaxHeight: CGFloat = 300
  static let characterArtWidth: CGFloat = 220
  static let dockHeight: CGFloat = 232
  static let heroHeight: CGFloat = 340
  static let pagerSpring = Animation.spring(response: 0.42, dampingFraction: 0.88)

  static var homeIndicatorHeight: CGFloat {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
      ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
      ?? scenes.first?.windows.first
    return window?.safeAreaInsets.bottom ?? 0
  }

  static var dockShape: UnevenRoundedRectangle {
    UnevenRoundedRectangle(
      topLeadingRadius: 24,
      bottomLeadingRadius: 0,
      bottomTrailingRadius: 0,
      topTrailingRadius: 24,
      style: .continuous
    )
  }

  /// Onboarding uses a larger timer in its guided demo.
  static let restTimerExpandedSize: CGFloat = 98
  static let restSheetStackGap: CGFloat = 6
  static let restSheetBottomInset: CGFloat = 16
  static let restCollapsedButtonHeight: CGFloat = 56
  static let restCollapsedHorizontalPad: CGFloat = 16
  static let restSheetSpring = Animation.spring(response: 0.34, dampingFraction: 0.86)
  static let restSkipSnap = Animation.snappy(duration: 0.16, extraBounce: 0)
}

struct LogSetButtonFrameKey: PreferenceKey {
  static var defaultValue: CGRect = .zero
  static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
    let next = nextValue()
    if next != .zero { value = next }
  }
}

private extension View {
  @ViewBuilder
  func clipShapeIf<S: Shape>(_ shape: S, enabled: Bool) -> some View {
    if enabled {
      clipShape(shape)
    } else {
      self
    }
  }
}

/// Rest overlay: expanded card morphs into the floating Skip Rest capsule.
struct SessionRestSheet: View {
  @Bindable var timer: RestTimerManager
  /// Set while Intelligent Rest follows the heart: BPM and zone replace the countdown.
  var round: IntelligentRestRound?
  var restEpoch: UInt64 = 0
  var zone: HeartRateZone?
  var hasWatch: Bool = true
  var bottomBleed: CGFloat = 0
  /// Both versions of Skip Rest share Log Set's vertical center.
  var buttonCenterFromBottom: CGFloat?
  var expansionRequest = 0
  var caption: String = RestTimerCopy.plain
  var onSkipRest: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var expand: CGFloat = 1
  @State private var dragOrigin: CGFloat = 1
  @State private var collapsingAway = false
  @ScaledMetric(relativeTo: .largeTitle) private var restTimerExpandedSize: CGFloat = 52
  @ScaledMetric(relativeTo: .title) private var restTimerCollapsedSize: CGFloat = 28
  @ScaledMetric(relativeTo: .caption) private var restCaptionHeight: CGFloat = 18
  @ScaledMetric(relativeTo: .headline) private var restSkipHeight: CGFloat = 56

  private var restLabel: String {
    if round != nil { return hkManager.heartRate.map { "\(Int(min($0, 300).rounded()))" } ?? "--" }
    return timer.isFinished ? "0:00" : timer.formattedTime
  }

  private var restCaption: String {
    guard round != nil else { return caption }
    return ["RECOVERING", resolvedZone?.title].compactMap(\.self).joined(separator: " · ")
  }

  /// Following the heart, the time since Log Set goes along.
  private var captionText: Text {
    guard let round else { return Text(restCaption) }
    return Text("\(restCaption) · \(Text(timerInterval: round.clock, countsDown: false).monospacedDigit())")
  }

  private var progress: CGFloat { min(1, max(0, expand)) }

  private var resolvedZone: HeartRateZone? { hkManager.heartRateZone ?? zone }
  private var fill: Color { resolvedZone?.restColor ?? .brand }
  private var ink: Color { resolvedZone?.usesDarkForeground == true ? .black : .white }
  private var onWhite: Color { resolvedZone?.usesDarkForeground == true ? .black : fill }

  var body: some View {
    let progress = self.progress
    let home = max(bottomBleed, FocusedWorkoutChrome.homeIndicatorHeight)
    let pill = restSkipHeight + 12
    let centerFromBottom = max(
      pill / 2,
      buttonCenterFromBottom ?? (home + FocusedWorkoutChrome.restSheetBottomInset + restSkipHeight / 2)
    )
    let collapsedPad = centerFromBottom - pill / 2
    let expandedHeight = centerFromBottom + restSkipHeight / 2 + restTimerExpandedSize + restCaptionHeight + 44
    let height = pill + (expandedHeight - pill) * progress
    let hPad = FocusedWorkoutChrome.restCollapsedHorizontalPad * (1 - progress)
    let bPad = collapsedPad * (1 - progress)
    let rTop: CGFloat = 24 + 10 * (1 - progress)
    let rBottom: CGFloat = 34 * (1 - progress)
    let shape = UnevenRoundedRectangle(
      topLeadingRadius: rTop,
      bottomLeadingRadius: rBottom,
      bottomTrailingRadius: rBottom,
      topTrailingRadius: rTop,
      style: .continuous
    )

    ZStack(alignment: .top) {
      grabber
        .opacity(progress)
        .allowsHitTesting(false)

      GeometryReader { geo in
        let w = geo.size.width
        let h = geo.size.height
        let insetX = 6 + 24 * progress
        let timerSlot = min(112, w * 0.32)
        let skipH = restSkipHeight
        let skipW = max(128, w - insetX * 2 - timerSlot * (1 - progress))
        let fly = collapsingAway ? 1.0 : 0.0
        let timerSize =
          restTimerCollapsedSize
          + (restTimerExpandedSize - restTimerCollapsedSize) * progress
        let captionH = restCaptionHeight
        let stackGap = FocusedWorkoutChrome.restSheetStackGap * progress

        let skipX = insetX + skipW / 2 - w * 0.72 * fly
        let skipY = h - centerFromBottom + bPad
        let timerX = w / 2 * progress + (w - insetX - timerSlot / 2) * (1 - progress) + w * 0.58 * fly
        let timerExpandedY = skipY - skipH / 2 - stackGap - timerSize / 2
        let timerY = timerExpandedY * progress + (h / 2) * (1 - progress)
        let captionY = timerY - timerSize / 2 - stackGap - captionH / 2

        skipControl
          .frame(width: skipW * (1 - 0.28 * fly), height: skipH)
          .position(x: skipX, y: skipY)

        HStack(spacing: timerSize * 0.16) {
          if round != nil {
            BeatingHeart(bpm: hkManager.heartRate, size: timerSize * 0.6)
          }
          Text(restLabel)
            .font(.system(size: timerSize, weight: .black, design: .rounded))
            .fontWidth(.compressed)
            .monospacedDigit()
            .contentTransition(.numericText(countsDown: true))
            .minimumScaleFactor(0.7)
            .lineLimit(1)
        }
          .foregroundStyle(ink)
          .frame(height: timerSize)
          .padding(.horizontal, 8)
          .contentShape(Rectangle())
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(round == nil ? "Rest time remaining" : "Heart rate, recovering")
          .accessibilityValue(restLabel)
          .debugHeartRateZoneControl(hkManager)
          .position(x: timerX, y: timerY)

        captionText
          .qsFont(14, weight: .black)
          .tracking(restCaption == RestTimerCopy.plain ? 0.8 : 0.2)
          .foregroundStyle(ink)
          .lineLimit(1)
          .minimumScaleFactor(0.55)
          .textCase(.uppercase)
          .opacity(progress)
          .accessibilityHidden(progress < 0.5)
          .frame(width: w - 32, height: captionH)
          .position(x: w / 2, y: captionY)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, alignment: .top)
    .frame(height: height, alignment: .top)
    .background(fill, in: shape)
    .clipShapeIf(shape, enabled: !collapsingAway)
    .shadow(color: .black.opacity(0.22 + 0.16 * progress), radius: 8 + 12 * progress, y: -2)
    .contentShape(shape)
    .padding(.horizontal, hPad)
    .padding(.bottom, bPad)
    .gesture(dragGesture(travel: expandedHeight - pill - collapsedPad))
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: Text(progress < 0.5 ? "Expand rest timer" : "Minimize rest timer")) {
      setExpanded(progress < 0.5)
    }
    .animation(reduceMotion ? nil : FocusedWorkoutChrome.restSheetSpring, value: expand)
    .animation(.easeInOut(duration: 0.28), value: fill)
    .onChange(of: restEpoch, initial: true) { _, _ in
      setExpanded(true)
      collapsingAway = false
    }
    .onChange(of: expansionRequest) { setExpanded(true) }
  }

  private func setExpanded(_ expanded: Bool) {
    let target: CGFloat = expanded ? 1 : 0
    expand = target
    dragOrigin = target
  }

  private func handleSkip() {
    guard !collapsingAway else { return }
    if progress < 0.5, !reduceMotion {
      withAnimation(FocusedWorkoutChrome.restSkipSnap) {
        collapsingAway = true
      }
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(150))
        onSkipRest()
      }
    } else {
      onSkipRest()
    }
  }

  private var skipControl: some View {
    Button(action: handleSkip) {
      HStack(spacing: 8) {
        Image(systemName: "forward.fill")
          .qsFont(16, weight: .bold)
        Text(round == nil ? "Skip Rest" : "Go now")
          .qsFont(16, weight: .bold)
      }
      .foregroundStyle(onWhite)
      .frame(maxWidth: .infinity)
      .frame(maxHeight: .infinity)
      .background(.white, in: .capsule)
    }
    .buttonStyle(.plain)
  }

  private var grabber: some View {
    Capsule()
      .fill(Color.white.opacity(0.55))
      .frame(width: 36, height: 5)
      .padding(.top, 8)
      .padding(.bottom, 6)
      .frame(maxWidth: .infinity)
  }

  private func dragGesture(travel: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 8, coordinateSpace: .global)
      .onChanged { value in
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
          let next = dragOrigin - value.translation.height / max(travel, 1)
          expand = min(1.08, max(-0.04, next))
        }
      }
      .onEnded { value in
        let projected = expand - value.predictedEndTranslation.height / max(travel, 1)
        setExpanded(projected >= 0.45)
      }
  }

}

/// Horizontal exercise pages — swipe or drive `index` with the chevrons.
struct FocusedExercisePager<Page: View>: View {
  let count: Int
  @Binding var index: Int
  @ViewBuilder var page: (Int) -> Page

  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(spacing: 0) {
        ForEach(0..<count, id: \.self) { i in
          page(i)
            .containerRelativeFrame(.horizontal, alignment: .top)
            .id(i)
        }
      }
      .scrollTargetLayout()
    }
    .scrollIndicators(.hidden)
    .scrollTargetBehavior(.viewAligned)
    .scrollBounceBehavior(.basedOnSize)
    .scrollPosition(id: Binding(
      get: { index },
      set: { if let next = $0 { index = next } }
    ))
  }
}

struct SessionBlockHeightKey: PreferenceKey {
  static var defaultValue: [String: CGFloat] = [:]
  static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
    value.merge(nextValue(), uniquingKeysWith: { max($0, $1) })
  }
}

extension View {
  func measureSessionBlock(_ id: String) -> some View {
    background {
      GeometryReader { proxy in
        Color.clear.preference(key: SessionBlockHeightKey.self, value: [id: proxy.size.height])
      }
    }
  }
}

/// The system indicator fades during inactivity; the workout keeps its thumb visible.
struct WorkoutScrollIndicator: ViewModifier {
  let visibleHeight: CGFloat
  @State private var metrics = Metrics()

  private struct Metrics: Equatable {
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var bottomInset: CGFloat = 0
  }

  func body(content: Content) -> some View {
    content
      .scrollIndicators(.hidden)
      .onScrollGeometryChange(for: Metrics.self) { scroll in
        Metrics(
          offset: scroll.contentOffset.y + scroll.contentInsets.top,
          contentHeight: scroll.contentSize.height,
          bottomInset: scroll.contentInsets.bottom
        )
      } action: { _, newValue in
        metrics = newValue
      }
      .overlay(alignment: .trailing) {
        if visibleHeight > 0, metrics.contentHeight > visibleHeight + 1 {
          GeometryReader { geo in
            let track = max(0, geo.size.height)
            let thumb = min(track, max(36, track * visibleHeight / metrics.contentHeight))
            let range = metrics.contentHeight - visibleHeight
            let progress = min(1, max(0, metrics.offset / range))
            Capsule()
              .fill(.white.opacity(0.27))
              .frame(height: thumb)
              .offset(y: (track - thumb) * progress)
          }
          .frame(width: 4)
          .padding(.trailing, 4)
          .padding(.top, 12)
          .padding(.bottom, metrics.bottomInset + 8)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
  }
}

struct FocusedWorkoutDock<Character: View>: View {
  var elapsed: String
  var bpm: String
  var kcal: String
  var isResting: Bool
  var isExerciseComplete: Bool
  var restLabel: String
  /// Bumps each time a rest actually starts so Easter-egg copy can reroll.
  var restEpoch: UInt64 = 0
  var canLog: Bool
  var showsCharacter: Bool
  var hasWatch: Bool = true
  var zone: HeartRateZone?
  var bottomBleed: CGFloat = 0
  var onLogSet: () -> Void
  var onSkipRest: () -> Void
  var onAdvance: () -> Void
  @EnvironmentObject private var hkManager: HealthKitManager
  /// A faked zone is local, so the BPM stays visible (and tappable) without a Watch.
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var fakeHeartZones = false
  @State private var restCaption = RestTimerCopy.plain
  @State private var restCopyCount = 0
  @State private var nextEggAt = Int.random(in: 2...3)
  @State private var lastEgg: String?
  @State private var rolledEpoch: UInt64 = 0
  @ViewBuilder let character: Character

  private var fill: Color { hasWatch ? (zone?.restColor ?? .brand) : .brand }
  private var ink: Color { zone?.usesDarkForeground == true ? .black : .white }
  private var onWhite: Color { zone?.onWhiteFill ?? .brand }

  private var showsLiftPrompt: Bool {
    showsCharacter && !isResting && !isExerciseComplete
  }

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      dockBackground

      character

      HStack(alignment: .top, spacing: 0) {
        if showsCharacter {
          Color.clear
            .frame(width: CharacterFloatingBubble.width + 8)
        }

        VStack(spacing: 8) {
          statsRow

          ZStack {
            if isResting {
              restCopy
            } else if showsLiftPrompt {
              FocusedLiftSpeechBubble()
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)

          actionButton
        }
        .frame(maxWidth: .infinity)
      }
      .padding(.leading, 12)
      .padding(.trailing, 20)
      .padding(.top, 24)
      .padding(.bottom, 16 + bottomBleed)
    }
    .frame(height: FocusedWorkoutChrome.dockHeight + bottomBleed, alignment: .top)
    .frame(maxWidth: .infinity)
    .animation(.spring(response: 0.42, dampingFraction: 0.82), value: isResting)
    .animation(.easeInOut(duration: 0.28), value: isExerciseComplete)
    .animation(.easeInOut(duration: 0.35), value: fill)
    .onChange(of: restEpoch, initial: true) { _, epoch in
      rollRestCaption(epoch: epoch)
    }
  }

  @ViewBuilder
  private var dockBackground: some View {
    let shape = FocusedWorkoutChrome.dockShape
    ZStack {
      shape
        .fill(.clear)
        .glassEffect(.regular, in: shape)
      if isResting {
        shape
          .fill(fill)
          .transition(.opacity)
      }
    }
  }

  @ViewBuilder
  private var actionButton: some View {
    if isResting {
      QSGlassButton(
        title: "Skip Rest",
        systemImage: "forward.fill",
        tint: .white,
        ink: onWhite
      ) {
        onSkipRest()
      }
    } else if isExerciseComplete {
      QSGlassButton(
        title: "DONE!",
        systemImage: "checkmark",
        tint: fill,
        ink: .white
      ) {
        onAdvance()
      }
    } else {
      QSGlassButton(
        title: "Log Set",
        systemImage: "play.fill",
        tint: .white,
        ink: canLog ? Color.brand : Color.brand.opacity(0.35)
      ) {
        onLogSet()
      }
      .disabled(!canLog)
    }
  }

  private var restCopy: some View {
    VStack(spacing: 2) {
      Text(restCaption)
        .qsFont(14, weight: .black)
        .tracking(restCaption == RestTimerCopy.plain ? 0.6 : 0.2)
        .foregroundStyle(ink)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .frame(maxWidth: .infinity)
      Text(restLabel)
        .qsNumberFont(56, weight: .black)
        .monospacedDigit()
        .contentTransition(.numericText(countsDown: true))
        .foregroundStyle(ink)
        .minimumScaleFactor(0.7)
        .lineLimit(1)
    }
    .textCase(.uppercase)
    .transition(.opacity)
    .debugHeartRateZoneControl(hkManager)
  }

  private func rollRestCaption(epoch: UInt64) {
    guard isResting, epoch > 0, epoch != rolledEpoch else { return }
    rolledEpoch = epoch
    restCopyCount += 1
    if restCopyCount < nextEggAt {
      restCaption = RestTimerCopy.plain
      return
    }
    restCaption = RestTimerCopy.egg(avoiding: lastEgg)
    lastEgg = restCaption
    nextEggAt = restCopyCount + Int.random(in: 2...3)
  }

  private var statsRow: some View {
    HStack(spacing: 10) {
      dockStat("TIME", value: elapsed)
      dockDivider
      dockStat("BPM", value: bpm, heart: true, missingWatch: !hasWatch && !fakeHeartZones)
        .debugHeartRateZoneControl(hkManager)
      dockDivider
      dockStat("KCAL", value: kcal, missingWatch: !hasWatch)
    }
    .foregroundStyle(isResting ? ink : .white)
  }

  private var dockDivider: some View {
    Rectangle()
      .fill((isResting ? ink : Color.white).opacity(0.28))
      .frame(width: 1, height: 20)
  }

  private func dockStat(
    _ label: String,
    value: String,
    heart: Bool = false,
    missingWatch: Bool = false
  ) -> some View {
    VStack(spacing: 4) {
      Text(label)
        .qsFont(12, weight: .heavy)
        .tracking(1)
      HStack(spacing: 3) {
        if heart {
          Image(systemName: "heart.fill")
            .qsFont(13, weight: .bold)
            .foregroundStyle(missingWatch ? Color.red : (isResting ? ink : .white))
        }
        if missingWatch {
          Image(systemName: "applewatch.slash")
            .qsFont(18, weight: .semibold)
        } else {
          Text(value)
            .qsNumberFont(18, weight: .heavy)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
    }
    .textCase(.uppercase)
    .frame(maxWidth: .infinity)
  }
}

struct FocusedDockCapsuleButton: View {
  var title: String
  var systemImage: String
  var tint: Color
  var fill: Color = .white
  var height: CGFloat = 56
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: systemImage)
          .qsFont(16, weight: .bold)
        Text(title)
          .qsFont(16, weight: .bold)
      }
      .foregroundStyle(tint)
      .frame(width: 158, height: height)
      .background {
        Capsule()
          .fill(fill)
          .overlay {
            Capsule()
              .strokeBorder(Color.black.opacity(0.25), lineWidth: 4)
              .mask {
                LinearGradient(
                  stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.52),
                    .init(color: .black, location: 0.78),
                    .init(color: .black, location: 1)
                  ],
                  startPoint: .top,
                  endPoint: .bottom
                )
              }
          }
      }
    }
    .buttonStyle(.plain)
  }
}

/// Figma idle cheer: fully-rounded pill + a long triangle aimed at the character.
struct FocusedLiftSpeechBubble: View {
  private let fill = Color(red: 248 / 255, green: 249 / 255, blue: 254 / 255)
  private let ink = Color(red: 31 / 255, green: 32 / 255, blue: 36 / 255)
  private let tailSize = CGSize(width: 89, height: 63)

  @State private var appeared = false

  var body: some View {
    Text(CharacterSpeechLine.liftPrompt)
      .qsFont(14, weight: .bold, design: .rounded)
      .foregroundStyle(ink)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(fill, in: Capsule())
      .overlay(alignment: .leading) {
        FocusedLiftBubbleTail()
          .fill(fill)
          .frame(width: tailSize.width, height: tailSize.height)
          .offset(x: -tailSize.width + 8, y: -(tailSize.height / 2) + 6)
      }
      .scaleEffect(appeared ? 1 : 0.18, anchor: UnitPoint(x: 0, y: 0.55))
      .opacity(appeared ? 1 : 0)
      .offset(x: appeared ? 0 : -12, y: appeared ? 0 : 8)
      .allowsHitTesting(false)
      .task {
        appeared = false
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(.spring(response: 0.46, dampingFraction: 0.62)) {
          appeared = true
        }
      }
      .accessibilityLabel(CharacterSpeechLine.liftPrompt)
  }
}

private struct FocusedLiftBubbleTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 20))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}

/// Routine title centered between the navigation and finish actions.
struct FocusedWorkoutTopChrome: View {
  var title: String
  var showsEndSession: Bool
  var onBack: (() -> Void)? = nil
  var backEnabled = true
  var iconOnlyBack = false
  var onEndSession: () -> Void

  var body: some View {
    HStack {
      Group {
        if let onBack {
          if iconOnlyBack {
            Button(action: onBack) {
              Label("Back", systemImage: "chevron.backward")
                .labelStyle(.iconOnly)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tint(.white)
            .contentShape(.circle)
            .disabled(!backEnabled)
          } else {
            Button("Back", systemImage: "chevron.backward", action: onBack)
              .font(.subheadline.weight(.semibold))
              .buttonStyle(.glass)
              .buttonBorderShape(.capsule)
              .tint(.white)
              .disabled(!backEnabled)
          }
        } else {
          Color.clear
            .frame(height: 1)
        }
      }
      .frame(width: 84, alignment: .leading)

      Text(title)
        .font(.body.weight(.medium))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
      if showsEndSession {
        Button("Finish", role: .destructive) {
          onEndSession()
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(.red)
        .frame(width: 84, alignment: .trailing)
      } else {
        Color.clear.frame(width: 84, height: 1)
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, 4)
    .padding(.bottom, 8)
    .frame(maxWidth: .infinity)
    .allowsHitTesting(true)
  }
}

/// Now Playing stage: a blurred copy fills the backdrop (ambient color), the
/// sharp art sits on top and masks away over the bottom third into that blur,
/// then the blur eases into the real screen color. Does not affect layout.
struct SessionStageBackdrop: View {
  var imageName: String = FocusedWorkoutChrome.stageBackground

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      ZStack {
        stageImage(size: size)
          .scaleEffect(1.25)
          .blur(radius: 70)

        stageImage(size: size)
          .mask {
            LinearGradient(
              stops: [
                .init(color: .white, location: 0),
                .init(color: .white, location: 0.58),
                .init(color: .white.opacity(0.55), location: 0.74),
                .init(color: .white.opacity(0.15), location: 0.88),
                .init(color: .clear, location: 1)
              ],
              startPoint: .top,
              endPoint: .bottom
            )
          }

        VStack(spacing: 0) {
          Spacer(minLength: 0)
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0),
              .init(color: FocusedWorkoutChrome.screenBackground.opacity(0.35), location: 0.45),
              .init(color: FocusedWorkoutChrome.screenBackground, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
          )
          .frame(height: size.height * 0.34)
        }
      }
    }
    .clipped()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func stageImage(size: CGSize) -> some View {
    Image(imageName)
      .resizable()
      .scaledToFill()
      .frame(width: size.width, height: size.height)
      .clipped()
  }
}

#if DEBUG
#Preview("Stage backdrop") {
  ZStack(alignment: .top) {
    FocusedWorkoutChrome.screenBackground.ignoresSafeArea()
    SessionStageBackdrop()
      .frame(height: 110 + 300 + 90)
  }
}

#Preview("Stage + character") {
  ZStack(alignment: .top) {
    FocusedWorkoutChrome.screenBackground.ignoresSafeArea()

    SessionStageBackdrop()
      .frame(height: 110 + 300 + 90)

    VStack(spacing: 0) {
      VStack(spacing: 0) {
        FocusedWorkoutTopChrome(
          title: "Legs",
          showsEndSession: true,
          onEndSession: {}
        )
        SessionLiveStats(
          startedAt: Date().addingTimeInterval(-9),
          bpm: "—",
          kcal: "0",
          hasWatch: false
        )
        .padding(.top, 12)
        .padding(.bottom, 16)
      }
      .background {
        LinearGradient(
          colors: [
            FocusedWorkoutChrome.screenBackground,
            FocusedWorkoutChrome.screenBackground.opacity(0)
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      }

      SessionCharacterStage(
        characterAsset: CharacterArt.home,
        hp: 0.35,
        height: 300
      )
      .padding(.bottom, -8)

      Text("Incline Bench Press with Barbells")
        .font(.system(size: 40, weight: .black))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)

      Spacer(minLength: 0)
    }
  }
  .environmentObject(HealthKitManager())
}

private struct RestPosePreview: View {
  @State private var pose = CharacterArt.home

  var body: some View {
    ZStack(alignment: .top) {
      FocusedWorkoutChrome.screenBackground.ignoresSafeArea()

      SessionStageBackdrop(imageName: "WorkoutSceneThailand")
        .frame(height: 110 + 300 + 90)

      VStack(spacing: 0) {
        Picker("Pose", selection: $pose) {
          Text("Home").tag(CharacterArt.home)
          Text("Resting").tag(CharacterArt.resting)
          Text("Rest").tag(CharacterArt.rest)
          Text("Rest 2").tag("CharacterRest2")
          Text("Rest 3").tag("CharacterRest3")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 12)

        Spacer(minLength: 0)

        SessionCharacterStage(
          characterAsset: pose,
          hp: 0.35,
          height: 300
        )

        Spacer(minLength: 0)
      }
    }
  }
}

#Preview("Rest poses") {
  RestPosePreview()
}
#endif

/// Character + HP — the only hero block that takes layout space.
struct SessionCharacterStage: View {
  var characterAsset: String?
  var restStartedAt: Date? = nil
  /// Whole rest countdown, after the short log-set pose.
  var restTimerActive: Bool = false
  /// Which log-set drawing to show. Picked once per rest.
  var restPose: String = CharacterArt.rest
  var speechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start
  var hp: CGFloat
  var height: CGFloat = FocusedWorkoutChrome.characterMaxHeight
  var compactHP = false
  var showsHPBar = true
  var characterScale: CGFloat = 1
  var characterDrop: CGFloat = 16
  /// Fora a Fora sizes every pose to `artHeight`, using that GIF's own aspect.
  var matchesAssetAspect = false

  @State private var showingRestPose = false
  /// Tap while resting snaps back to home until the next rest.
  @State private var dismissedResting = false

  private var artHeight: CGFloat { height * characterScale }

  private var artWidth: CGFloat {
    artHeight * FocusedWorkoutChrome.characterArtWidth / FocusedWorkoutChrome.characterMaxHeight
  }

  /// Wider only for horizontal rest poses (CharacterRest3). Others keep `artWidth`.
  private var stageArtWidth: CGFloat {
    if matchesAssetAspect {
      return CharacterArt.sessionStageWidth(for: displayedAsset, height: artHeight, fallback: artWidth)
    }
    return CharacterArt.sessionArtWidth(for: displayedAsset, height: artHeight, defaultWidth: artWidth)
  }

  private var hpBarHeight: CGFloat {
    max(64, height * 220 / FocusedWorkoutChrome.characterMaxHeight)
  }

  private var isShowingResting: Bool {
    characterAsset != nil && restTimerActive && !showingRestPose && !dismissedResting
  }

  private var displayedAsset: String? {
    guard let characterAsset else { return nil }
    if showingRestPose { return restPose }
    if isShowingResting { return CharacterArt.resting }
    return characterAsset
  }

  private var speechHoldDuration: TimeInterval {
    if CharacterSpeechLine.isLogSetLine(speechText) {
      return min(
        2.4,
        CharacterArt.sessionRestPoseRemaining(since: restStartedAt)
          ?? CharacterArt.sessionRestPoseDuration
      )
    }
    return 2.7
  }

  var body: some View {
    ZStack(alignment: .bottom) {
      if let displayedAsset {
        CharacterGIFArt(name: displayedAsset, fit: true)
          .id(displayedAsset)
          .frame(width: stageArtWidth, height: artHeight)
          .offset(y: characterDrop)
          .contentShape(Rectangle())
          .onTapGesture {
            guard isShowingResting else { return }
            dismissRestingPose()
          }
          .allowsHitTesting(isShowingResting)
      } else {
        Color.clear
          .frame(width: artWidth, height: artHeight)
      }

      if characterAsset != nil {
        CharacterSpeechOverlay(
          token: speechToken,
          text: speechText,
          compact: false,
          holdDuration: speechHoldDuration,
          restPoseActive: showingRestPose,
          popAnchor: .bottomLeading,
          style: .comic
        )
        .frame(width: artWidth, height: artHeight, alignment: .topTrailing)
        .offset(x: 12, y: characterDrop - 12)
        .allowsHitTesting(false)
        .zIndex(2)
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: height, alignment: .bottom)
    .overlay(alignment: compactHP ? .leading : .bottomLeading) {
      if showsHPBar {
        SessionHPBar(
          progress: hp,
          barHeight: compactHP ? min(80, hpBarHeight) : hpBarHeight,
          barWidth: compactHP ? 12 : FocusedWorkoutChrome.hpBarWidth
        )
          .padding(.leading, 16)
          .padding(.bottom, compactHP ? 0 : 8)
          // The illustration is bottom-aligned and can extend beyond the backdrop.
          .offset(y: compactHP ? (height - artHeight) / 2 + characterDrop : 0)
          .allowsHitTesting(false)
      }
    }
    .onChange(of: restStartedAt) { _, _ in
      dismissedResting = false
    }
    .onChange(of: restTimerActive) { _, active in
      if !active { dismissedResting = false }
    }
    .task(id: restStartedAt) {
      guard let remaining = CharacterArt.sessionRestPoseRemaining(since: restStartedAt) else {
        showingRestPose = false
        return
      }
      showingRestPose = true
      try? await Task.sleep(for: .seconds(remaining))
      showingRestPose = false
    }
  }

  private func dismissRestingPose() {
    dismissedResting = true
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    UINotificationFeedbackGenerator().notificationOccurred(.error)
  }
}

struct SessionLiveStats: View {
  /// When set, TIME ticks locally via `TimelineView` so the parent session tree
  /// does not rebuild every second.
  var startedAt: Date?
  var bpm: String
  var kcal: String
  var hasWatch: Bool
  var compact = false
  var inWorkoutHeader = false
  /// Label over number, with no dividers, for the stats drawn straight over a scene.
  var numberSize: CGFloat?
  @EnvironmentObject private var hkManager: HealthKitManager
  /// A faked zone is local, so the BPM stays visible (and tappable) without a Watch.
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var fakeHeartZones = false

  var body: some View {
    HStack(spacing: 4) {
      elapsedStat
      if numberSize == nil { liveDivider }
      liveStat("BPM", value: bpm, heart: true, missingWatch: !hasWatch && !fakeHeartZones)
        .contentShape(Rectangle())
        .debugHeartRateZoneControl(hkManager)
      if numberSize == nil { liveDivider }
      liveStat("KCAL", value: kcal, missingWatch: !hasWatch)
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 24)
  }

  private var labelSize: CGFloat {
    if let numberSize { return min(13, max(10, numberSize * 0.4)) }
    return compact ? 9 : inWorkoutHeader ? 10 : 12
  }

  private var valueSize: CGFloat { numberSize ?? (compact ? 13 : inWorkoutHeader ? 16 : 18) }

  private var elapsedStat: some View {
    let layout = compact || inWorkoutHeader
      ? AnyLayout(HStackLayout(spacing: inWorkoutHeader ? 4 : 3))
      : AnyLayout(VStackLayout(spacing: numberSize == nil ? 4 : 0))
    return layout {
      if compact {
        Image(systemName: "clock")
          .accessibilityHidden(true)
      } else {
        Text("TIME")
          .qsFont(labelSize, weight: .heavy)
          .tracking(1)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      Group {
        if let startedAt {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Self.elapsedLabel(from: startedAt, to: context.date))
              .qsNumberFont(valueSize, weight: .heavy)
              .monospacedDigit()
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
        } else {
          Text("0:00")
            .qsNumberFont(valueSize, weight: .heavy)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
    }
    .textCase(.uppercase)
    .frame(maxWidth: .infinity)
  }

  private var liveDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.28))
      .frame(width: 1, height: 20)
  }

  private func liveStat(
    _ label: String,
    value: String,
    heart: Bool = false,
    missingWatch: Bool = false
  ) -> some View {
    let layout = compact || inWorkoutHeader
      ? AnyLayout(HStackLayout(spacing: inWorkoutHeader ? 4 : 3))
      : AnyLayout(VStackLayout(spacing: numberSize == nil ? 4 : 0))
    return layout {
      Text(label)
        .qsFont(labelSize, weight: .heavy)
        .tracking(compact ? 0 : 1)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      HStack(spacing: 3) {
        if heart {
          Image(systemName: "heart.fill")
            .qsFont(compact ? 10 : max(13, valueSize * 0.6), weight: .bold)
            .foregroundStyle(missingWatch || inWorkoutHeader || numberSize != nil ? Color.red : .white)
            .accessibilityHidden(true)
        }
        if missingWatch {
          Image(systemName: "applewatch.slash")
            .qsFont(compact ? 12 : inWorkoutHeader ? 14 : numberSize.map { $0 * 0.8 } ?? 18, weight: .semibold)
            .accessibilityLabel("Apple Watch not connected")
        } else {
          Text(value)
            .qsNumberFont(valueSize, weight: .heavy)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
    }
    .textCase(.uppercase)
    .frame(maxWidth: .infinity)
  }

  static func elapsedLabel(from start: Date, to now: Date = .now) -> String {
    let total = max(0, Int(now.timeIntervalSince(start)))
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}

/// HP left in the workout: full at the start, one step lower with every set. The liquid
/// sloshes when it drops, and the last set lights up the whole bar twice before it runs dry.
struct SessionHPBar: View {
  /// Sets done, 0...1.
  var progress: CGFloat
  var barHeight: CGFloat = 118
  var barWidth: CGFloat = FocusedWorkoutChrome.hpBarWidth

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var drain: SessionHPDrain?
  /// Only while something moves. A still bar costs nothing during the rest of the workout.
  @State private var isMoving = false

  private var left: CGFloat { 1 - min(1, max(0, progress)) }

  var body: some View {
    VStack(spacing: 6) {
      TimelineView(.animation(paused: !isMoving)) { timeline in
        // A bar at rest is drawn as if its last move was long over.
        let time = isMoving ? max(0, timeline.date.timeIntervalSince(drain?.start ?? timeline.date)) : 60
        SessionHPLiquid(drain: drain ?? SessionHPDrain(from: left, to: left), time: time, reduceMotion: reduceMotion)
      }
      .frame(width: barWidth, height: barHeight)

      Text("HP")
        .qsFont(11, weight: .black)
        .tracking(0.8)
        .foregroundStyle(.white)
    }
    .onChange(of: left) { old, new in
      let now = Date.now
      let isLastSet = new <= 0.001 && old > 0.001
      // Two sets logged in a row: the second drop starts from where the liquid is.
      let from = isMoving ? drain?.level(at: now.timeIntervalSince(drain?.start ?? now)) ?? old : old
      drain = SessionHPDrain(from: from, to: new, start: now, isLastSet: isLastSet)
      isMoving = true
      if isLastSet { playLastSet() }
    }
    .task(id: drain?.start) {
      guard let drain else { return }
      try? await Task.sleep(for: .seconds(drain.duration))
      guard !Task.isCancelled else { return }
      isMoving = false
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("HP")
    .accessibilityValue("\(Int((left * 100).rounded())) percent")
  }

  private func playLastSet() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
  }
}

/// One change of the HP bar, as a function of the seconds since it started.
private struct SessionHPDrain: Equatable {
  /// The two glows, one after the other. The bar runs dry when they end.
  private static let firstGlow = 0.5
  private static let glows = 1.15
  private static let fade = 0.6

  var from: CGFloat
  var to: CGFloat
  var start = Date.distantPast
  var isLastSet = false

  var duration: Double { isLastSet ? Self.glows + 3.5 : 3.5 }
  private var isDrop: Bool { to < from }

  /// Seconds since the liquid itself started to move.
  private func flow(_ time: Double) -> Double { isLastSet ? time - Self.glows : time }

  func level(at time: Double) -> CGFloat {
    let t = flow(time)
    guard t > 0 else { return from }
    // A spring that goes a little past the new level and settles.
    let wave = exp(-7.5 * t) * (cos(9.68 * t) + 0.775 * sin(9.68 * t))
    return min(1, max(0, to + (from - to) * wave))
  }

  func slosh(at time: Double) -> Double {
    let t = flow(time)
    return t > 0 && from != to ? exp(-1.5 * t) * (isDrop ? 1 : 0.6) : 0
  }

  /// White line where the liquid was when the set was logged.
  func flash(at time: Double) -> Double {
    isDrop && !isLastSet ? max(0, 1 - time * 2.6) : 0
  }

  func glow(at time: Double) -> Double {
    guard isLastSet else { return 0 }
    if time < Self.firstGlow { return pow(sin(.pi * time / Self.firstGlow), 1.3) }
    if time < Self.glows { return pow(sin(.pi * min(0.5, (time - Self.firstGlow) / 0.6)), 1.3) }
    return max(0, 1 - (time - Self.glows) / Self.fade)
  }

  func isSecondGlow(at time: Double) -> Bool { time > Self.firstGlow }

  /// 0...1 as the light goes up the bar, once per glow.
  func sweep(at time: Double) -> Double {
    time < Self.firstGlow ? time / Self.firstGlow : (time - Self.firstGlow) / 0.6
  }
}

private struct SessionHPLiquid: View {
  var drain: SessionHPDrain
  var time: Double
  var reduceMotion: Bool

  private static let crest = Color(red: 1, green: 242 / 255, blue: 184 / 255)
  private static let liquid = Gradient(stops: [
    .init(color: Color(red: 1, green: 213 / 255, blue: 74 / 255), location: 0),
    .init(color: .brandYellow, location: 0.35),
    .init(color: Color(red: 221 / 255, green: 154 / 255, blue: 12 / 255), location: 1)
  ])

  var body: some View {
    let glow = drain.glow(at: time)
    let track = RoundedRectangle(cornerRadius: 5, style: .continuous)
    ZStack {
      track.fill(Color.brandYellow)
      track.fill(.black.opacity(1 - glow * 0.75))
      Canvas { context, size in draw(in: &context, size: size, glow: glow) }
    }
    .shadow(color: .brandYellow.opacity(glow), radius: drain.isSecondGlow(at: time) ? 9 : 6)
    .shadow(color: .brandYellow.opacity(glow * 0.9), radius: drain.isSecondGlow(at: time) ? 21 : 14)
  }

  private func draw(in context: inout GraphicsContext, size: CGSize, glow: Double) {
    let inset = FocusedWorkoutChrome.hpBarInset
    let well = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
    guard well.width > 0, well.height > 0 else { return }
    context.clip(to: Path(roundedRect: well, cornerRadius: 2.5, style: .continuous))

    let level = drain.level(at: time)
    let top = well.maxY - well.height * level
    if level > 0.002 {
      drawLiquid(in: context, well: well, top: top, level: level)
    }

    if glow > 0 {
      var light = context
      light.opacity = min(1, glow * 1.3)
      light.fill(Path(well), with: .color(.brandYellow))
      if !reduceMotion {
        let y = well.maxY + 30 - drain.sweep(at: time) * (well.height + 60)
        light.fill(Path(well), with: .linearGradient(
          Gradient(colors: [.white.opacity(0), .white, .white.opacity(0)]),
          startPoint: CGPoint(x: well.midX, y: y - 34),
          endPoint: CGPoint(x: well.midX, y: y + 34)
        ))
      }
      if drain.isSecondGlow(at: time) {
        context.fill(Path(well), with: .color(.white.opacity(glow * 0.55)))
      }
    }

    let flash = drain.flash(at: time)
    if flash > 0 {
      let line = CGRect(x: well.minX, y: top - 3, width: well.width, height: 8)
      context.fill(Path(line), with: .color(.white.opacity(flash * 0.7)))
    }
  }

  private func drawLiquid(in context: GraphicsContext, well: CGRect, top: CGFloat, level: CGFloat) {
    let slosh = reduceMotion ? 0 : drain.slosh(at: time)
    // The waves were drawn for a bar 18 pt wide inside.
    let unit = well.width / 18

    func surface(_ x: CGFloat) -> CGFloat {
      let place = Double((x - well.minX) / unit)
      let tilt = sin(time * 13.7) * 6 * (place / 9 - 1)
      let ripple = sin(place * 0.3 + time * 10) * 2.4 + sin(place * 0.48 - time * 7) * 1.1
      return top + CGFloat((tilt + ripple) * slosh) * unit
    }

    func body(lowered: CGFloat) -> Path {
      Path { path in
        path.move(to: CGPoint(x: well.minX, y: well.maxY))
        for x in stride(from: well.minX, through: well.maxX, by: well.width / 18) {
          path.addLine(to: CGPoint(x: x, y: surface(x) + lowered))
        }
        path.addLine(to: CGPoint(x: well.maxX, y: well.maxY))
        path.closeSubpath()
      }
    }

    context.fill(body(lowered: 0), with: .color(Self.crest))
    let liquid = body(lowered: 2)
    context.fill(liquid, with: .linearGradient(
      Self.liquid,
      startPoint: CGPoint(x: well.midX, y: top),
      endPoint: CGPoint(x: well.midX, y: well.maxY)
    ))

    var inside = context
    inside.clip(to: liquid)
    let shine = CGRect(x: well.minX + 2.4 * unit, y: top + 8, width: 2 * unit, height: max(0, well.maxY - top - 14))
    inside.fill(Path(roundedRect: shine, cornerRadius: unit), with: .color(.white.opacity(0.33)))

    guard slosh > 0.01 else { return }
    // Bubbles come up with the splash and are gone when it settles.
    for index in 0..<6 {
      let n = Double(index)
      let rise = (time * (0.25 + n * 0.05) + n * 0.37).truncatingRemainder(dividingBy: 1)
      let radius = CGFloat(0.7 + (n * 0.45).truncatingRemainder(dividingBy: 1.35)) * unit
      let x = well.minX + CGFloat(3 + (n * 7.3).truncatingRemainder(dividingBy: 12)) * unit
      let y = well.maxY - CGFloat(rise) * well.height * level
      let bubble = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
      inside.fill(Path(ellipseIn: bubble), with: .color(.white.opacity(0.5 * min(1, slosh * 2))))
    }
  }
}

struct SessionMetricTile<Value: View>: View {
  var label: String
  @ViewBuilder let value: Value
  @ScaledMetric(relativeTo: .title2) private var numberSlot: CGFloat = 40

  var body: some View {
    VStack(spacing: 2) {
      value
        .frame(maxWidth: .infinity)
        .frame(height: numberSlot)
        .clipped()
      Text(label)
        .qsFont(16, weight: .bold)
        .foregroundStyle(.white)
        .textCase(.uppercase)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, minHeight: 88)
    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

/// Scrolling lift chrome: checker + kicker + Log Set. Not sticky.
struct SessionLiftFooter: View {
  var canLog: Bool
  var isComplete: Bool
  var kicker: String = "LIFT! LIFT! LIFT!"
  /// Onboarding: sit the button on the same inset as Continue. The checker stays above it.
  var matchesContinueButton = false
  var usesSessionLayout = false
  var actionHint: String? = nil
  var onLogSet: () -> Void
  var onAdvance: () -> Void
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    if usesSessionLayout {
      sessionFooter
    } else {
      checkerFooter
    }
  }

  private var sessionFooter: some View {
    let shape = FocusedWorkoutChrome.dockShape
    let title = isComplete ? "DONE!" : "Log Set"
    return VStack(spacing: 14) {
      if !kicker.isEmpty {
        Text(kicker)
          .font(.title3.weight(.black))
          .textCase(.uppercase)
          .foregroundStyle(FocusedWorkoutChrome.sessionMint)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }

      Button(action: isComplete ? onAdvance : onLogSet) {
        Label(title, systemImage: isComplete ? "checkmark" : "play.fill")
          .font(.headline.weight(.bold))
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity, minHeight: 56)
          .padding(.horizontal, 12)
          .background(FocusedWorkoutChrome.sessionMint, in: .capsule)
          .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .disabled(!canLog)
      .opacity(canLog ? 1 : 0.45)
      .accessibilityHint(actionHint ?? "")
      .background {
        GeometryReader { geo in
          Color.clear.preference(key: LogSetButtonFrameKey.self, value: geo.frame(in: .global))
        }
      }
    }
    .padding(.horizontal, 15)
    .padding(.top, 20)
    .padding(.bottom, 10)
    .frame(maxWidth: .infinity)
    .background {
      ZStack {
        shape
          .fill(.clear)
          .glassEffect(.regular, in: shape)
        // Reduce Transparency: glass off, solid dock in its place.
        if reduceTransparency {
          shape.fill(FocusedWorkoutChrome.sessionBackground)
        }
      }
      .overlay {
        shape.strokeBorder(.white.opacity(0.11), lineWidth: 1)
      }
      .ignoresSafeArea(.container, edges: .bottom)
    }
  }

  private var checkerFooter: some View {
    VStack(spacing: 0) {
      SessionCheckerStripe(square: 14)
        .frame(height: 28)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)

      if !kicker.isEmpty {
        Text(kicker)
          .qsFont(20, weight: .black)
          .textCase(.uppercase)
          .foregroundStyle(.black)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity)
          .padding(.top, 12)
          .padding(.bottom, 12)
      }

      Group {
        if isComplete {
          QSGlassButton(
            title: "DONE!",
            systemImage: "checkmark",
            tint: .black,
            ink: FocusedWorkoutChrome.liftGreen,
            action: onAdvance
          )
        } else {
          QSGlassButton(
            title: "Log Set",
            systemImage: "play.fill",
            tint: .black,
            ink: canLog ? FocusedWorkoutChrome.liftGreen : FocusedWorkoutChrome.liftGreen.opacity(0.35),
            action: onLogSet
          )
          .disabled(!canLog)
        }
      }
      .padding(.top, kicker.isEmpty ? 16 : 0)
      .padding(.horizontal, 16)
      .padding(.bottom, matchesContinueButton ? 8 : 0)
      .background {
        GeometryReader { geo in
          Color.clear.preference(
            key: LogSetButtonFrameKey.self,
            value: geo.frame(in: .global)
          )
        }
      }

      if !matchesContinueButton {
        Color.clear.frame(height: 32)
      }
    }
    .frame(maxWidth: .infinity, alignment: .top)
    .background(FocusedWorkoutChrome.liftGreen)
    .modifier(SessionLiftFooterBottom(matchesContinueButton: matchesContinueButton))
  }
}

/// Workout rest sits past the home indicator. Onboarding matches Continue, which already stops at the safe area.
private struct SessionLiftFooterBottom: ViewModifier {
  var matchesContinueButton: Bool

  @ViewBuilder
  func body(content: Content) -> some View {
    if matchesContinueButton {
      content.overlay(alignment: .bottom) {
        FocusedWorkoutChrome.liftGreen
          .frame(height: 120)
          .offset(y: 120)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    } else {
      content
        .safeAreaPadding(.bottom)
        .overlay(alignment: .bottom) {
          FocusedWorkoutChrome.liftGreen
            .frame(height: 500)
            .offset(y: 500)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
  }
}

private struct SessionCheckerStripe: View {
  var square: CGFloat

  private let light = FocusedWorkoutChrome.liftGreen
  private let dark = FocusedWorkoutChrome.screenBackground

  var body: some View {
    Canvas { context, size in
      let columns = Int(ceil(size.width / square))
      let rows = Int(ceil(size.height / square))
      for row in 0..<rows {
        for column in 0..<columns {
          // Figma starts with a dark square at top-left.
          let color = (row + column).isMultiple(of: 2) ? dark : light
          context.fill(
            Path(CGRect(
              x: CGFloat(column) * square,
              y: CGFloat(row) * square,
              width: square,
              height: square
            )),
            with: .color(color)
          )
        }
      }
    }
    .clipped()
  }
}

#if DEBUG
#Preview("Rest expanded") {
  @Previewable @State var timer = RestTimerManager()
  ZStack(alignment: .bottom) {
    Color.black.ignoresSafeArea()
    SessionRestSheet(
      timer: timer,
      restEpoch: 1,
      bottomBleed: 20,
      onSkipRest: {}
    )
    .environmentObject(HealthKitManager())
  }
  .onAppear {
    if !timer.isActive { timer.start(duration: 59) }
  }
}
#endif
