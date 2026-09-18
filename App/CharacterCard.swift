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
  static let liftPrompt = "LIFT! LIFT! LIFT!"
}

enum CharacterArt {
  static let placeholder = "CharacterPlaceholder"
  static let home = "CharacterHome"
  static let rest = "CharacterRest"
  static let restBurstDuration: TimeInterval = 10
  /// Session Log Set pose — short burst, then back to the idle GIF.
  static let sessionRestPoseDuration: TimeInterval = 3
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
      || name == home
      || name == rest
  }

  static var hasRestGIF: Bool {
    Bundle.main.url(forResource: rest, withExtension: "gif") != nil
  }

  /// Finish-celebration art. Uses CharacterCelebrate when the GIF ships,
  /// otherwise falls back to the strongest available session pose.
  static var celebrateAsset: String {
    if Bundle.main.url(forResource: "CharacterCelebrate", withExtension: "gif") != nil {
      return "CharacterCelebrate"
    }
    return sessionAsset(for: 4)
  }

  static func restBurstRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: restBurstDuration)
  }

  static func sessionRestPoseRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: sessionRestPoseDuration)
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
  var showsLiveStats: Bool = true
  /// Morphs the phone art into the floating bubble while the card is off-screen.
  var heroNamespace: Namespace.ID? = nil
  var heroCollapsed: Bool = false

  @EnvironmentObject private var hkManager: HealthKitManager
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
    .overlay(alignment: .topTrailing) {
      CharacterSpeechOverlay(
        token: startSpeechToken,
        text: speechText,
        compact: false,
        holdDuration: speechHoldDuration,
        restPoseActive: showingRestPose,
        popAnchor: .bottomLeading
      )
      .padding(.top, 22)
      .padding(.trailing, 14)
    }
  }

  private var watchPage: some View {
    VStack(spacing: 0) {
      art
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .overlay(alignment: .bottom) {
          hpRow
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }

      VStack(spacing: 6) {
        if showsLiveStats {
          watchSessionStats
        }
        Text(name.uppercased())
          .font(.system(size: 16, weight: .black))
          .foregroundStyle(.black)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity)
        if let onEnd {
          endButton(action: onEnd)
        }
      }
      .padding(8)
      .frame(maxWidth: .infinity)
      .background(Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255))
    }
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(Color.black, lineWidth: 2)
    }
    .overlay(alignment: .topTrailing) {
      CharacterSpeechOverlay(
        token: startSpeechToken,
        text: speechText,
        compact: true,
        holdDuration: speechHoldDuration,
        restPoseActive: showingRestPose,
        popAnchor: .bottomLeading
      )
      .padding(.top, 10)
    }
  }

  private var watchSessionStats: some View {
    HStack(spacing: 0) {
      watchStat(label: "TIME", value: watchElapsedText)
      watchStat(label: "BPM", value: bpmText)
      watchStat(label: "KCAL", value: watchCalorieText)
    }
  }

  private func watchStat(label: String, value: String) -> some View {
    VStack(spacing: 1) {
      Text(label)
        .font(.system(size: 9, weight: .bold))
        .tracking(0.8)
        .foregroundStyle(.black.opacity(0.7))
      Text(value)
        .font(.qsNumber(13, weight: .black))
        .monospacedDigit()
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity)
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
    QSGlassButton(
      title: style == .watch ? "End Session" : "End",
      systemImage: "xmark",
      tint: .red,
      ink: .black,
      controlSize: style == .watch ? .regular : .large,
      action: action
    )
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
    .debugHeartRateZoneControl(hkManager)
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

  private var watchCalorieText: String {
    guard let activeCalories, activeCalories.isFinite, activeCalories >= 0 else { return "--" }
    return "\(Int(min(activeCalories, 9_999).rounded(.towardZero)))"
  }

  private var watchElapsedText: String {
    guard let elapsed, elapsed.isFinite, elapsed >= 0 else { return "0:00" }
    let total = min(Int(elapsed.rounded(.towardZero)), 24 * 3600)
    let m = total / 60
    let s = total % 60
    return String(format: "%d:%02d", m, s)
  }
}

