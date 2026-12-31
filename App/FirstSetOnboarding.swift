import SwiftUI
import UIKit

// The first minute in the app: one real set on the workout's own screen, with its own dial,
// HP bar and buttons. The weight and reps picked here start the routine.

enum FirstSetStep {
  case hero, set, rest, buzz, watch

  var hasSets: Bool { self == .set || self == .rest || self == .buzz }
}

struct FirstSetOnboarding: View {
  private static let restSeconds = 8
  private static let calm = 115.0
  private static let wild = 155.0

  /// Without a paired Watch, the step about it is left out.
  var hasWatch: Bool
  /// Where the face is on the next screen. Once there, the character flies to it.
  var landing: CGRect?
  /// Leaves for the next screen, with the set if one was logged.
  var onLeave: (SetTarget?) -> Void
  /// The next screen is alone now.
  var onLanded: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  @State private var step = FirstSetStep.hero
  @State private var dial = BensoletaDial()
  @State private var target = SetTarget(reps: 10, weightKg: 20, restSeconds: 90)
  /// A number was changed by hand.
  @State private var isTouched = false
  @State private var isLogged = false
  @State private var isAsking = false
  @State private var line = ""

  @State private var restStartedAt: Date?
  @State private var secondsLeft = Self.restSeconds
  @State private var shakes = 0.0

  @State private var watchRun = 0
  @State private var bpm = Self.calm
  @State private var beats = 0
  /// From 0 to 1 while the colour goes from the Watch to the button.
  @State private var pour: CGFloat = 0
  @State private var isPoured = false
  @State private var isLit = false
  @State private var faceFrame = CGRect.zero
  @State private var buttonFrame = CGRect.zero

