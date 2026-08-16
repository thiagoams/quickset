import ImageIO
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Session HP / later monthly compound. `imageName` is the hook for per-stage GIFs.
struct CharacterProgress: Equatable {
  var completedSets: Int
  var totalSets: Int

  var fraction: Double {
    guard totalSets > 0 else { return 0 }
    return min(1, max(0, Double(completedSets) / Double(totalSets)))
  }

  /// 0...4 buckets — `CharacterSessionN` GIFs, falling back to the latest available stage.
  var stageIndex: Int {
    guard totalSets > 0 else { return 0 }
    return min(4, Int(fraction * 5))
  }

  var imageName: String { CharacterArt.sessionAsset(for: stageIndex) }
}

enum CharacterSpeechLine {
  static let start = "LET'S LIFT,\nCHAMP!"
  static let logSet = "AW YEAH"
}

enum CharacterArt {
  static let placeholder = "CharacterPlaceholder"
  static let rest = "CharacterRest"
  static let restBurstDuration: TimeInterval = 10
  /// Watch rest overlay (GIF + HP) — short celebration without leaving the timer.
  static let watchRestOverlayDuration: TimeInterval = 3.5

  static func sessionAsset(for stageIndex: Int) -> String {
    let available = availableSessionGIFs
    for i in stride(from: min(4, max(0, stageIndex)), through: 0, by: -1) {
      let name = "CharacterSession\(i)"
      if available.contains(name) { return name }
    }
    return placeholder
  }

  static func isGIF(_ name: String) -> Bool {
    name.hasPrefix("CharacterSession")
      || name.hasPrefix("CharacterMonth")
      || name == "CharacterCelebrate"
      || name == rest
  }

  static var hasRestGIF: Bool {
    Bundle.main.url(forResource: rest, withExtension: "gif") != nil
  }

  static func restBurstRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: restBurstDuration)
  }

  static func watchRestOverlayRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: watchRestOverlayDuration)
  }

  private static func remaining(since start: Date?, duration: TimeInterval) -> TimeInterval? {
    guard let start, hasRestGIF else { return nil }
    let value = duration - Date().timeIntervalSince(start)
    return value > 0 ? value : nil
  }

  private static let availableSessionGIFs: Set<String> = {
    var names = Set<String>()
    for i in 0...4 {
      let name = "CharacterSession\(i)"
      if Bundle.main.url(forResource: name, withExtension: "gif") != nil {
        names.insert(name)
      }
    }
    return names
  }()
}

/// Purple session card (iPhone) / compact card (Watch).
struct CharacterProgressCard: View {
  enum Style {
    case phone
    case watch
  }

  var name: String
  var progress: CharacterProgress
  var heartRate: Double?
  var zone: HeartRateZone?
  var style: Style = .phone
  /// Session elapsed seconds. When set, the clock tag appears next to BPM.
  var elapsed: TimeInterval? = nil
  /// Active calories for this session. Shown as a compact flame tag when live metrics are on.
  var activeCalories: Double? = nil
  /// Rest start time while the timer is running. Shows the rest GIF for 10s, then the session pose.
  var restStartedAt: Date? = nil
  var startSpeechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start
  /// When set, an End button sits inside the phone card (not used on Watch).
  var onEnd: (() -> Void)? = nil
  /// Morphs the phone art into the floating bubble while the card is off-screen.
  var heroNamespace: Namespace.ID? = nil
  var heroCollapsed: Bool = false

  @State private var showingRestPose = false
  @State private var shownFraction: Double = 0
  /// Gain effects: bar squash, glowing tip and a shimmer sweep across the fill.
  @State private var gainBump = false
  @State private var tipGlow = false
  @State private var shimmer: Double = 1
  @State private var fullPulse = false
  @State private var gainToken = 0

