import ImageIO
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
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
  /// Default / fallback log-set line.
  static let logSet = "AW YEAH"
  /// Add a line here to take a turn when logging a set.
  static let logSetLines = [
    logSet,
    "HELL YEAH",
    "uuuuuuuuu",
    "AJDSAIJDNC",
    "Let's go!",
    "UFS",
  ]
  static let liftPrompt = "LIFT! LIFT! LIFT!"

  static func nextLogSetLine() -> String {
    logSetLines.randomElement() ?? logSet
  }

  static func isLogSetLine(_ text: String) -> Bool {
    logSetLines.contains(text)
  }
}

enum CharacterArt {
  static let placeholder = "CharacterPlaceholder"
  /// These follow the character's `EvolutionStage`.
  static var home: String { EvolutionStage.current.homeAsset }
  static var rest: String { restPoses[0] }
  /// Idle pose while the rest timer is still running. Back to `home` when it ends.
  static var resting: String { EvolutionStage.current.restingAsset }
  /// Log-set burst, taking turns. Never empty.
  static var restPoses: [String] { EvolutionStage.current.liftAssets }
  /// Bench press etc. — wider than the standing poses. Keep the list tiny.
  private static let wideRestPoses: Set<String> = ["CharacterRest3"]
  /// Native aspect of CharacterRest3 (width / height).
  private static let wideRestPoseAspect: CGFloat = 1119.0 / 1007.0

  static func isWideRestPose(_ name: String) -> Bool {
    wideRestPoses.contains(name)
  }

  /// Stage frame width so a wide pose fills height like Home under aspect-fit.
  static func sessionArtWidth(for name: String?, height: CGFloat, defaultWidth: CGFloat) -> CGFloat {
    if let name, let aspect = EvolutionArt.aspect(named: name) { return height * aspect }
    guard let name, isWideRestPose(name) else { return defaultWidth }
    return height * wideRestPoseAspect
  }

  /// Canvas aspect of each session GIF, so every pose can share one height.
  static func sessionCanvasAspect(for name: String?) -> CGFloat? {
    switch name {
    case "CharacterHome": 536.0 / 800.0
    case "CharacterResting1": 1200.0 / 1307.0
    case "CharacterRest": 723.0 / 800.0
    case "CharacterRest2": 633.0 / 786.0
    case "CharacterRest3": wideRestPoseAspect
    default: name.flatMap(EvolutionArt.aspect)
    }
  }

  static func sessionStageWidth(for name: String?, height: CGFloat, fallback: CGFloat) -> CGFloat {
    guard let aspect = sessionCanvasAspect(for: name) else { return fallback }
    return height * aspect
  }
  static let stageBackground = "SessionRingBackground"
  /// Add a name here when a new scene ships in both asset catalogs.
  static let workoutScenes = [
    stageBackground,
    "WorkoutSceneThailand",
    "WorkoutSceneAmsterdam",
  ]

  private static var restPoseCursor = 0

  static func nextRestPose() -> String {
    let name = restPoses[restPoseCursor % restPoses.count]
    restPoseCursor += 1
    return name
  }