/// Mini Pokémon-style character card while the purple page card is off-screen
/// (or while rest is open — it sits on top of the rest panel).
struct CharacterFloatingBubble: View {
  var progress: CharacterProgress
  var name: String = CharacterDefaults.name
  var heartRate: Double?
  var zone: HeartRateZone?
  var restStartedAt: Date? = nil
  var heroNamespace: Namespace.ID? = nil
  var isLifted: Bool = false
  var startSpeechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start

  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var showingRestPose = false
  @State private var shownFraction: Double = 0
  @State private var wobble = false

  static let width: CGFloat = 148
  static let size: CGFloat = width

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      art
        .frame(maxWidth: .infinity)
        .frame(height: 118)
        .characterHero(heroNamespace, isSource: true)
        .clipped()
        .overlay {
          RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(Color.black, lineWidth: 2)
        }

      hpRow

      HStack(spacing: 4) {
        Image(systemName: "heart.fill")
          .font(.system(size: 11, weight: .bold))
        Text(bpmText)
          .font(.qsNumber(13))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .foregroundStyle(.black)
      .debugHeartRateZoneControl(hkManager)

      Text(name.uppercased())
        .font(.system(size: 15, weight: .black))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .padding(.horizontal, 10)
    .padding(.top, 10)
    .padding(.bottom, 16)
    .frame(width: Self.width, alignment: .top)
    .background(Color.brandYellow, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(Color.black, lineWidth: 2.5)
    }
    .overlay {
      holographicShine
    }
    .overlay(alignment: .topTrailing) {
      CharacterSpeechOverlay(
        token: startSpeechToken,
        text: speechText,
        compact: true,
        holdDuration: speechHoldDuration,
        restPoseActive: showingRestPose
      )
      .padding(.top, 8)
      .padding(.trailing, 6)
    }
    .rotation3DEffect(
      .degrees(isLifted ? 0 : (wobble ? 7 : -7)),
      axis: (x: 0.22, y: 1, z: 0.12),
      perspective: 0.7
    )
    .rotationEffect(.degrees(isLifted ? 0 : (wobble ? 1.8 : -1.8)))
    .shadow(
      color: .black.opacity(isLifted ? 0.55 : 0.38),
      radius: isLifted ? 26 : 16,
      y: isLifted ? 18 : 10
    )
    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .onAppear {
      shownFraction = progress.fraction
      withAnimation(.easeInOut(duration: 1.85).repeatForever(autoreverses: true)) {
        wobble = true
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
    .onChange(of: progress.fraction) { _, new in
      withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { shownFraction = new }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Character, \(progress.completedSets) of \(progress.totalSets) sets")
    .accessibilityHint("Tap to return to the character card")
  }

  private var holographicShine: some View {
    RoundedRectangle(cornerRadius: 10, style: .continuous)
      .fill(
        LinearGradient(
          colors: [
            .white.opacity(wobble ? 0.22 : 0.02),
            .clear,
            .white.opacity(wobble ? 0.04 : 0.18)
          ],
          startPoint: wobble ? .topLeading : .bottomTrailing,
          endPoint: wobble ? .bottomTrailing : .topLeading
        )
      )
      .allowsHitTesting(false)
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

  private var hpRow: some View {
    HStack(spacing: 5) {
      Text("HP")
        .font(.system(size: 10, weight: .black))
        .foregroundStyle(.black)
      RoundedRectangle(cornerRadius: 2, style: .continuous)
        .fill(.black)
        .frame(height: 10)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
              .fill(Color.white)
              .frame(width: max(6, geo.size.width * max(0.04, shownFraction)))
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

// DEBUG ONLY: tap BPM / rest timer to cycle zones when the lab toggle is on.
extension View {
  @ViewBuilder
  func debugHeartRateZoneControl(_ manager: HealthKitManager) -> some View {
#if DEBUG
    modifier(DebugHeartRateZoneTapModifier(manager: manager))
#else
    self
#endif
  }
}

#if DEBUG
private struct DebugHeartRateZoneTapModifier: ViewModifier {
  @ObservedObject var manager: HealthKitManager
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var cyclingEnabled = false

  func body(content: Content) -> some View {
    if cyclingEnabled {
      content
        .contentShape(Rectangle())
        .onTapGesture {
          // #region agent log
          QSAgentDebug.log(
            location: "DebugHeartRateZoneTapModifier",
            message: "debug target tapped",
            hypothesisId: "A"
          )
          // #endregion
          manager.cycleDebugHeartRateZone()
        }
    } else {
      content
    }
  }
}
#endif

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
  enum Style {
    case comic
    case homeTail
  }

  var token: Int
  var text: String
  var compact: Bool
  var holdDuration: TimeInterval = 2.7
  var restPoseActive: Bool = false
  var popAnchor: UnitPoint = .bottomLeading
  var style: Style = .comic

  @State private var visible = false
  @State private var scale: CGFloat = 0.2
  @State private var rotation = -12.0
  @State private var opacity = 0.0
  @State private var playID = 0

  var body: some View {
    Group {
      if visible {
        callout
          .scaleEffect(scale, anchor: popAnchor)
          .rotationEffect(.degrees(rotation), anchor: popAnchor)
          .opacity(opacity)
      }
    }
    .allowsHitTesting(false)
    .onChange(of: token) { _, newToken in
      guard newToken > 0 else { return }
      Task { await play() }
    }
    .onChange(of: restPoseActive) { _, active in
      guard text == CharacterSpeechLine.logSet, !active, visible else { return }
      Task { await dismiss() }
    }
  }

  @ViewBuilder
  private var callout: some View {
    switch style {
    case .comic:
      ComicSpeechBubble(line: text, compact: compact)
    case .homeTail:
      HomeSpeechCallout(line: text, compact: compact)
    }
  }

  @MainActor
  private func play() async {
    playID += 1
    let id = playID
    visible = true
    if style == .homeTail {
      scale = 0.94
      rotation = 3
      opacity = 0
      withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
        scale = 1
        rotation = 0
        opacity = 1
      }
    } else {
      scale = 0.12
      rotation = 12
      opacity = 1
      withAnimation(.spring(response: 0.36, dampingFraction: 0.46)) {
        scale = 1
        rotation = 0
      }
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
    if style == .homeTail {
      withAnimation(.easeOut(duration: 0.16)) {
        scale = 0.97
        rotation = -2
        opacity = 0
      }
      try? await Task.sleep(for: .milliseconds(160))
    } else {
      withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
        scale = 0.08
        rotation = -14
        opacity = 0
      }
      try? await Task.sleep(for: .milliseconds(320))
    }
    guard id == playID else { return }
    visible = false
  }
}

struct HomeSpeechCallout: View {
  var line: String
  var compact: Bool = false

  var body: some View {
    VStack(alignment: .trailing, spacing: compact ? -2 : 0) {
      Text(line.replacingOccurrences(of: "\n", with: " "))
        .font(.system(size: compact ? 11 : 18, weight: .black))
        .fontWidth(.expanded)
        .foregroundStyle(.white)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: true, vertical: true)

      Image("HomeSpeechTail")
        .resizable()
        .scaledToFit()
        .frame(width: compact ? 10 : 14, height: compact ? 18 : 27)
        .offset(x: compact ? -6 : -12, y: compact ? 0 : 2)
    }
    .accessibilityLabel(line.replacingOccurrences(of: "\n", with: " "))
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
  /// True keeps the native aspect ratio (no crop) — used by the finish celebration.
  var fit: Bool = false

  var body: some View {
    Color.clear
      .overlay {
        AnimatedGIFView(name: name, fit: fit)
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
  var fit: Bool = false

  func makeUIView(context: Context) -> UIImageView {
    let view = UIImageView()
    view.contentMode = fit ? .scaleAspectFit : .scaleAspectFill
    view.clipsToBounds = true
    view.isOpaque = false
    view.backgroundColor = .clear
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
  var fit: Bool = false

  var body: some View {
    if let clip = CharacterGIFCache.shared.clip(named: name), let first = clip.frames.first {
      TimelineView(.animation(minimumInterval: clip.frameInterval, paused: clip.frames.count < 2)) { context in
        let index = clip.frameIndex(at: context.date.timeIntervalSinceReferenceDate)
        let image = Image(decorative: clip.frames.indices.contains(index) ? clip.frames[index] : first, scale: 1, orientation: .up)
          .resizable()
        if fit {
          image.scaledToFit()
        } else {
          image.scaledToFill()
        }
      }
    } else {
      Rectangle()
        .fill(Color(white: 0.72))
    }
  }
}
#endif