  var body: some View {
    Group {
      switch style {
      case .phone: phoneCard
      case .watch: watchPage
      }
    }
    .task(id: restStartedAt) {
      guard let remaining = CharacterArt.restBurstRemaining(since: restStartedAt) else {
        showingRestPose = false
        return
      }
      showingRestPose = true
      try? await Task.sleep(for: .seconds(remaining))
      showingRestPose = false
    }
    .onAppear {
      shownFraction = progress.fraction
      fullPulse = progress.fraction >= 1
    }
    .onChange(of: progress.fraction) { old, new in
      withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { shownFraction = new }
      fullPulse = new >= 1
      guard new > old else { return }
      playGainEffect()
    }
  }

  private func playGainEffect() {
    gainToken += 1
    let token = gainToken

    withAnimation(.easeOut(duration: 0.1)) {
      gainBump = true
      tipGlow = true
    }
    shimmer = 0
    withAnimation(.easeInOut(duration: 0.75)) { shimmer = 1 }

    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(150))
      guard token == gainToken else { return }
      withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { gainBump = false }
      try? await Task.sleep(for: .milliseconds(350))
      guard token == gainToken else { return }
      withAnimation(.easeOut(duration: 0.35)) { tipGlow = false }
    }
  }

  private var phoneCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      phoneArt
        .frame(maxWidth: .infinity)
        .frame(height: 168)

      hpRow
      identity
      liveStatsRow
      if let onEnd {
        endButton(action: onEnd)
      }
    }
    .padding(14)
    .background(Color.characterPurple, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var watchPage: some View {
    VStack(alignment: .leading, spacing: 6) {
      art
        .frame(maxWidth: .infinity)
        .frame(height: 78)

      hpRow
      identity
      liveStatsRow
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 8)
    .background(Color.characterPurple, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var displayedImageName: String {
    showingRestPose ? CharacterArt.rest : progress.imageName
  }

  private var speechHoldDuration: TimeInterval {
    if speechText == CharacterSpeechLine.logSet {
      return CharacterArt.restBurstRemaining(since: restStartedAt)
        ?? CharacterArt.restBurstDuration
    }
    return 2.7
  }

  @ViewBuilder
  private var phoneArt: some View {
    art
      .characterHero(heroNamespace, isSource: !heroCollapsed)
      .opacity(heroCollapsed ? 0 : 1)
  }

  @ViewBuilder
  private var art: some View {
    Group {
      if CharacterArt.isGIF(displayedImageName) {
        Color.clear
          .overlay {
            AnimatedGIFView(name: displayedImageName)
          }
          .clipped()
      } else if style == .watch {
        Rectangle()
          .fill(Color(white: 0.72))
      } else {
        Image(displayedImageName)
          .resizable()
          .scaledToFill()
          .clipped()
      }
    }
    .clipped()
    .overlay {
      Rectangle()
        .strokeBorder(Color.black, lineWidth: 2)
    }
    .overlay(alignment: style == .watch ? .bottom : .topTrailing) {
      CharacterSpeechOverlay(
        token: startSpeechToken,
        text: speechText,
        compact: style == .watch,
        holdDuration: speechHoldDuration,
        restPoseActive: showingRestPose,
        popAnchor: style == .watch ? .top : .bottomLeading
      )
      .padding(.top, style == .watch ? 0 : 8)
      .padding(.trailing, style == .watch ? 6 : 8)
      .padding(.leading, style == .watch ? 6 : 0)
      .offset(y: style == .watch ? 20 : 0)
    }
    .accessibilityLabel(showingRestPose ? "Character resting" : "Character, stage \(progress.stageIndex + 1)")
  }

  private var hpRow: some View {
    let barHeight: CGFloat = 32
    let insetY: CGFloat = 4
    let insetX: CGFloat = 2
    return HStack(spacing: 8) {
      Text("HP")
        .font(.system(size: style == .watch ? 12 : 15, weight: .black))
        .foregroundStyle(.black)
        .scaleEffect(gainBump ? 1.18 : 1)
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.black)
        .frame(height: barHeight)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            let innerWidth = max(0, geo.size.width - insetX * 2)
            let innerHeight = max(0, geo.size.height - insetY * 2)
            hpFill(
              width: max(innerHeight, innerWidth * max(0.04, shownFraction)),
              height: innerHeight
            )
            .padding(.horizontal, insetX)
            .padding(.vertical, insetY)
          }
        }
        .scaleEffect(x: gainBump ? 1.01 : 1, y: gainBump ? 1.14 : 1)
    }
  }

  private func hpFill(width: CGFloat, height: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
    let band = max(18, width * 0.28)

    return shape
      .fill(Color.brandYellow)
      .frame(width: width, height: height)
      .overlay {
        // Brighter core so the bar reads like a charged game meter.
        shape
          .fill(
            LinearGradient(
              colors: [.white.opacity(0.55), .clear, .black.opacity(0.12)],
              startPoint: .top,
              endPoint: .bottom
            )
          )
      }
      .overlay(alignment: .trailing) {
        // Glowing head that flares when HP is gained.
        Rectangle()
          .fill(.white)
          .frame(width: tipGlow ? 5 : 2)
          .opacity(tipGlow ? 1 : 0.45)
          .shadow(color: .white.opacity(tipGlow ? 0.9 : 0), radius: 5)
      }
      .overlay {
        // One-shot shimmer sweep on gain.
        LinearGradient(
          colors: [.clear, .white.opacity(0.9), .clear],
          startPoint: .leading,
          endPoint: .trailing
        )
        .frame(width: band)
        .offset(x: (width + band) * (shimmer - 0.5))
        .opacity(shimmer >= 1 ? 0 : 1)
      }
      .overlay {
        shape
          .fill(.white)
          .opacity(fullPulse ? 0.4 : 0)
          .animation(
            fullPulse
              ? .easeInOut(duration: 0.65).repeatForever(autoreverses: true)
              : .easeOut(duration: 0.2),
            value: fullPulse
          )
      }
      .clipShape(shape)
  }

  private var identity: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name.uppercased())
        .font(.system(size: style == .watch ? 13 : 18, weight: .black))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text("\(progress.completedSets)/\(max(progress.totalSets, 0)) SETS")
        .font(.system(size: style == .watch ? 10 : 12, weight: .bold))
        .foregroundStyle(.black.opacity(0.85))
        .lineLimit(1)
    }
  }

  private var liveStatsRow: some View {
    HStack(spacing: style == .watch ? 6 : 8) {
      compactTag(
        icon: "clock.fill",
        text: elapsedText,
        fill: .white,
        ink: .black
      )
      compactTag(
        icon: "flame.fill",
        text: calorieText,
        fill: Color.characterOrange,
        ink: .black
      )
      bpmBadge
    }
  }

  private func endButton(action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: "xmark.circle.fill")
          .font(.system(size: 18, weight: .bold))
        Text("End")
          .font(.system(size: 20, weight: .black))
      }
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
      .frame(height: 52)
      .background(Color.red, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("End workout")
  }

  private var bpmBadge: some View {
    let fill = zone?.badgeColor ?? Color.brandYellow
    let ink = zone?.badgeForeground ?? Color.black
    return compactTag(
      icon: "heart.fill",
      text: style == .watch ? bpmText : "\(bpmText) BPM",
      fill: fill,
      ink: ink
    )
  }

  private func compactTag(
    icon: String,
    text: String,
    fill: Color,
    ink: Color
  ) -> some View {
    HStack(spacing: style == .watch ? 3 : 5) {
      Image(systemName: icon)
        .font(.system(size: style == .watch ? 9 : 13, weight: .bold))
      Text(text)
        .font(.qsNumber(style == .watch ? 13 : 15))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .foregroundStyle(ink)
    .frame(maxWidth: .infinity)
    .padding(.vertical, style == .watch ? 5 : 8)
    .padding(.horizontal, style == .watch ? 4 : 6)
    .background(fill, in: RoundedRectangle(cornerRadius: style == .watch ? 8 : 10, style: .continuous))
  }

  private var bpmText: String {
    guard let heartRate, heartRate.isFinite, heartRate >= 0 else { return "--" }
    return String(Int(min(heartRate, 300).rounded(.towardZero)))
  }

  private var elapsedText: String {
    guard let elapsed, elapsed.isFinite, elapsed >= 0 else { return "0:00:00" }
    let total = min(Int(elapsed.rounded(.towardZero)), 24 * 3600)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return String(format: "%d:%02d:%02d", h, m, s)
  }

  private var calorieText: String {
    guard let activeCalories, activeCalories.isFinite, activeCalories >= 0 else {
      return style == .watch ? "--" : "-- CAL"
    }
    let value = "\(Int(min(activeCalories, 9_999).rounded(.towardZero)))"
    return style == .watch ? value : "\(value) CAL"
  }
}