  @State private var isLeaving = false
  @State private var flight: CGFloat = 0
  @State private var stageOpacity = 1.0

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }
  private var startWeightKg: Double {
    system == .metric ? 20 : WeightFormatting.kgValue(display: 45, system: .imperial)
  }
  private var weightText: String {
    let value = WeightFormatting.displayValue(kg: target.weightKg, system: system)
    return "\(BensoletaStyle.weight(value)) \(system == .metric ? "kg" : "lb")"
  }
  private var load: String { "\(target.reps) × \(weightText)" }
  private var spring: Animation? { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.43, dampingFraction: 0.86) }
  private var zone: HeartRateZone { FirstSetHeart.zone(bpm) }

  var body: some View {
    GeometryReader { geo in
      let metrics = FirstSetMetrics(
        width: geo.size.width,
        height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom,
        // Without the navigation bar, which goes away before the character does.
        topInset: StatusBarAppearance.windowTopInset,
        bottomInset: geo.safeAreaInsets.bottom
      )
      let top = metrics.top(step)
      ZStack(alignment: .top) {
        Color.black.opacity(isLeaving ? 0 : 1)

        stage(metrics, top)
          .contentShape(.rect)
          .onTapGesture { dial.close() }
          .zIndex(isLeaving ? 3 : 0)

        sets(metrics)
          .offset(y: top + BensoletaMetrics.gap + (isLeaving ? metrics.height - top : 0))

        bar(metrics)
          .offset(y: isLeaving ? 140 : 0)
      }
      .frame(width: metrics.width, height: metrics.height, alignment: .top)
      .overlayPreferenceValue(BensoletaDialAnchors.self) {
        BensoletaDialOverlay(dial: dial, anchors: $0)
      }
      .coordinateSpace(.named(BensoletaDialOverlay.space))
      .modifier(FirstSetShake(shakes: shakes))
      .ignoresSafeArea()
      .onChange(of: landing) { _, landing in
        if let landing, isLeaving { fly(to: landing) }
      }
    }
    .toolbar {
      if step != .hero {
        ToolbarItem(placement: .topBarLeading) {
          Button("Back", systemImage: "chevron.backward", action: back)
            .disabled(isAsking)
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        Button("Skip", action: leave)
          .disabled(isAsking)
      }
    }
    .navigationBarTitleDisplayMode(.inline)
    .environment(dial)
    // Two numbers share a row, as in the workout.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .task {
      target.weightKg = startWeightKg
      await prewarmCharacterGIFs([FirstSetStage.bench, CharacterArt.home, CharacterArt.resting, FirstSetStage.lift])
    }
    .task(id: HintCue(step: step, isTouched: isTouched, open: dial.open)) { await hint() }
    .task(id: restStartedAt) { await rest() }
    .task(id: WatchCue(isOn: step == .watch && !isLeaving, run: watchRun)) {
      guard step == .watch, !isLeaving else { return }
      async let beating: Void = beat()
      async let climbing: Void = climb()
      _ = await (beating, climbing)
    }
    .onChange(of: dial.open) { _, open in numberOpened(open) }
  }

  // MARK: Windows

  private func stage(_ metrics: FirstSetMetrics, _ top: CGFloat) -> some View {
    FirstSetStage(
      metrics: metrics,
      top: top,
      // On the next screen he stands.
      asset: step == .hero && !isLeaving ? FirstSetStage.bench : CharacterArt.home,
      restStartedAt: isLeaving ? nil : restStartedAt,
      isResting: !isLeaving && (step == .rest || step == .watch),
      setsDone: step == .hero || step == .set ? 0 : 0.5,
      line: isLeaving ? "" : NumberHint.shared.line ?? line,
      showsTitle: step == .hero && !isLeaving
    )
    .modifier(FirstSetFlight(
      progress: flight,
      from: metrics.scene(top),
      size: CGSize(width: metrics.width, height: top),
      to: landing ?? .zero
    ))
    .opacity(stageOpacity)
  }

  private func sets(_ metrics: FirstSetMetrics) -> some View {
    ZStack(alignment: .top) {
      if step.hasSets {
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            Text("BENCH PRESS")
              .font(.system(size: 40, weight: .black).width(.compressed))
              .padding(.top, 6)
              .padding(.horizontal, 16)
              .frame(height: 64)
              .accessibilityLabel("Bench press")
              .accessibilityAddTraits(.isHeader)
            row(0)
            row(1)
            Rectangle()
              .fill(BensoletaStyle.divider)
              .frame(height: 1)
            if dial.open == nil {
              words
                .transition(.opacity)
            }
          }
          .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: dial.open)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollDisabled(dial.open != nil)
        .frame(height: max(0, metrics.setsHeight(step)))
        .dialWindow()
        .transition(.opacity)
      } else if step == .watch {
        watch(metrics)
          .transition(.opacity)
      }
    }
    .foregroundStyle(.white)
    .frame(width: metrics.width, height: metrics.height, alignment: .top)
    .background(BensoletaStyle.windowFill)
    .clipShape(.rect(
      topLeadingRadius: BensoletaMetrics.corner,
      topTrailingRadius: BensoletaMetrics.corner,
      style: .continuous
    ))
  }

  private func row(_ index: Int) -> some View {
    let isNow = step == .set && index == 0
    return BensoletaSetRow(
      item: BensoletaSet(
        id: .working(index),
        phase: isNow ? .next : index == 0 ? .done : .later,
        target: target
      ),
      exerciseName: "Bench Press",
      isOpen: false,
      isShort: true,
      onToggle: {},
      actions: BensoletaActions(
        select: { _ in }, addSet: {}, addWarmup: {},
        edit: { _, new in change(new) },
        copyDown: { _ in }, copyNumber: { _ in }, undoSet: { _ in }, remove: { _ in },
        rename: { _ in }, saveNote: { _ in }
      )
    )
    .allowsHitTesting(isNow)
  }

  private var words: some View {
    let (title, note): (String, String) = switch step {
    case .rest: ("Breathe. We’ll buzz you.", "No staring at the clock.")
    case .buzz: ("That was the buzz.", "Want it with the phone in your pocket?")
    default: isTouched
      ? ("Good. Now log it.", "Your \(weightText) goes into your routine.")
      : ("Your first set. For real.", "The weight you pick goes into your routine.")
    }
    return VStack(alignment: .leading, spacing: 6) {
      FirstSetWords(title: title, note: note)
      if step == .buzz {
        Button("Not now", action: afterBuzz)
          .font(.subheadline.weight(.semibold))
          .buttonStyle(.plain)
          .frame(minHeight: 44)
          .contentShape(.rect)
          .disabled(isAsking)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20)
    .padding(.top, 20)
    .id(title)
    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 9)), removal: .identity))
  }

  // MARK: Watch

  private func watch(_ metrics: FirstSetMetrics) -> some View {
    VStack(spacing: 0) {
      FirstSetWords(title: "Your heart picks the colour.", note: "Same set, on your wrist.", alignment: .center)
        .padding(.horizontal, 20)
        .padding(.top, 20)
      Button { watchRun += 1 } label: {
        FirstSetWatch(
          bpm: Int(bpm.rounded()),
          zone: zone,
          isPoured: isPoured,
          next: load,
          beats: beats,
          faceFrame: $faceFrame
        )
      }
      .buttonStyle(.plain)
      .scaleEffect(metrics.watchScale)
      .frame(width: 206 * metrics.watchScale, height: 246 * metrics.watchScale)
      .padding(.top, 16)
      .accessibilityLabel("Play the Watch again")
      .accessibilityValue("\(zone.title)")
    }
  }

  // MARK: Main button

  private func bar(_ metrics: FirstSetMetrics) -> some View {
    ZStack {
      switch step {
      case .hero:
        BensoletaMainButton(title: "Continue") { go(.set) }
      case .set:
        BensoletaMainButton(title: "Log Set", systemImage: "play.fill", detail: load, action: log)
      case .rest:
        FirstSetRestButton(secondsLeft: secondsLeft) { finishRest() }
      case .buzz:
        BensoletaMainButton(title: "Buzz me", tint: .brand, ink: .white, action: ask)
      case .watch:
        FirstSetPourButton(
          color: zone.restColor,
          ink: zone.badgeForeground,
          face: faceFrame.offsetBy(dx: -buttonFrame.minX, dy: -buttonFrame.minY),
          pour: pour,
          isPouring: isPoured && !isLit,
          isLit: isLit,
          beats: beats,
          action: leave
        )
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { buttonFrame = $0 }
      }
    }
    .frame(height: BensoletaMetrics.buttonHeight)
    .allowsHitTesting(!isLeaving)
    .dialBar()
    .padding(.horizontal, 16)
    .padding(.bottom, metrics.buttonBottom)
    .frame(height: metrics.height, alignment: .bottom)
  }

  // MARK: Steps

  private func go(_ next: FirstSetStep) {
    dial.close()
    line = next == .buzz ? CharacterSpeechLine.liftPrompt : ""
    if next == .set || next == .hero { isLogged = false }
    if next != .rest { restStartedAt = nil }
    if next != .buzz { RestHaptics.stop() }
    pour = 0
    isPoured = false
    isLit = false
    bpm = Self.calm
    withAnimation(spring) { step = next }
    if next == .buzz { buzz() }
  }

  private func back() {
    introHaptic(.light)
    switch step {
    case .hero: break
    case .set: go(.hero)
    case .rest, .buzz: go(.set)
    case .watch: go(.buzz)
    }
  }

  private func leave() {
    guard !isLeaving else { return }
    dial.close()
    introHaptic(.light)
    onLeave(isLogged || isTouched ? target : nil)
    guard !reduceMotion else {
      withAnimation(.easeInOut(duration: 0.25)) {
        isLeaving = true
        stageOpacity = 0
      } completion: { onLanded() }
      return
    }
    withAnimation(.timingCurve(0.5, 0, 0.8, 0.4, duration: 0.42)) { isLeaving = true }
    if let landing { fly(to: landing) }
  }

  private func fly(to landing: CGRect) {
    guard !reduceMotion, flight == 0 else { return }
    withAnimation(.timingCurve(0.5, 0, 0.15, 1, duration: 0.72)) { flight = 1 }
    withAnimation(.linear(duration: 0.14).delay(0.62)) { stageOpacity = 0 } completion: { onLanded() }
  }

  // MARK: The number

  private struct HintCue: Equatable {
    var step: FirstSetStep
    var isTouched: Bool
    var open: BensoletaNumber?
  }

  private func hint() async {
    guard step == .set, !isTouched else { return }
    if dial.open != nil {
      try? await Task.sleep(for: .milliseconds(500))
      if !Task.isCancelled { dial.hop() }
      return
    }
    try? await Task.sleep(for: .milliseconds(800))
    while !Task.isCancelled {
      await NumberHint.shared.show("TOO EASY? TAP THE \(system == .metric ? "KG" : "LB")", reduceMotion: reduceMotion)
    }
  }

  private func numberOpened(_ open: BensoletaNumber?) {
    guard step == .set else { return }
    guard open == nil else {
      line = isTouched ? "" : "UP IS MORE"
      return
    }
    if isTouched { line = target.weightKg > startWeightKg ? "OH, LOOK AT YOU" : "LET’S LIFT, CHAMP!" }
  }

  private func change(_ new: SetTarget) {
    guard new != target else { return }
    target = new
    isTouched = true
    line = ""
  }

  // MARK: Rest

  private func log() {
    introHaptic(.heavy)
    isLogged = true
    secondsLeft = Self.restSeconds
    go(.rest)
    line = CharacterSpeechLine.logSet
    restStartedAt = .now
  }

  private func rest() async {
    guard let start = restStartedAt else { return }
    let end = start.addingTimeInterval(TimeInterval(Self.restSeconds))
    while secondsLeft > 0 {
      let wait = end.timeIntervalSinceNow - Double(secondsLeft - 1)
      try? await Task.sleep(for: .seconds(max(0.01, wait)))
      guard !Task.isCancelled else { return }
      let left = max(0, Int(end.timeIntervalSinceNow.rounded(.up)))
      // The same taps as in a real rest.
      if left < secondsLeft { RestHaptics.playCountdown(left) }
      secondsLeft = left
      if Date.now.timeIntervalSince(start) >= CharacterArt.sessionRestPoseDuration { line = "" }
    }
    finishRest()
  }

  private func finishRest() {
    guard step == .rest else { return }
    go(.buzz)
  }

  /// The one that ends every rest in the workout.
  private func buzz() {
    RestHaptics.playLift()
    if !reduceMotion {
      withAnimation(.linear(duration: 0.6)) { shakes += 1 }
    }
  }

  private func ask() {
    guard !isAsking else { return }
    isAsking = true
    Task {
      await AppPermissions.requestNotifications()
      isAsking = false
      afterBuzz()
    }
  }

  private func afterBuzz() {
    guard step == .buzz else { return }
    if hasWatch { go(.watch) } else { leave() }
  }

  // MARK: Heart

  private struct WatchCue: Equatable {
    var isOn: Bool
    var run: Int
  }

  /// The heartbeat of the first onboarding, at the BPM on screen.
  private func beat() async {
    let motion = OnboardingMotion()
    while !Task.isCancelled {
      IntroHeartPulse.play(intensity: motion.hapticMaster, gap: motion.lubDubGap)
      beats += 1
      try? await Task.sleep(for: .seconds(60 / bpm))
    }
  }

  /// The heart speeds up, each zone brings its colour, and the last one jumps into the button.
  private func climb() async {
    func pause(_ seconds: Double) async -> Bool {
      try? await Task.sleep(for: .seconds(seconds))
      return !Task.isCancelled
    }
    pour = 0
    isPoured = false
    isLit = false
    bpm = Self.calm
    guard await pause(0.9) else { return }
    for index in 1...8 {
      guard await pause(0.33) else { return }
      let before = zone
      withAnimation(.easeInOut(duration: 0.4)) {
        bpm = Self.calm + (Self.wild - Self.calm) * Double(index) / 8
      }
      if zone != before { introHaptic(.rigid, intensity: 1) }
    }
    guard await pause(1.1) else { return }
    withAnimation(.easeInOut(duration: 0.4)) { isPoured = true }
    if !reduceMotion {
      withAnimation(.linear(duration: FirstSetPour.duration)) { pour = 1 }
      guard await pause(FirstSetPour.duration) else { return }
    }
    introHaptic(.heavy)
    withAnimation(.easeOut(duration: 0.2)) { isLit = true }
    while await pause(1.5) {
      bpm = Self.wild + Double(Int.random(in: -3...3))
    }
  }
}