  static func randomWorkoutScene() -> String {
    workoutScenes.randomElement() ?? stageBackground
  }
  static let restBurstDuration: TimeInterval = 10
  /// Session Log Set pose — short burst, then the resting pose until the timer ends.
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
      || name == "CharacterHome"
      || name == "CharacterResting1"
      || EvolutionStage.chicken.liftAssets.contains(name)
      || EvolutionArt.contains(name)
  }

  static var hasRestGIF: Bool {
    Bundle.main.url(forResource: "CharacterRest", withExtension: "gif") != nil
  }

  /// Finish-celebration art. Uses CharacterCelebrate when the GIF ships,
  /// otherwise falls back to the strongest available session pose.
  static var celebrateAsset: String {
    if celebratesWithEvolvedPose { return rest }
    if Bundle.main.url(forResource: "CharacterCelebrate", withExtension: "gif") != nil {
      return "CharacterCelebrate"
    }
    return sessionAsset(for: 4)
  }

  /// The evolved poses are full bodies, so they need `fit` where the ring scene fills the frame.
  static var celebratesWithEvolvedPose: Bool { EvolutionStage.current.drawn != .chicken }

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
  /// Watch session card: hide the name so a control can sit in that slot.
  var showsName: Bool = true
  /// Watch character art height. Default matches the session hero.
  var stageHeight: CGFloat = 110
  /// Scene behind the character. One pick for the whole workout.
  var stageBackground: String = CharacterArt.stageBackground
  /// Log-set pose for this rest. Picked once when the timer starts.
  var restPose: String = CharacterArt.rest
  /// Stats ink on the rest pager. Nil keeps the hero card white-on-black.
  var statsInk: Color? = nil
  /// Morphs the phone art into the floating bubble while the card is off-screen.
  var heroNamespace: Namespace.ID? = nil
  var heroCollapsed: Bool = false

  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var showingRestPose = false
  @State private var dismissedResting = false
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
    .onChange(of: restStartedAt) { _, _ in
      dismissedResting = false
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

  @ViewBuilder
  private var watchPage: some View {
    if showsLiveStats {
      watchSessionCard
    } else {
      watchPreviewCard
    }
  }

  /// Ring background + transparent home GIF + HP, full width of the page.
  private var watchCharacterStage: some View {
    ZStack {
      Image(stageBackground)
        .resizable()
        .scaledToFill()

      CharacterGIFArt(name: watchStageGIF, fit: true)
        .scaleEffect(CharacterArt.isWideRestPose(watchStageGIF) ? 0.72 : 0.45)
        .offset(y: 10)
    }
    .frame(maxWidth: .infinity)
    .frame(height: stageHeight)
    .clipped()
    .contentShape(Rectangle())
    .onTapGesture {
      guard isShowingResting else { return }
      dismissRestingPose()
    }
    .overlay(alignment: .bottomLeading) {
      watchHPBar
        .padding(.leading, 10)
        .padding(.bottom, 6)
        .allowsHitTesting(false)
    }
    .overlay {
      Rectangle()
        .strokeBorder(Color.black, lineWidth: 2)
        .allowsHitTesting(false)
    }
  }

  private var isShowingResting: Bool {
    !showingRestPose && restStartedAt != nil && !dismissedResting
  }

  private func dismissRestingPose() {
    dismissedResting = true
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    #if os(watchOS)
    WKInterfaceDevice.current().play(.failure)
    #else
    UINotificationFeedbackGenerator().notificationOccurred(.error)
    #endif
  }

  private var watchHPBar: some View {
    let barWidth: CGFloat = 12
    let barHeight: CGFloat = stageHeight * 72 / 110
    let inset: CGFloat = 2
    return VStack(spacing: 3) {
      GeometryReader { geo in
        let innerW = max(0, geo.size.width - inset * 2)
        let innerMaxH = max(0, geo.size.height - inset * 2)
        let fillH = innerMaxH * max(0.04, shownFraction)
        ZStack(alignment: .bottom) {
          RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(.black)
          RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(Color.brandYellow)
            .frame(width: innerW, height: fillH)
            .padding(.horizontal, inset)
            .padding(.bottom, inset)
        }
      }
      .frame(width: barWidth, height: barHeight)

      Text("HP")
        .qsFont(8, weight: .black)
        .foregroundStyle(.white)
    }
  }

  private var watchStageGIF: String {
    if showingRestPose { return restPose }
    if isShowingResting { return CharacterArt.resting }
    return CharacterArt.home
  }

  private var watchCardName: some View {
    Text(name.uppercased())
      .qsFont(20, weight: .black)
      .fontDesign(.rounded)
      .foregroundStyle(.white)
      .lineLimit(2)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity)
  }

  private var watchPreviewCard: some View {
    VStack(spacing: 4) {
      watchCharacterStage
      watchCardName
    }
    .frame(maxWidth: .infinity)
    .accessibilityLabel("Character")
  }

  private var watchSessionCard: some View {
    VStack(spacing: showsName ? 10 : 4) {
      if let onEnd {
        endButton(action: onEnd)
      }

      watchCharacterStage

      watchSessionStats

      if showsName {
        watchCardName
      }
    }
    .frame(maxWidth: .infinity)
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
      watchStatDivider
      watchStat(label: "BPM", value: bpmText)
        .debugHeartRateZoneControl(hkManager)
      watchStatDivider
      watchStat(label: "KCAL", value: watchCalorieText)
    }
  }

  private var watchStatInk: Color { statsInk ?? .white }

  private var watchStatDivider: some View {
    Rectangle()
      .fill(watchStatInk.opacity(0.35))
      .frame(width: 1)
      .padding(.vertical, 2)
  }

  private func watchStat(label: String, value: String) -> some View {
    VStack(spacing: 1) {
      Text(label)
        .qsFont(9, weight: .bold)
        .tracking(0.8)
        .foregroundStyle(watchStatInk.opacity(0.7))
      Text(value)
        .qsNumberFont(13, weight: .black)
        .monospacedDigit()
        .foregroundStyle(watchStatInk)
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity)
  }

  private var displayedImageName: String {
    showingRestPose ? CharacterArt.rest : progress.imageName
  }

  private var speechHoldDuration: TimeInterval {
    if CharacterSpeechLine.isLogSetLine(speechText) {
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
    let barHeight: CGFloat = style == .watch ? 14 : 32
    let insetY: CGFloat = 4
    let insetX: CGFloat = 2
    return HStack(spacing: 8) {
      Text("HP")
        .qsFont(style == .watch ? 12 : 15, weight: .black)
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
        .qsFont(style == .watch ? 13 : 18, weight: .black)
        .foregroundStyle(.black)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
      Text("\(progress.completedSets)/\(max(progress.totalSets, 0)) SETS")
        .qsFont(style == .watch ? 10 : 12, weight: .bold)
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
      titleFont: .headline.weight(.bold),
      action: action
    )
    .lineLimit(1)
    .minimumScaleFactor(0.75)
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
        .qsFont(style == .watch ? 9 : 13, weight: .bold)
      Text(text)
        .qsNumberFont(style == .watch ? 13 : 15)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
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
          .qsFont(11, weight: .bold)
        Text(bpmText)
          .qsNumberFont(13)
          .monospacedDigit()
          .lineLimit(1)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(.black)
      .debugHeartRateZoneControl(hkManager)

      Text(name.uppercased())
        .qsFont(15, weight: .black)
        .foregroundStyle(.black)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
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
    if CharacterSpeechLine.isLogSetLine(speechText) {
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
        .qsFont(10, weight: .black)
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
  /// A held tap releases as a tap too; without this the zone would climb back
  /// up right after it was walked down.
  @State private var lastStepDownAt = Date.distantPast

  func body(content: Content) -> some View {
    if cyclingEnabled {
      content
        .contentShape(Rectangle())
        .onTapGesture {
          guard Date().timeIntervalSince(lastStepDownAt) > 0.5 else { return }
          manager.cycleDebugHeartRateZone(by: 1)
        }
        .onLongPressGesture(minimumDuration: 0.45) {
          lastStepDownAt = Date()
          manager.cycleDebugHeartRateZone(by: -1)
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
      guard CharacterSpeechLine.isLogSetLine(text), !active, visible else { return }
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
        .qsFont(compact ? 11 : 18, weight: .black)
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
    let fontSize: CGFloat = compact ? 11 : 16
    let tailW: CGFloat = compact ? 12 : 18
    let tailH: CGFloat = compact ? 22 : 32

    VStack(alignment: .leading, spacing: compact ? -4 : -6) {
      Text(line.replacingOccurrences(of: "\n", with: " "))
        .font(.system(size: fontSize, weight: .black))
        .foregroundStyle(.black)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.vertical, compact ? 6 : 10)
        .background(Color.white, in: Capsule())

      Image("HomeSpeechTail")
        .resizable()
        .renderingMode(.template)
        .foregroundStyle(.white)
        .scaledToFit()
        .frame(width: tailW, height: tailH)
        .padding(.leading, compact ? 12 : 18)
        .offset(y: compact ? -2 : -4)
    }
    .accessibilityLabel(line.replacingOccurrences(of: "\n", with: " "))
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

/// The character standing, at the stage it has reached. Swaps on its own when the stage changes.
struct CharacterHomeArt: View {
  @AppStorage(AppPreferenceKey.evolutionStage) private var stage = 0
  @AppStorage(AppPreferenceKey.debugEvolutionStage) private var debugStage: Int?

  var body: some View {
    let name = CharacterArt.home
    CharacterGIFArt(name: name, fit: true)
      .id(name)
  }
}

/// Poster plus full frames, off the main thread. Safe to call when a screen opens.
func prewarmCharacterGIFs(_ names: [String]) async {
  let unique = Array(Set(names.filter { !$0.isEmpty }))
  await Task.detached(priority: .userInitiated) {
    await CharacterGIFCache.shared.prewarm(unique)
  }.value
}

func prewarmWorkoutCharacterGIFs(currentAsset: String?) {
  var names = [CharacterArt.home, CharacterArt.resting] + CharacterArt.restPoses
  if let currentAsset { names.append(currentAsset) }
  Task.detached(priority: .userInitiated) {
    await prewarmCharacterGIFs(names)
  }
}

func characterGIFDuration(named name: String) async -> TimeInterval {
  await CharacterGIFCache.shared.clip(named: name)?.duration ?? 1
}

private struct CharacterGIFClip: @unchecked Sendable {
  var frames: [CGImage]
  var delays: [TimeInterval]
  var duration: TimeInterval

  var frameInterval: TimeInterval {
    max(0.05, delays.min() ?? 0.1)
  }

  func frame(at elapsed: TimeInterval) -> CGImage? {
    guard let first = frames.first else { return nil }
    let index = frameIndex(at: elapsed)
    return frames.indices.contains(index) ? frames[index] : first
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

private struct GIFPoster: @unchecked Sendable {
  #if os(iOS)
  var image: UIImage
  init(image cgImage: CGImage) { image = UIImage(cgImage: cgImage) }
  #else
  var image: CGImage
  init(image cgImage: CGImage) { image = cgImage }
  #endif
}

/// Decoded GIFs. Posters are one frame, stored strongly, and readable on the
/// thread that creates the view. Full clips decode off the main thread.
private final class CharacterGIFCache: @unchecked Sendable {
  static let shared = CharacterGIFCache()
  private let lock = NSLock()
  private var clips: [String: CharacterGIFClip] = [:]
  private var posters: [String: GIFPoster] = [:]
  private static let decodeNow = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary

  func cachedPoster(named name: String) -> GIFPoster? {
    lock.lock()
    defer { lock.unlock() }
    return posters[name]
  }

  func loadPoster(named name: String) async -> GIFPoster? {
    if let cached = cachedPoster(named: name) { return cached }
    let made = await Task.detached(priority: .userInitiated) {
      Self.makePoster(named: name)
    }.value
    guard let made else { return nil }
    lock.lock()
    if let existing = posters[name] {
      lock.unlock()
      return existing
    }
    posters[name] = made
    lock.unlock()
    return made
  }

  func poster(named name: String) -> GIFPoster? {
    lock.lock()
    if let existing = posters[name] {
      lock.unlock()
      return existing
    }
    lock.unlock()
    guard let made = Self.makePoster(named: name) else { return nil }
    lock.lock()
    if let existing = posters[name] {
      lock.unlock()
      return existing
    }
    posters[name] = made
    lock.unlock()
    return made
  }

  func cachedClip(named name: String) -> CharacterGIFClip? {
    lock.lock()
    defer { lock.unlock() }
    return clips[name]
  }

  func clip(named name: String) async -> CharacterGIFClip? {
    if let cached = cachedClip(named: name) { return cached }
    let loaded = await Task.detached(priority: .userInitiated) {
      Self.load(named: name)
    }.value
    guard let loaded else { return nil }
    return store(loaded, named: name)
  }

  func prewarm(_ names: [String]) async {
    for name in names {
      _ = poster(named: name)
      _ = await clip(named: name)
    }
  }

  private func store(_ loaded: CharacterGIFClip, named name: String) -> CharacterGIFClip {
    lock.lock()
    defer { lock.unlock() }
    if posters[name] == nil, let first = loaded.frames.first {
      posters[name] = GIFPoster(image: first)
    }
    if let existing = clips[name] { return existing }
    clips[name] = loaded
    return loaded
  }

  private static func load(named name: String) -> CharacterGIFClip? {
    guard let url = gifURL(named: name),
          let data = try? Data(contentsOf: url) else { return nil }
    return clip(from: data, maxWidth: watchMaxWidth(for: name))
  }

  private static func makePoster(named name: String) -> GIFPoster? {
    guard let url = gifURL(named: name),
          let data = try? Data(contentsOf: url),
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeNow) else { return nil }
    return GIFPoster(image: downscaleIfNeeded(cgImage, maxWidth: watchMaxWidth(for: name)))
  }

  private static func gifURL(named name: String) -> URL? {
    EvolutionArt.url(named: name)
      ?? Bundle.main.url(forResource: name, withExtension: "gif")
      ?? Bundle.main.url(forResource: name, withExtension: "GIF")
  }

  /// Evolved canvases are square or wider, so they keep the 240 px height `CharacterHome` gets at 160 wide.
  private static func watchMaxWidth(for name: String) -> Int {
    EvolutionArt.aspect(named: name).map { max(160, Int($0 * 240)) } ?? 160
  }

  private static func clip(from data: Data, maxWidth: Int) -> CharacterGIFClip? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    #if os(watchOS)
    let step = max(1, Int((Double(count) / 12).rounded(.up)))
    #else
    let step = 1
    #endif
    var frames: [CGImage] = []
    var delays: [TimeInterval] = []
    var duration: Double = 0
    var index = 0
    while index < count {
      guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, decodeNow) else {
        index += step
        continue
      }
      let end = min(count, index + step)
      var delay = 0.0
      for sub in index..<end {
        delay += frameDelay(source: source, index: sub)
      }
      duration += delay
      frames.append(downscaleIfNeeded(cgImage, maxWidth: maxWidth))
      delays.append(delay)
      index += step
    }
    guard !frames.isEmpty else { return nil }
    return CharacterGIFClip(frames: frames, delays: delays, duration: max(duration, 0.1))
  }

  private static func downscaleIfNeeded(_ image: CGImage, maxWidth: Int) -> CGImage {
    #if os(watchOS)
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

/// The poster is in the first layout. It is removed after the animated frame
/// has had a turn to draw, so a transparent GIF does not ghost frame 0.
private struct AnimatedGIFView: View {
  let name: String
  var fit: Bool = false
  @State private var poster: GIFPoster?
  @State private var clip: CharacterGIFClip?
  @State private var startedAt: Date
  @State private var holdPoster = true

  init(name: String, fit: Bool = false) {
    self.name = name
    self.fit = fit
    #if os(watchOS)
    _poster = State(initialValue: CharacterGIFCache.shared.cachedPoster(named: name))
    #else
    _poster = State(initialValue: CharacterGIFCache.shared.poster(named: name))
    #endif
    _clip = State(initialValue: CharacterGIFCache.shared.cachedClip(named: name))
    _startedAt = State(initialValue: Date())
  }

  var body: some View {
    ZStack {
      if holdPoster, let poster {
        posterImage(poster)
      }
      if let clip {
        TimelineView(.animation(minimumInterval: playbackInterval(for: clip),
                                paused: clip.frames.count < 2)) { context in
          let elapsed = context.date.timeIntervalSince(startedAt)
          if let cgImage = clip.frame(at: elapsed) {
            cgImageView(cgImage)
          } else if let poster {
            posterImage(poster)
          }
        }
      }
    }
    .task(id: name) {
      if poster == nil {
        #if os(watchOS)
        poster = await CharacterGIFCache.shared.loadPoster(named: name)
        #else
        poster = CharacterGIFCache.shared.poster(named: name)
        #endif
      }
      if clip == nil {
        let loaded = await CharacterGIFCache.shared.clip(named: name)
        startedAt = Date()
        clip = loaded
        if poster == nil, let first = loaded?.frames.first {
          poster = GIFPoster(image: first)
        }
      }
      await Task.yield()
      holdPoster = false
    }
  }

  private func playbackInterval(for clip: CharacterGIFClip) -> TimeInterval {
    #if os(watchOS)
    max(clip.frameInterval, 0.15)
    #else
    clip.frameInterval
    #endif
  }

  @ViewBuilder
  private func posterImage(_ poster: GIFPoster) -> some View {
    #if os(iOS)
    Image(uiImage: poster.image)
      .resizable()
      .aspectRatio(contentMode: fit ? .fit : .fill)
    #else
    cgImageView(poster.image)
    #endif
  }

  private func cgImageView(_ cgImage: CGImage) -> some View {
    Image(decorative: cgImage, scale: 1, orientation: .up)
      .resizable()
      .aspectRatio(contentMode: fit ? .fit : .fill)
  }
}