/// Mini persistent character while the purple card is scrolled off-screen.
struct CharacterFloatingBubble: View {
  var progress: CharacterProgress
  var heartRate: Double?
  var zone: HeartRateZone?
  var restStartedAt: Date? = nil
  var heroNamespace: Namespace.ID? = nil
  var isLifted: Bool = false
  var startSpeechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start

  @State private var showingRestPose = false
  @State private var shownFraction: Double = 0

  static let size: CGFloat = 141

  var body: some View {
    ZStack(alignment: .bottom) {
      art
      VStack(spacing: 4) {
        bpmBadge
        hpRow
      }
      .padding(.horizontal, 26)
      .padding(.bottom, 18)
    }
    .frame(width: Self.size, height: Self.size)
    .clipShape(Circle())
    .overlay {
      Circle().strokeBorder(Color.black, lineWidth: 2)
    }
    .overlay(alignment: .topTrailing) {
      CharacterSpeechOverlay(
        token: startSpeechToken,
        text: speechText,
        compact: true,
        holdDuration: speechHoldDuration,
        restPoseActive: showingRestPose
      )
      .padding(.top, 6)
      .padding(.trailing, 2)
    }
    .shadow(
      color: .black.opacity(isLifted ? 0.55 : 0.42),
      radius: isLifted ? 28 : 14,
      y: isLifted ? 18 : 8
    )
    .contentShape(Circle())
    .characterHero(heroNamespace, isSource: true)
    .task(id: restStartedAt) {
      guard let remaining = CharacterArt.restBurstRemaining(since: restStartedAt) else {
        showingRestPose = false
        return
      }
      showingRestPose = true
      try? await Task.sleep(for: .seconds(remaining))
      showingRestPose = false
    }
    .onAppear { shownFraction = progress.fraction }
    .onChange(of: progress.fraction) { _, new in
      withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { shownFraction = new }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Character, \(progress.completedSets) of \(progress.totalSets) sets")
    .accessibilityHint("Tap to return to the character card")
  }

  private var displayedImageName: String {
    showingRestPose ? CharacterArt.rest : progress.imageName
  }

  private var speechHoldDuration: TimeInterval {
    if speechText == CharacterSpeechLine.logSet {
      return CharacterArt.restBurstRemaining(since: restStartedAt)
        ?? CharacterArt.restBurstDuration
    }
    return 2.7
  }

  @ViewBuilder
  private var art: some View {
    if CharacterArt.isGIF(displayedImageName) {
      CharacterGIFArt(name: displayedImageName)
    } else {
      Image(displayedImageName)
        .resizable()
        .scaledToFill()
    }
  }

  private var bpmBadge: some View {
    let fill = zone?.badgeColor ?? Color.brandYellow
    let ink = zone?.badgeForeground ?? Color.black
    return HStack(spacing: 3) {
      Image(systemName: "heart.fill")
        .font(.system(size: 9, weight: .bold))
      Text(bpmText)
        .font(.qsNumber(11))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }
    .foregroundStyle(ink)
    .padding(.horizontal, 7)
    .padding(.vertical, 4)
    .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }

  private var hpRow: some View {
    HStack(spacing: 4) {
      Text("HP")
        .font(.system(size: 8, weight: .black))
        .foregroundStyle(.black)
      RoundedRectangle(cornerRadius: 2, style: .continuous)
        .fill(.black)
        .frame(width: 58, height: 8)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
              .fill(Color.brandYellow)
              .frame(width: max(5, geo.size.width * max(0.04, shownFraction)))
              .padding(1)
          }
        }
    }
  }

  private var bpmText: String {
    guard let heartRate, heartRate.isFinite, heartRate >= 0 else { return "-- BPM" }
    return "\(Int(min(heartRate, 300).rounded(.towardZero))) BPM"
  }
}