// MARK: - Sizes

/// Where things sit, scaled from a 390 × 844 screen.
struct FirstSetMetrics: Equatable {
  var width: CGFloat
  /// The whole screen, safe areas included.
  var height: CGFloat
  var topInset: CGFloat
  var bottomInset: CGFloat

  var scale: CGFloat { min(1.15, max(0.7, height / 844)) }
  var buttonBottom: CGFloat { max(16, bottomInset) }
  /// The button with the room around it.
  private var buttonRoom: CGFloat { BensoletaMetrics.buttonGap + BensoletaMetrics.buttonHeight + buttonBottom }

  private var half: CGFloat {
    // The title, two sets, the words and Not now.
    let sets = 304 + buttonRoom
    return max(topInset + 180, min(396 * scale, height - BensoletaMetrics.gap - sets)).rounded()
  }
  private var small: CGFloat {
    let watch = 339 + buttonRoom
    return max(topInset + 150, min(330 * scale, height - BensoletaMetrics.gap - watch)).rounded()
  }
  /// The sets start right under the screen.
  private var full: CGFloat { height + BensoletaMetrics.gap }

  /// Height of the character's window.
  func top(_ step: FirstSetStep) -> CGFloat {
    switch step {
    case .hero: full
    case .set, .rest, .buzz: half
    case .watch: small
    }
  }