/// Chat-head style drag: rubber-band edges, flick inertia, lift on grab.
struct DraggableCharacterBubble: View {
  var progress: CharacterProgress
  var heartRate: Double?
  var zone: HeartRateZone?
  var restStartedAt: Date?
  var heroNamespace: Namespace.ID?
  var containerSize: CGSize
  var bottomReserve: CGFloat
  @Binding var offset: CGSize
  @Binding   var origin: CGSize
  var onTap: () -> Void
  var startSpeechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start

  @State private var isDragging = false
  @State private var tilt = 0.0

  private let margin: CGFloat = 14
  private var size: CGFloat { CharacterFloatingBubble.size }

  private var defaultX: CGFloat { containerSize.width - margin - size / 2 }
  private var defaultY: CGFloat { margin + size / 2 }
  private var minX: CGFloat { margin + size / 2 }
  private var maxX: CGFloat { containerSize.width - margin - size / 2 }
  private var minY: CGFloat { margin + size / 2 }
  private var maxY: CGFloat { containerSize.height - bottomReserve - size / 2 }

  var body: some View {
    CharacterFloatingBubble(
      progress: progress,
      heartRate: heartRate,
      zone: zone,
      restStartedAt: restStartedAt,
      heroNamespace: heroNamespace,
      isLifted: isDragging,
      startSpeechToken: startSpeechToken,
      speechText: speechText
    )
    .position(x: displayX, y: displayY)
    .scaleEffect(isDragging ? 1.12 : 1)
    .rotationEffect(.degrees(tilt))
    .gesture(TapGesture().onEnded(onTap).exclusively(before: drag))
  }

  private var displayX: CGFloat {
    rubberband(
      defaultX + offset.width,
      limits: minX...max(minX, maxX),
      dimension: containerSize.width
    )
  }

  private var displayY: CGFloat {
    rubberband(
      defaultY + offset.height,
      limits: minY...max(minY, maxY),
      dimension: containerSize.height
    )
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 12)
      .onChanged { value in
        var live = Transaction()
        live.disablesAnimations = true
        withTransaction(live) {
          offset = CGSize(
            width: origin.width + value.translation.width,
            height: origin.height + value.translation.height
          )
          tilt = Double((value.translation.width / 16).clamped(to: -14...14))
        }
        if !isDragging {
          withAnimation(.spring(response: 0.38, dampingFraction: 0.52)) {
            isDragging = true
          }
        }
      }
      .onEnded { value in
        let projected = CGSize(
          width: origin.width + value.predictedEndTranslation.width,
          height: origin.height + value.predictedEndTranslation.height
        )
        let next = clampedOffset(projected)
        withAnimation(.spring(response: 0.52, dampingFraction: 0.58)) {
          offset = next
          origin = next
          isDragging = false
          tilt = 0
        }
      }
  }

  private func clampedOffset(_ proposed: CGSize) -> CGSize {
    let rawX = defaultX + proposed.width
    let rawY = defaultY + proposed.height
    let x = Swift.min(Swift.max(minX, rawX), Swift.max(minX, maxX))
    let y = Swift.min(Swift.max(minY, rawY), Swift.max(minY, maxY))
    return CGSize(width: x - defaultX, height: y - defaultY)
  }

  private func rubberband(_ value: CGFloat, limits: ClosedRange<CGFloat>, dimension: CGFloat) -> CGFloat {
    let lo = limits.lowerBound
    let hi = limits.upperBound
    let dim = Swift.max(dimension, 1)
    if value < lo {
      let extra = lo - value
      return lo - (1 - 1 / (extra * 0.55 / dim + 1)) * dim
    }
    if value > hi {
      let extra = value - hi
      return hi + (1 - 1 / (extra * 0.55 / dim + 1)) * dim
    }
    return value
  }
}