  /// What is left for the sets over the button.
  func setsHeight(_ step: FirstSetStep) -> CGFloat {
    height - top(step) - BensoletaMetrics.gap - buttonRoom
  }

  var watchScale: CGFloat {
    let room = height - small - BensoletaMetrics.gap - buttonRoom - 93
    return min(1.1, max(0.6, room / 246))
  }

  struct Scene {
    var characterSize: CGFloat
    var characterTop: CGFloat
    /// Where the feet are. The art leaves 23 pt of every 300 under them.
    var floor: CGFloat
    var sceneHeight: CGFloat
    /// 1 on the first screen, 0 from half the screen down.
    var hero: CGFloat

    var sceneWidth: CGFloat { sceneHeight * 1800 / 2159 }
    /// The drawn floor sits at 76% of the scenes.
    var sceneTop: CGFloat { floor - sceneHeight * 0.763 }
    /// The HP bar and the balloon wait for the sets.
    var details: CGFloat { min(1, max(0, 1 - hero * 3)) }
  }

  func scene(_ top: CGFloat) -> Scene {
    func mix(_ from: CGFloat, _ to: CGFloat, _ part: CGFloat) -> CGFloat { from + (to - from) * part }
    let share: CGFloat = 1 - 23 / 300
    let hero = min(1, max(0, (top - half) / (full - half)))
    let less = min(1, max(0, (half - top) / max(1, half - small)))

    let halfTop = topInset + 54, halfSize = (half - halfTop - 70) / share
    let smallTop = topInset + 23, smallSize = (small - smallTop - 66) / share
    let heroTop = topInset + 71 * scale, heroSize = min(width * 0.9, 350 * scale)

    let size = top < half ? mix(halfSize, smallSize, less) : mix(halfSize, heroSize, hero)
    let characterTop = top < half ? mix(halfTop, smallTop, less) : mix(halfTop, heroTop, hero)
    let floor = characterTop + size * share
    let sceneHeight = max(
      width * 2159 / 1800,
      floor / 0.763,
      mix((top - floor) / 0.237, 800 * scale, hero * hero * hero)
    )
    return Scene(characterSize: size, characterTop: characterTop, floor: floor, sceneHeight: sceneHeight, hero: hero)
  }
}