private extension CGFloat {
  func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
    Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
  }
}

extension View {
  @ViewBuilder
  fileprivate func characterHero(_ namespace: Namespace.ID?, isSource: Bool) -> some View {
    if let namespace {
      matchedGeometryEffect(id: "sessionCharacterHero", in: namespace, isSource: isSource)
    } else {
      self
    }
  }
}

struct CharacterSpeechOverlay: View {
  var token: Int
  var text: String
  var compact: Bool
  var holdDuration: TimeInterval = 2.7
  var restPoseActive: Bool = false
  var popAnchor: UnitPoint = .bottomLeading

  @State private var visible = false
  @State private var scale: CGFloat = 0.2
  @State private var rotation = -12.0
  @State private var opacity = 0.0
  @State private var playID = 0

  var body: some View {
    Group {
      if visible {
        ComicSpeechBubble(line: text, compact: compact)
          .scaleEffect(scale, anchor: popAnchor)
          .rotationEffect(.degrees(rotation), anchor: popAnchor)
          .opacity(opacity)
      }
    }
    .allowsHitTesting(false)
    .task(id: token) {
      guard token > 0 else { return }
      await play()
    }
    .onChange(of: restPoseActive) { _, active in
      guard text == CharacterSpeechLine.logSet, !active, visible else { return }
      Task { await dismiss() }
    }
  }

  @MainActor
  private func play() async {
    playID += 1
    let id = playID
    visible = true
    scale = 0.12
    rotation = 12
    opacity = 1
    withAnimation(.spring(response: 0.36, dampingFraction: 0.46)) {
      scale = 1
      rotation = 0
    }
    let hold = max(0.45, holdDuration - 0.32)
    try? await Task.sleep(for: .seconds(hold))
    guard id == playID else { return }
    await dismiss()
  }

  @MainActor
  private func dismiss() async {
    playID += 1
    let id = playID
    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
      scale = 0.08
      rotation = -14
      opacity = 0
    }
    try? await Task.sleep(for: .milliseconds(320))
    guard id == playID else { return }
    visible = false
  }
}

struct ComicSpeechBubble: View {
  var line: String
  var compact: Bool = false

  var body: some View {
    let fontSize: CGFloat = compact ? 9 : 13
    let tailW: CGFloat = compact ? 8 : 11
    let tailH: CGFloat = compact ? 12 : 16

    HStack(alignment: .center, spacing: 0) {
      ComicBubbleTail()
        .fill(Color.white)
        .frame(width: compact ? 12 : 16, height: compact ? 8 : 11)
        .rotationEffect(.degrees(90))
        .frame(width: tailW, height: tailH)
        .offset(x: 1)

      Text(line)
        .font(.system(size: fontSize, weight: .black))
        .foregroundStyle(.black)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, compact ? 6 : 10)
        .padding(.vertical, compact ? 5 : 8)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
    .accessibilityLabel(line.replacingOccurrences(of: "\n", with: " "))
  }
}

private struct ComicBubbleTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX * 0.55, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    path.closeSubpath()
    return path
  }
}

struct CharacterGIFArt: View {
  var name: String

  var body: some View {
    Color.clear
      .overlay {
        AnimatedGIFView(name: name)
      }
      .clipped()
  }
}

private struct CharacterGIFClip {
  var frames: [CGImage]
  var delays: [TimeInterval]
  var duration: TimeInterval