// MARK: - Character

/// The character's window. Follows its height on every frame.
private struct FirstSetStage: View, Animatable {
  static let bench = "CharacterRest3"
  static var lift: String { CharacterArt.restPoses.first ?? CharacterArt.home }
  /// Drawn once at this size and scaled, so the GIF is not laid out on every frame.
  private static let artSize: CGFloat = 300

  var metrics: FirstSetMetrics
  var top: CGFloat
  var asset: String
  var restStartedAt: Date?
  var isResting: Bool
  var setsDone: CGFloat
  var line: String
  var showsTitle: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isLifting = false
  /// Stays in the balloon while it goes back in.
  @State private var spokenLine = ""
  @State private var isSpeaking = false

  var animatableData: CGFloat {
    get { top }
    set { top = newValue }
  }

  var body: some View {
    let scene = metrics.scene(top)
    ZStack(alignment: .top) {
      Ellipse()
        .fill(.black.opacity(0.3))
        .frame(width: scene.characterSize * 0.567, height: scene.characterSize * 0.067)
        .offset(y: scene.floor - scene.characterSize * 0.034)

      SessionCharacterStage(
        characterAsset: asset,
        restStartedAt: restStartedAt,
        restTimerActive: isResting,
        restPose: Self.lift,
        speechText: "",
        hp: setsDone,
        height: Self.artSize,
        showsHPBar: false,
        characterDrop: 0,
        matchesAssetAspect: true
      )
      // One pose at a time. A fade would show two of him.
      .transaction { $0.animation = nil }
      .scaleEffect(scene.characterSize / Self.artSize, anchor: .top)
      .offset(y: scene.characterTop)
      .allowsHitTesting(false)

      LinearGradient(
        stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black, location: 0.42)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: min(top, 430 * metrics.scale))
      .frame(height: top, alignment: .bottom)
      .opacity(scene.hero)

      SessionHPBar(progress: setsDone, barHeight: 130 * min(1, metrics.scale))
        // Keeps the white HP label readable over light scenes.
        .shadow(color: .black, radius: 0.8)
        .shadow(color: .black.opacity(0.8), radius: 0.8)
        .padding(.leading, 14)
        .padding(.bottom, 18)
        .frame(width: metrics.width, height: top, alignment: .bottomLeading)
        .opacity(scene.details)

      // Beside the head, held by the tip of the tail at the mouth.
      Color.clear
        .frame(width: 1, height: 1)
        .overlay(alignment: .bottomLeading) {
          CharacterSpeechBalloon(
            line: spokenLine,
            isOut: isSpeaking,
            tail: .side,
            tailLength: 18,
            textWidth: metrics.width / 2 - 94
          )
          .alignmentGuide(.leading) { $0.width * SpeechBalloonTail.side.spot }
          .accessibilityHidden(!isSpeaking)
        }
        .position(
          x: metrics.width / 2 + scene.characterSize * 0.13,
          // Never under Skip, also on a small screen.
          y: max(metrics.topInset + 112, scene.characterTop + scene.characterSize * 0.22)
        )
        .opacity(scene.details)

      if showsTitle {
        Text("LESS PHONE.\nMORE LIFTING.")
          .font(.system(size: 60, weight: .black).width(.compressed))
          .lineHeight(.exact(points: 56))
          .lineLimit(2)
          .minimumScaleFactor(0.6)
          .foregroundStyle(.white)
          .accessibilityLabel("Less phone. More lifting.")
          .accessibilityAddTraits(.isHeader)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 20)
          .padding(.bottom, BensoletaMetrics.gap + metrics.buttonBottom + BensoletaMetrics.buttonHeight + 24)
          .frame(height: top, alignment: .bottom)
          .transition(.opacity)
      }
    }
    .frame(width: metrics.width, height: top, alignment: .top)
    // Wider than the screen, so it goes behind instead of setting the width.
    .background(alignment: .top) {
      Image(decorative: "WorkoutSceneThailand")
        .resizable()
        .frame(width: scene.sceneWidth, height: scene.sceneHeight)
        .scaleEffect(isLifting ? 1.07 : 1, anchor: UnitPoint(x: 0.5, y: 0.82))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: isLifting)
        .offset(y: scene.sceneTop)
    }
    .background(.black)
    .clipShape(.rect(
      bottomLeadingRadius: BensoletaMetrics.corner,
      bottomTrailingRadius: BensoletaMetrics.corner,
      style: .continuous
    ))
    .task(id: line) {
      // Lets the tap's own quick animation go first, or it replaces the balloon's.
      try? await Task.sleep(for: .seconds(0.15))
      guard !Task.isCancelled else { return }
      if !line.isEmpty { spokenLine = line }
      isSpeaking = !line.isEmpty
    }
    .task(id: restStartedAt) {
      guard let remaining = CharacterArt.sessionRestPoseRemaining(since: restStartedAt) else {
        isLifting = false
        return
      }
      isLifting = true
      try? await Task.sleep(for: .seconds(remaining))
      isLifting = false
    }
  }
}

/// Takes the window to the face on the next screen, and closes it around its square.
private struct FirstSetFlight: ViewModifier, Animatable {
  var progress: CGFloat
  var from: FirstSetMetrics.Scene
  var size: CGSize
  /// The avatar, in the same coordinates as the window.
  var to: CGRect

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func body(content: Content) -> some View {
    let scale = 289 / max(1, from.characterSize)
    let start = CGPoint(x: size.width / 2, y: from.characterTop)
    let end = CGPoint(x: to.midX, y: to.minY)
    // The yellow square, as it is on the window before it shrinks.
    let square = CGRect(
      x: start.x - 36 / scale,
      y: start.y + 65 / scale,
      width: 72 / scale,
      height: 68 / scale
    )
    content
      .mask {
        FirstSetCutout(square: square, progress: progress)
      }
      .scaleEffect(1 + (scale - 1) * progress, anchor: .topLeading)
      .offset(x: (end.x - start.x * scale) * progress, y: (end.y - start.y * scale) * progress)
  }
}

private struct FirstSetCutout: Shape {
  var square: CGRect
  var progress: CGFloat

  func path(in rect: CGRect) -> Path {
    func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * progress }
    let cut = CGRect(
      x: mix(rect.minX, square.minX),
      y: mix(rect.minY, square.minY),
      width: mix(rect.width, square.width),
      height: mix(rect.height, square.height)
    )
    return Path(roundedRect: cut, cornerRadius: progress == 0 ? 0 : mix(BensoletaMetrics.corner, 4), style: .continuous)
  }
}

/// The screen shakes with the phone, once for each whole number.
private struct FirstSetShake: ViewModifier, Animatable {
  var shakes: Double

  var animatableData: Double {
    get { shakes }
    set { shakes = newValue }
  }

  func body(content: Content) -> some View {
    let part = shakes - shakes.rounded(.down)
    content.offset(x: 6 * sin(part * .pi * 16) * (1 - part))
  }
}