  var frameInterval: TimeInterval {
    max(0.05, delays.min() ?? 0.1)
  }

  func frameIndex(at timeline: TimeInterval) -> Int {
    guard frames.count > 1, duration > 0 else { return 0 }
    var remaining = timeline.truncatingRemainder(dividingBy: duration)
    if remaining < 0 { remaining += duration }
    for (index, delay) in delays.enumerated() {
      if remaining < delay { return index }
      remaining -= delay
    }
    return frames.count - 1
  }
}

private final class CharacterGIFCache {
  static let shared = CharacterGIFCache()
  private var cache: [String: CharacterGIFClip] = [:]

  func clip(named name: String) -> CharacterGIFClip? {
    if let cached = cache[name] { return cached }
    guard let url = Bundle.main.url(forResource: name, withExtension: "gif"),
          let data = try? Data(contentsOf: url),
          let clip = Self.clip(from: data) else { return nil }
    cache[name] = clip
    return clip
  }

  private static func clip(from data: Data) -> CharacterGIFClip? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    var frames: [CGImage] = []
    var delays: [TimeInterval] = []
    var duration: Double = 0
    for index in 0..<count {
      guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
      let delay = frameDelay(source: source, index: index)
      duration += delay
      frames.append(downscaleIfNeeded(cgImage))
      delays.append(delay)
    }
    guard !frames.isEmpty else { return nil }
    return CharacterGIFClip(frames: frames, delays: delays, duration: max(duration, 0.1))
  }

  private static func downscaleIfNeeded(_ image: CGImage) -> CGImage {
    #if os(watchOS)
    let maxWidth = 240
    guard image.width > maxWidth else { return image }
    let height = max(1, Int((Double(image.height) / Double(image.width)) * Double(maxWidth)))
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
      data: nil,
      width: maxWidth,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return image }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: maxWidth, height: height))
    return context.makeImage() ?? image
    #else
    return image
    #endif
  }

  private static func frameDelay(source: CGImageSource, index: Int) -> Double {
    let fallback = 0.1
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
          let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
      return fallback
    }
    let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
    let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
    let delay = unclamped ?? clamped ?? fallback
    return delay < 0.02 ? fallback : delay
  }
}

#if os(iOS)
private struct AnimatedGIFView: UIViewRepresentable {
  let name: String

  func makeUIView(context: Context) -> UIImageView {
    let view = UIImageView()
    view.contentMode = .scaleAspectFill
    view.clipsToBounds = true
    view.animationRepeatCount = 0
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    apply(name, to: view)
    return view
  }

  func updateUIView(_ uiView: UIImageView, context: Context) {
    apply(name, to: uiView)
  }

  private func apply(_ name: String, to view: UIImageView) {
    guard view.accessibilityIdentifier != name else { return }
    view.accessibilityIdentifier = name
    guard let clip = CharacterGIFCache.shared.clip(named: name) else {
      view.image = nil
      view.animationImages = nil
      return
    }
    let images = clip.frames.map { UIImage(cgImage: $0) }
    view.image = images.first
    if images.count > 1 {
      view.animationImages = images
      view.animationDuration = clip.duration
      view.startAnimating()
    } else {
      view.animationImages = nil
    }
  }
}
#else
private struct AnimatedGIFView: View {
  let name: String

  var body: some View {
    if let clip = CharacterGIFCache.shared.clip(named: name), let first = clip.frames.first {
      TimelineView(.animation(minimumInterval: clip.frameInterval, paused: clip.frames.count < 2)) { context in
        let index = clip.frameIndex(at: context.date.timeIntervalSinceReferenceDate)
        Image(decorative: clip.frames.indices.contains(index) ? clip.frames[index] : first, scale: 1, orientation: .up)
          .resizable()
          .scaledToFill()
      }
    } else {
      Rectangle()
        .fill(Color(white: 0.72))
    }
  }
}
#endif