// MARK: - Words

private struct FirstSetWords: View {
  var title: String
  var note: String
  var alignment = HorizontalAlignment.leading

  var body: some View {
    VStack(alignment: alignment, spacing: 6) {
      Text(title)
        .font(.system(size: 26, weight: .heavy))
        .tracking(-0.3)
        .accessibilityAddTraits(.isHeader)
      BensoletaStyle.text(
        note,
        font: .system(size: 16),
        digits: .system(size: 16, weight: .semibold, design: .rounded)
      )
      .foregroundStyle(BensoletaStyle.secondary)
    }
    .multilineTextAlignment(alignment == .center ? .center : .leading)
    .fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: - Buttons

/// The workout's rest button, with a rest too short to be worth changing.
private struct FirstSetRestButton: View {
  var secondsLeft: Int
  var onSkip: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 0) {
      Button(action: onSkip) {
        Label("Breathe like crazy for", systemImage: "forward.fill")
          .qsFont(15, weight: .bold)
          .lineLimit(1)
          .minimumScaleFactor(0.65)
          .foregroundStyle(Color.brand)
          .padding(.horizontal, 10)
          .frame(maxWidth: .infinity, minHeight: 40)
          .background(.white, in: .capsule)
          .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Skip rest")

      Text(String(format: "0:%02d", secondsLeft))
        .qsNumberFont(24, weight: .black)
        .monospacedDigit()
        .contentTransition(.numericText(countsDown: true))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: secondsLeft)
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .accessibilityLabel("Rest left, \(secondsLeft) seconds")
    }
    .padding(.leading, 6)
    .frame(maxHeight: .infinity)
    .background(Color.brand, in: .capsule)
  }
}

/// White until the colour of the Watch falls in. Then it beats with the heart.
private struct FirstSetPourButton: View {
  var color: Color
  var ink: Color
  /// The Watch's screen, measured from this button.
  var face: CGRect
  var pour: CGFloat
  var isPouring: Bool
  var isLit: Bool
  var beats: Int
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      ZStack {
        Text("Next").opacity(isLit ? 0 : 1)
        Text("LET’S LIFT!").opacity(isLit ? 1 : 0)
      }
      .font(.system(size: 18, weight: .heavy))
      .foregroundStyle(isLit ? ink : .black)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        if isPouring {
          FirstSetPour(from: face, progress: pour).fill(color)
        }
      }
      .background(isLit ? color : .white, in: .capsule)
      .contentShape(.capsule)
    }
    .buttonStyle(TilePressStyle())
    .accessibilityLabel(isLit ? "Let’s lift" : "Next")
    .modifier(FirstSetBeat(beats: beats, size: isLit ? 1.035 : 1))
  }
}

/// The colour on its way: the screen of the Watch, a pill, a ball, and then the whole button.
private struct FirstSetPour: Shape {
  static let duration = 1.25

  var from: CGRect
  var progress: CGFloat

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let middle = rect.midX
    func ball(_ y: CGFloat) -> CGRect { CGRect(x: middle - 24, y: y, width: 48, height: 48) }
    let soft = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.4, y: 0), endControlPoint: UnitPoint(x: 0.15, y: 1))
    let stops: [(at: CGFloat, box: CGRect, curve: UnitCurve)] = [
      (0, from, soft),
      (0.3, CGRect(x: middle - 66, y: -148, width: 132, height: 60), soft),
      (0.52, ball(-74), .bezier(startControlPoint: UnitPoint(x: 0.5, y: 0), endControlPoint: UnitPoint(x: 0.9, y: 0.5))),
      (0.68, ball(rect.midY - 24), .bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.9), endControlPoint: UnitPoint(x: 0.3, y: 1))),
      (1, rect, .linear)
    ]
    let index = min(stops.count - 2, stops.lastIndex { $0.at <= progress } ?? 0)
    let start = stops[index], end = stops[index + 1]
    let part = start.curve.value(at: Double((progress - start.at) / (end.at - start.at)))
    func mix(_ side: (CGRect) -> CGFloat) -> CGFloat { side(start.box) + (side(end.box) - side(start.box)) * part }
    let box = CGRect(x: mix(\.minX), y: mix(\.minY), width: mix(\.width), height: mix(\.height))
    let radius = min(box.width, box.height) / 2
    return Path(roundedRect: box, cornerRadius: min(47, radius), style: .continuous)
  }
}

/// Lub-dub, once for each beat.
private struct FirstSetBeat: ViewModifier {
  var beats: Int
  var size: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : beats) { view, scale in
      view.scaleEffect(scale)
    } keyframes: { _ in
      KeyframeTrack {
        CubicKeyframe(size, duration: 0.09)
        CubicKeyframe(1, duration: 0.08)
        CubicKeyframe(1 + (size - 1) * 0.3, duration: 0.09)
        CubicKeyframe(1, duration: 0.1)
      }
    }
  }
}

// MARK: - Watch

enum FirstSetHeart {
  /// The zones of the first onboarding: three even steps, and the fourth from 152.
  static func zone(_ bpm: Double) -> HeartRateZone {
    switch bpm {
    case 152...: .four
    case (115 + 37.0 * 2 / 3)...: .three
    case (115 + 37.0 / 3)...: .two
    default: .one
    }
  }
}

/// The rest screen of the Watch app, drawn.
private struct FirstSetWatch: View {
  var bpm: Int
  var zone: HeartRateZone
  /// The colour left for the button.
  var isPoured: Bool
  var next: String
  var beats: Int
  @Binding var faceFrame: CGRect

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var ink: Color { isPoured ? zone.restColor : zone.badgeForeground }

  var body: some View {
    face
      .frame(width: 180, height: 220)
      .background(isPoured ? .black : zone.restColor, in: .rect(cornerRadius: 47, style: .continuous))
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { faceFrame = $0 }
      .padding(7)
      .background(.black, in: .rect(cornerRadius: 54, style: .continuous))
      .padding(6)
      .background(Color(red: 58 / 255, green: 58 / 255, blue: 64 / 255), in: .rect(cornerRadius: 60, style: .continuous))
      .background(alignment: .topTrailing) {
        // The crown.
        RoundedRectangle(cornerRadius: 5, style: .continuous)
          .fill(Color(red: 85 / 255, green: 86 / 255, blue: 93 / 255))
          .frame(width: 16, height: 38)
          .offset(x: 7, y: 62)
      }
      .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? .one : zone) { view, scale in
        view.scaleEffect(scale)
      } keyframes: { _ in
        KeyframeTrack {
          CubicKeyframe(1.045, duration: 0.15)
          CubicKeyframe(1, duration: 0.27)
        }
      }
      .contentShape(.rect(cornerRadius: 60, style: .continuous))
      .dynamicTypeSize(.large)
  }

  private var face: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 5) {
        chip(isDone: true)
        chip(isDone: false)
      }
      .padding(.leading, 5)

      HStack(alignment: .top, spacing: 6) {
        Text("\(bpm)")
          .font(.system(size: 54, weight: .black, design: .rounded))
          .monospacedDigit()
          .tracking(-2)
          .contentTransition(.numericText())
        Image(systemName: "heart.fill")
          .font(.system(size: 26, weight: .black))
          .padding(.top, 13)
          .modifier(FirstSetBeat(beats: beats, size: 1.314))
      }
      .fixedSize()
      // Three digits never push the rest of the face aside.
      .frame(width: 149, alignment: .leading)
      .padding(.leading, 5)
      .frame(maxHeight: .infinity)

      BensoletaStyle.text(
        zone.title,
        font: .system(size: 18, weight: .black),
        digits: .system(size: 18, weight: .black, design: .rounded)
      )
      .padding(.leading, 5)
      BensoletaStyle.text(
        "Next \(next)",
        font: .system(size: 14, weight: .bold),
        digits: .system(size: 14, weight: .bold, design: .rounded)
      )
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .padding(.leading, 5)
      .padding(.top, 1)
      .padding(.bottom, 7)

      Text("Skip rest")
        .font(.system(size: 16, weight: .heavy))
        .foregroundStyle(isPoured ? .white : .black)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(isPoured ? BensoletaStyle.windowFill : .white, in: .capsule)
    }
    .padding(.horizontal, 13)
    .padding(.top, 26)
    .padding(.bottom, 12)
    .overlay(alignment: .topTrailing) {
      Text("10:09")
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .padding(.top, 10)
        .padding(.trailing, 26)
    }
    .foregroundStyle(ink)
  }

  private func chip(isDone: Bool) -> some View {
    BensoletaSetTile(item: BensoletaSet(
      id: .working(isDone ? 0 : 1),
      phase: isDone ? .done : .later,
      target: SetTarget(reps: 0, weightKg: 0, restSeconds: 0)
    ))
    .scaleEffect(24 / 34)
    .frame(width: 24, height: 24)
  }
}
