import CoreHaptics
import SwiftUI
import UIKit

enum IntroTitleMode: String, CaseIterable, Identifiable {
  case word = "Word"
  case letter = "Letter"
  case line = "Line"
  var id: String { rawValue }
}

enum IntroHapticStyle: String, CaseIterable, Identifiable {
  case soft, light, medium, rigid
  var id: String { rawValue }
  var label: String { rawValue.capitalized }
  var feedback: UIImpactFeedbackGenerator.FeedbackStyle {
    switch self {
    case .soft: .soft
    case .light: .light
    case .medium: .medium
    case .rigid: .rigid
    }
  }
}

struct IntroHapticEvent: Equatable {
  var enabled = true
  var intensity = 0.9
  var style: IntroHapticStyle = .soft
}

enum IntroHeartbeatHaptic: String, CaseIterable, Identifiable {
  case off = "Off"
  case zoneChange = "Zone change"
  case firstBeats = "First beats"
  case everyBeat = "Every beat"
  var id: String { rawValue }
}

/// Motion levers. Defaults are the current intro, so a slider at rest changes nothing.
struct OnboardingMotion: Equatable {
  var timeScale = 1.0
  var response = 0.45
  var dampingFraction = 0.82
  var panelResponse = 0.55
  var panelDampingFraction = 0.78
  var popResponse = 0.3
  var popDampingFraction = 0.6
  var exitSpeedRatio = 0.7
  var staggerDelay = 0.06
  var riseDistance = 12.0
  var entranceBlur = 6.0
  var entranceScale = 0.96
  var debounce = 0.35
  var titleSize = 64.0
  var titleLineHeight = 0.898
  var titleTracking = 0.0
  var wordStagger = 0.03
  var titleBlur = 10.649
  var titleRise = 12.206
  var titleMode: IntroTitleMode = .word
  var hapticMaster = 1.0
  var continueHaptic = IntroHapticEvent(style: .soft)
  var logSetHaptic = IntroHapticEvent(style: .rigid)
  var setCheckHaptic = IntroHapticEvent(style: .soft)
  var zoneChangeHaptic = IntroHapticEvent(intensity: 1, style: .rigid)
  var watchesHaptic = IntroHapticEvent(style: .soft)
  var getStartedHaptic = IntroHapticEvent(style: .rigid)
  var heartbeatHaptic: IntroHeartbeatHaptic = .everyBeat
  var heartbeatHapticBeats = 4.0
  var startBPM = 115.0
  var targetBPM = 155.0
  var zoneThreshold = 152.0
  var rampDelay = 0.8
  var rampDuration = 1.5
  var fluctuationRange = 3.0
  var fluctuationInterval = 1.5
  var lubScale = 1.314
  var dubScale = 1.027
  var lubDubGap = 0.245
  var zoneColorFade = 0.734
  var watchSlideDistance = 80.0
  var watchRotation = 40.0
  var watchStagger = 0.422
  /// Wait before the first watch slides in. 0 means they start with the screen.
  var watchDelay = 2.0
  /// Reps, weight, and rest screens light the field that step is about.
  var fieldHighlightRed = 0.0
  var fieldHighlightGreen = 1.0
  var fieldHighlightBlue = 0.631
  var fieldHighlightBrightness = 3.986
  var fieldHighlightOpacity = 0.556
  var fieldHighlightBorder = 2.169
  var showBounds = false
  var simulateReduceMotion = false

  static let defaults = OnboardingMotion()

  var scale: Double { min(2, max(0.1, timeScale)) }

  func scaled(_ seconds: Double) -> Double { seconds / scale }

  func curve(reduceMotion: Bool, panel: Bool = false) -> Animation {
    if reduceMotion { return .easeInOut(duration: scaled(0.25)) }
    let spring = panel ? panelResponse : response
    let damping = panel ? panelDampingFraction : dampingFraction
    return .spring(response: scaled(spring), dampingFraction: damping)
  }

  func exitCurve(reduceMotion: Bool, panel: Bool = false) -> Animation {
    if reduceMotion { return .easeInOut(duration: scaled(0.25 * exitSpeedRatio)) }
    let spring = (panel ? panelResponse : response) * exitSpeedRatio
    let damping = panel ? panelDampingFraction : dampingFraction
    return .spring(response: scaled(spring), dampingFraction: damping)
  }

  var pop: Animation {
    .spring(response: scaled(popResponse), dampingFraction: popDampingFraction)
  }

  func intensity(_ event: IntroHapticEvent) -> Double {
    guard event.enabled else { return 0 }
    return min(1, max(0, event.intensity * hapticMaster))
  }

  var titleLinePoints: Double { titleSize * titleLineHeight }

  var fieldHighlightColor: Color {
    Color(red: fieldHighlightRed, green: fieldHighlightGreen, blue: fieldHighlightBlue)
  }
}

/// Content the demo shows. Not written to a workout.
struct OnboardingDemo: Equatable {
  var autoplay = false
  var autoplayDelay = 1.5
  var showStepName = false
  var restSeconds = 60.0
  var countdownFrozen = false
  var startStep: IntroOnboardingStep = .hero
  /// Missing key means that page's button is on screen.
  var continueVisible: [Int: Bool] = [:]
  /// Seconds before the page advances on its own, used when its button is hidden.
  var continueAutoDelay: [Int: Double] = [:]

  static let defaults = OnboardingDemo()
  static let continueAutoFallback = 2.5

  func showsContinue(on step: IntroOnboardingStep) -> Bool {
    continueVisible[step.rawValue] ?? true
  }

  func continueDelay(on step: IntroOnboardingStep) -> Double {
    continueAutoDelay[step.rawValue] ?? Self.continueAutoFallback
  }
}

private struct OnboardingMotionKey: EnvironmentKey {
  static let defaultValue = OnboardingMotion.defaults
}

extension EnvironmentValues {
  var onboardingMotion: OnboardingMotion {
    get { self[OnboardingMotionKey.self] }
    set { self[OnboardingMotionKey.self] = newValue }
  }
}

enum IntroOnboardingStep: Int, CaseIterable, Identifiable {
  case hero
  case simple
  case reps
  case weight
  case rest
  case buzz
  case heartZone
  case watch

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .hero: "Less phone. More lifting."
    case .simple: "Here's the deal."
    case .reps: "Pick your reps"
    case .weight: "Pick your reps, your weight"
    case .rest: "… and how long you chill."
    case .buzz: "Breathe. We'll buzz you."
    case .heartZone: "Your heart zone picks the colour."
    case .watch: "Run the whole show from your watch!"
    }
  }

  var next: IntroOnboardingStep? {
    IntroOnboardingStep(rawValue: rawValue + 1)
  }

  var previous: IntroOnboardingStep? {
    IntroOnboardingStep(rawValue: rawValue - 1)
  }

  var labTitle: String {
    switch self {
    case .hero: "Hero"
    case .simple: "Simple"
    case .reps: "Reps"
    case .weight: "Weight"
    case .rest: "Rest"
    case .buzz: "Buzz"
    case .heartZone: "Heart zone"
    case .watch: "Watch"
    }
  }

  fileprivate var titleWords: [String] {
    title.split(separator: " ").map(String.init)
  }
}

/// Intro stage. Demo numbers stay in this view — nothing is written to a workout.
struct IntroOnboardingView: View {
  @Binding var motion: OnboardingMotion
  @Binding var demo: OnboardingDemo
  @Binding var step: IntroOnboardingStep
  var showsCloseButton = false
  var replayToken = 0
  var onClose: (() -> Void)?
  var onFinish: () -> Void = {}

  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  @Namespace private var ctaSpace
  @State private var titleWords: [IntroTitleWord]
  @State private var lockedUntil = Date.distantPast
  @State private var repsText = "12"
  @State private var weightText = "45"
  @State private var restSeconds = 60
  @State private var showRestPicker = false
  @State private var countdownEnd: Date?
  @State private var frozenAt: Date?
  @State private var bpm = 115
  @State private var bpmTarget = 115
  @State private var beat = 0
  @State private var heartOn = false
  @State private var heartBeatsPlayed = 0
  @State private var climbed = false
  @State private var finale: IntroFinalePhase = .sheet

  init(
    motion: Binding<OnboardingMotion>,
    demo: Binding<OnboardingDemo>,
    step: Binding<IntroOnboardingStep>,
    showsCloseButton: Bool = false,
    replayToken: Int = 0,
    onClose: (() -> Void)? = nil,
    onFinish: @escaping () -> Void = {}
  ) {
    _motion = motion
    _demo = demo
    _step = step
    self.showsCloseButton = showsCloseButton
    self.replayToken = replayToken
    self.onClose = onClose
    self.onFinish = onFinish
    _titleWords = State(initialValue: IntroTitleWord.words(for: step.wrappedValue, keeping: []))
    _restSeconds = State(initialValue: max(1, Int(demo.wrappedValue.restSeconds.rounded())))
    let start = Int(motion.wrappedValue.startBPM.rounded())
    _bpm = State(initialValue: start)
    _bpmTarget = State(initialValue: start)
  }

  private var reduced: Bool { systemReduceMotion || motion.simulateReduceMotion }

  private var sheetZone: HeartRateZone? {
    bpm >= Int(motion.zoneThreshold.rounded()) ? .four : nil
  }

  /// Walks zones 1 → 4 across the climb so each colour gets a beat. Zone 4 lands with the sheet.
  private var climbZone: HeartRateZone {
    let start = motion.startBPM
    let threshold = motion.zoneThreshold.rounded()
    if Double(bpm) >= threshold { return .four }
    guard threshold > start else { return .one }
    let fraction = (Double(bpm) - start) / (threshold - start)
    let index = 1 + min(2, max(0, Int(floor(fraction * 3))))
    return HeartRateZone(rawValue: index) ?? .one
  }

  private var showsRestSheet: Bool {
    step == .buzz || step == .heartZone || step == .watch
  }

  var body: some View {
    introColumn
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.black.ignoresSafeArea())
    .ignoresSafeArea(.keyboard)
    .overlay(alignment: .bottom) { restDock }
    .overlay { introDevChrome }
    .sheet(isPresented: $showRestPicker) {
      RestDurationPickerSheet(seconds: restSeconds) { value in
        restSeconds = value
        demo.restSeconds = Double(value)
        if countdownEnd != nil, !demo.countdownFrozen {
          countdownEnd = Date().addingTimeInterval(TimeInterval(max(1, value)))
        }
      }
    }
    .environment(\.onboardingMotion, motion)
    .preferredColorScheme(.dark)
    .task {
      await prewarmCharacterGIFs([CharacterArt.resting, "CharacterRest3"])
    }
    .onAppear(perform: syncLiveSteps)
    .onChange(of: step) { old, new in
      titleWords = IntroTitleWord.words(for: new, keeping: titleWords)
      if new == .watch, old != .watch { play(motion.watchesHaptic) }
      syncLiveSteps()
    }
    .onChange(of: demo.restSeconds) { _, new in
      restSeconds = max(1, Int(new.rounded()))
      if countdownEnd != nil, !demo.countdownFrozen {
        countdownEnd = Date().addingTimeInterval(TimeInterval(restSeconds))
      }
    }
    .onChange(of: demo.countdownFrozen) { _, frozen in
      frozenAt = frozen ? Date() : nil
    }
    .onChange(of: motion.startBPM) { _, new in
      guard !climbed else { return }
      let value = Int(new.rounded())
      bpm = value
      bpmTarget = value
    }
    .onDisappear { heartOn = false }
    .task(id: heartOn) {
      guard heartOn else { return }
      heartBeatsPlayed = 0
      await runHeart()
    }
    .task(id: finaleRunID) {
      await runFinale()
    }
    .task(id: autoplayID) {
      guard demo.autoplay, step != .watch else { return }
      try? await Task.sleep(for: .seconds(motion.scaled(demo.autoplayDelay)))
      guard !Task.isCancelled, demo.autoplay else { return }
      advance()
    }
    .task(id: continueAutoID) {
      guard !demo.showsContinue(on: step) else { return }
      try? await Task.sleep(for: .seconds(motion.scaled(demo.continueDelay(on: step))))
      guard !Task.isCancelled, !demo.showsContinue(on: step) else { return }
      autoAdvance()
    }
  }

  private var autoplayID: String {
    "\(step.rawValue)-\(demo.autoplay)-\(demo.autoplayDelay)-\(motion.timeScale)"
  }

  private var continueAutoID: String {
    "\(step.rawValue)-\(demo.showsContinue(on: step))-\(demo.continueDelay(on: step))-\(motion.timeScale)"
  }

  private var finaleRunID: String {
    "\(step.rawValue)-\(step == .watch && demo.showsContinue(on: step))"
  }

  /// Watch step: the orange sheet rises into a pill, shrinks to a ball, drops into the button, and fills it.
  private func runFinale() async {
    guard step == .watch, demo.showsContinue(on: .watch) else {
      guard finale != .sheet else { return }
      withAnimation(motion.curve(reduceMotion: reduced, panel: true)) { finale = .sheet }
      return
    }
    guard finale == .sheet else { return }
    if reduced {
      withAnimation(.easeInOut(duration: motion.scaled(0.3))) { finale = .lit }
      return
    }
    let beats: [(IntroFinalePhase, Animation, Double)] = [
      (.pill, .spring(response: motion.scaled(0.5), dampingFraction: 0.82), 0.6),
      (.ball, .spring(response: motion.scaled(0.38), dampingFraction: 0.74), 0.42),
      (.drop, .spring(response: motion.scaled(0.34), dampingFraction: 0.52), 0.14),
    ]
    for (phase, animation, hold) in beats {
      withAnimation(animation) { finale = phase }
      try? await Task.sleep(for: .seconds(motion.scaled(hold)))
      if Task.isCancelled { return }
    }
    introHaptic(.rigid, intensity: min(1, 0.85 * motion.hapticMaster))
    try? await Task.sleep(for: .seconds(motion.scaled(0.12)))
    if Task.isCancelled { return }
    withAnimation(.spring(response: motion.scaled(0.3), dampingFraction: 0.78)) { finale = .spread }
    try? await Task.sleep(for: .seconds(motion.scaled(0.34)))
    if Task.isCancelled { return }
    finale = .lit
  }

  private func syncLiveSteps() {
    if step.rawValue >= IntroOnboardingStep.buzz.rawValue, countdownEnd == nil {
      countdownEnd = Date().addingTimeInterval(TimeInterval(max(1, restSeconds)))
    }
    let wasOn = heartOn
    heartOn = step == .heartZone || step == .watch
    if heartOn, !wasOn { climbed = step != .heartZone }
  }

  private var introColumn: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .topLeading) {
        ForEach(IntroOnboardingStep.allCases) { step in
          IntroTitleMeasure(sentence: step.title)
            .opacity(0)
            .accessibilityHidden(true)
        }
        IntroTitle(words: titleWords, sentence: step.title, reduceMotion: reduced)
      }
      .frame(maxWidth: .infinity, alignment: .topLeading)
      .padding(.horizontal, 24)
      .padding(.top, 12)
      .introBounds(motion.showBounds, .yellow)

      IntroWorkoutStage(
        step: step,
        reduceMotion: reduced,
        replayToken: replayToken,
        repsText: $repsText,
        weightText: $weightText,
        restSeconds: restSeconds,
        bpm: bpm,
        zone: climbZone,
        beat: beat,
        onEditRest: editRest
      )
      .padding(.top, 24)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

      IntroCTA(
        step: step,
        showsContinue: demo.showsContinue(on: step),
        zone: sheetZone,
        countdownEnd: countdownEnd,
        restSeconds: restSeconds,
        namespace: ctaSpace,
        onContinue: continueStep,
        onLogSet: logSet,
        onNext: nextStep
      )
    }
  }

  private var restDock: some View {
    Group {
      if showsRestSheet {
        IntroRestDock(
          fill: sheetZone?.restColor ?? .brand,
          ink: sheetZone?.usesDarkForeground == true ? .black : .white,
          buttonInk: sheetZone?.usesDarkForeground == true ? .black : (sheetZone?.restColor ?? .brand),
          countdownEnd: countdownEnd,
          frozenAt: frozenAt,
          restSeconds: restSeconds,
          showBounds: motion.showBounds,
          fade: motion.scaled(motion.zoneColorFade),
          tickSeconds: !heartOn && frozenAt == nil,
          title: step == .watch ? "LET'S LIFT!" : "Next",
          phase: finale,
          beat: beat,
          reduceMotion: reduced,
          showsButton: demo.showsContinue(on: step),
          action: nextStep
        )
        .frame(maxWidth: .infinity)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
  }

  private func editRest() {
    play(motion.continueHaptic)
    showRestPicker = true
  }

  private func continueStep() {
    play(motion.continueHaptic)
    advance()
  }

  private func nextStep() {
    play(step == .watch ? motion.getStartedHaptic : motion.continueHaptic)
    advance()
  }

  private var introDevChrome: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        if step.previous != nil {
          Button(action: retreat) {
            Image(systemName: "chevron.left")
              .font(.system(size: 15, weight: .bold))
              .foregroundStyle(.white)
              .frame(width: 32, height: 32)
              .background(.white.opacity(0.16), in: Circle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Back")
        }

        if demo.showStepName {
          Text(step.labTitle)
            .font(.system(.caption, design: .monospaced).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.white.opacity(0.16), in: Capsule())
            .allowsHitTesting(false)
        }

        Spacer(minLength: 0)
          .allowsHitTesting(false)

        if showsCloseButton {
          Button {
            play(motion.continueHaptic)
            (onClose ?? onFinish)()
          } label: {
            Image(systemName: "xmark")
              .font(.system(size: 15, weight: .bold))
              .foregroundStyle(.white)
              .frame(width: 32, height: 32)
              .background(.white.opacity(0.16), in: Circle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Close")
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 4)

      Spacer(minLength: 0)
        .allowsHitTesting(false)
    }
  }

  private func advance() {
    guard Date() >= lockedUntil else { return }
    guard let next = step.next else {
      if step == .watch { onFinish() }
      return
    }
    move(to: next)
  }

  /// Scheduled page change. Skips the tap debounce, which would swallow a short delay.
  /// Plays the same haptic the hidden button would have played.
  private func autoAdvance() {
    switch IntroCTAKind(step) {
    case .logSet:
      play(motion.logSetHaptic)
      countdownEnd = Date().addingTimeInterval(TimeInterval(max(1, restSeconds)))
    case .resting(_, true):
      play(motion.getStartedHaptic)
    default:
      play(motion.continueHaptic)
    }
    guard let next = step.next else {
      if step == .watch { onFinish() }
      return
    }
    move(to: next)
  }

  private func retreat() {
    guard Date() >= lockedUntil, let previous = step.previous else { return }
    play(motion.continueHaptic)
    move(to: previous)
  }

  private func move(to destination: IntroOnboardingStep) {
    lockedUntil = Date().addingTimeInterval(motion.scaled(motion.debounce))
    let reshapes = IntroCTAKind(step) != IntroCTAKind(destination)
    let animation = reshapes
      ? motion.curve(reduceMotion: reduced, panel: true)
      : motion.exitCurve(reduceMotion: reduced)
    withAnimation(animation) {
      step = destination
    }
  }

  private func logSet() {
    play(motion.logSetHaptic)
    countdownEnd = Date().addingTimeInterval(TimeInterval(max(1, restSeconds)))
    if step == .rest {
      advance()
    }
  }

  private func play(_ event: IntroHapticEvent) {
    let amount = motion.intensity(event)
    guard amount > 0.01 else { return }
    introHaptic(event.style.feedback, intensity: amount)
  }

  private func runHeart() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await beatLoop() }
      group.addTask { await driftLoop() }
      group.addTask { await climbLoop() }
    }
  }

  private func beatLoop() async {
    while !Task.isCancelled {
      let snapshot = await MainActor.run { (bpm: bpm, motion: motion, played: heartBeatsPlayed) }
      await MainActor.run {
        beat += 1
        heartBeatsPlayed += 1
      }
      let shouldPulse: Bool
      switch snapshot.motion.heartbeatHaptic {
      case .everyBeat: shouldPulse = true
      case .firstBeats: shouldPulse = snapshot.played < Int(snapshot.motion.heartbeatHapticBeats.rounded())
      case .off, .zoneChange: shouldPulse = false
      }
      if shouldPulse {
        IntroHeartPulse.play(
          intensity: snapshot.motion.hapticMaster,
          gap: snapshot.motion.lubDubGap
        )
      }
      let interval = 60.0 / Double(max(snapshot.bpm, 40))
      try? await Task.sleep(for: .seconds(max(0.32, interval)))
    }
  }

  private func driftLoop() async {
    while !Task.isCancelled {
      let interval = await MainActor.run { motion.fluctuationInterval }
      let low = max(0.2, interval * 2 / 3)
      let high = max(low, interval * 4 / 3)
      try? await Task.sleep(for: .seconds(Double.random(in: low...high)))
      if Task.isCancelled { return }
      await MainActor.run {
        let span = max(0, Int(motion.fluctuationRange.rounded()))
        let delta = span == 0 ? 0 : Int.random(in: 1...span) * (Bool.random() ? 1 : -1)
        let next = min(bpmTarget + span, max(bpmTarget - span, bpm + delta))
        withAnimation(.easeInOut(duration: motion.scaled(0.35))) { bpm = next }
      }
    }
  }

  private func climbLoop() async {
    let shouldClimb = await MainActor.run { () -> Bool in
      guard step == .heartZone, !climbed else { return false }
      climbed = true
      return true
    }
    guard shouldClimb else { return }
    let wait = await MainActor.run { motion.scaled(motion.rampDelay) }
    try? await Task.sleep(for: .seconds(wait))
    let steps = 8
    for index in 1...steps {
      if Task.isCancelled { return }
      let slice = await MainActor.run { motion.scaled(motion.rampDuration) / Double(steps) }
      try? await Task.sleep(for: .seconds(slice))
      await MainActor.run {
        let start = Int(motion.startBPM.rounded())
        let target = Int(motion.targetBPM.rounded())
        let zone = Int(motion.zoneThreshold.rounded())
        let next = start + (target - start) * index / steps
        let previous = bpm
        bpmTarget = next
        withAnimation(.easeInOut(duration: motion.scaled(0.35))) { bpm = next }
        if previous < zone, next >= zone {
          play(motion.zoneChangeHaptic)
        }
      }
    }
  }
}

/// Light tap kept warm so a low-intensity hit is not dropped by the Taptic engine.
private enum IntroSecondTick {
  private static let generator = UIImpactFeedbackGenerator(style: .light)

  static func prime() {
    generator.prepare()
  }

  static func play(master: Double) {
    let on = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard on else { return }
    let amount = min(1, 0.7 * master)
    guard amount > 0.05 else { return }
    generator.impactOccurred(intensity: amount)
    generator.prepare()
  }
}

/// One light tap each time the rest clock loses a second.
private struct IntroCountdownTicker: View {
  var end: Date
  var master: Double

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .task(id: end) {
        IntroSecondTick.prime()
        var shown = Int(ceil(end.timeIntervalSinceNow))
        while !Task.isCancelled {
          let remaining = end.timeIntervalSinceNow
          guard remaining > 0.05 else { return }
          let fraction = remaining - floor(remaining)
          let wait = fraction < 0.05 ? 1 : fraction
          try? await Task.sleep(for: .seconds(max(0.05, wait)))
          guard !Task.isCancelled else { return }
          let next = Int(ceil(max(0, end.timeIntervalSinceNow)))
          guard next < shown else { continue }
          shown = next
          guard next > 0 else { return }
          IntroSecondTick.play(master: master)
        }
      }
  }
}

func introHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 0.9) {
  let on = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
  guard on else { return }
  let impact = UIImpactFeedbackGenerator(style: style)
  impact.prepare()
  impact.impactOccurred(intensity: intensity)
}

func introNotify(_ kind: UINotificationFeedbackGenerator.FeedbackType) {
  let on = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
  guard on else { return }
  let note = UINotificationFeedbackGenerator()
  note.prepare()
  note.notificationOccurred(kind)
}

/// Lub-dub at the current BPM. Two transients, the second softer and later.
private enum IntroHeartPulse {
  private static var engine: CHHapticEngine?

  static func play(intensity: Double, gap: Double) {
    let on = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard on else { return }
    let amount = min(1, max(0, intensity))
    guard amount > 0.01 else { return }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      introHaptic(.rigid, intensity: amount)
      return
    }
    do {
      if engine == nil {
        let started = try CHHapticEngine()
        started.isAutoShutdownEnabled = true
        started.resetHandler = { try? started.start() }
        try started.start()
        engine = started
      }
      let lub = CHHapticEvent(
        eventType: .hapticTransient,
        parameters: [
          CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(amount)),
          CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35),
        ],
        relativeTime: 0
      )
      let dub = CHHapticEvent(
        eventType: .hapticTransient,
        parameters: [
          CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(amount * 0.45)),
          CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.18),
        ],
        relativeTime: max(0.04, gap)
      )
      let pattern = try CHHapticPattern(events: [lub, dub], parameters: [])
      let player = try engine?.makePlayer(with: pattern)
      try player?.start(atTime: 0)
    } catch {
      introHaptic(.rigid, intensity: amount)
    }
  }
}

private struct IntroTitleWord: Identifiable, Equatable {
  var id: String
  var text: String

  static func words(for step: IntroOnboardingStep, keeping previous: [IntroTitleWord]) -> [IntroTitleWord] {
    let incoming = step.titleWords
    let old = previous.map(\.text)
    let extends = incoming.count >= old.count && zip(old, incoming).allSatisfy { letters($0) == letters($1) }
    if extends {
      return incoming.enumerated().map { index, word in
        if index < previous.count {
          return IntroTitleWord(id: previous[index].id, text: word)
        }
        return IntroTitleWord(id: "\(step.rawValue)-\(index)-\(word)", text: word)
      }
    }
    return incoming.enumerated().map { index, word in
      IntroTitleWord(id: "\(step.rawValue)-\(index)-\(word)", text: word)
    }
  }
}

private func letters(_ word: String) -> String {
  String(word.filter(\.isLetter)).lowercased()
}

/// Invisible copy of a title, so every step reserves the tallest headline.
private struct IntroTitleMeasure: View {
  var sentence: String
  @Environment(\.onboardingMotion) private var motion

  var body: some View {
    let words = sentence.split(separator: " ").map(String.init)
    switch motion.titleMode {
    case .letter:
      let characters = words.flatMap { word in word.map { String($0) } }
      flow(spacing: 0, onePerRow: false, tokens: characters)
    case .line:
      flow(spacing: 8, onePerRow: true, tokens: words)
    case .word:
      flow(spacing: 8, onePerRow: false, tokens: words)
    }
  }

  private func flow(spacing: CGFloat, onePerRow: Bool, tokens: [String]) -> some View {
    IntroTitleFlow(spacing: spacing, lineAdvance: motion.titleLinePoints, onePerRow: onePerRow) {
      ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
        Text(token)
          .font(.system(size: motion.titleSize, weight: .bold, design: .rounded))
          .tracking(motion.titleTracking)
          .fixedSize()
      }
    }
  }
}

private struct IntroTitle: View {
  var words: [IntroTitleWord]
  var sentence: String
  var reduceMotion: Bool
  @Environment(\.onboardingMotion) private var motion
  @State private var width: CGFloat = 0

  var body: some View {
    let tokens = titleTokens
    let spacing: CGFloat = motion.titleMode == .letter ? 0 : 8
    IntroTitleFlow(spacing: spacing, lineAdvance: motion.titleLinePoints, onePerRow: motion.titleMode == .line) {
      if motion.titleMode == .line {
        let groups = groupedLines(tokens)
        ForEach(Array(groups.enumerated()), id: \.offset) { line, group in
          IntroTitleLine(text: group.map(\.text).joined(separator: " "), index: line, reduceMotion: reduceMotion)
        }
      } else {
        ForEach(Array(tokens.enumerated()), id: \.element.id) { index, token in
          IntroTitleToken(text: token.text, index: index, reduceMotion: reduceMotion)
        }
      }
    }
    .onGeometryChange(for: CGFloat.self) { proxy in
      proxy.size.width
    } action: { width = $0 }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isHeader)
    .accessibilityLabel(sentence)
  }

  private func groupedLines(_ tokens: [IntroTitleWord]) -> [[IntroTitleWord]] {
    let indexes = lineIndexes(for: tokens, width: width)
    var groups: [[IntroTitleWord]] = []
    for (token, line) in zip(tokens, indexes) {
      if groups.count <= line { groups.append([]) }
      groups[line].append(token)
    }
    return groups
  }

  private var titleTokens: [IntroTitleWord] {
    switch motion.titleMode {
    case .word, .line:
      return words
    case .letter:
      return words.flatMap { word in
        Array(word.text).enumerated().map { offset, character in
          IntroTitleWord(id: "\(word.id)#\(offset)", text: String(character))
        }
      }
    }
  }

  private func lineIndexes(for tokens: [IntroTitleWord], width: CGFloat) -> [Int] {
    guard width > 1 else { return Array(repeating: 0, count: tokens.count) }
    let spacing: CGFloat = motion.titleMode == .letter ? 0 : 8
    let font = introRoundedFont(size: motion.titleSize)
    var line = 0
    var used: CGFloat = 0
    var indexes: [Int] = []
    for token in tokens {
      let tokenWidth = introTextWidth(token.text, font: font, tracking: motion.titleTracking)
      if used > 0, used + spacing + tokenWidth > width {
        line += 1
        used = tokenWidth
      } else {
        used = used == 0 ? tokenWidth : used + spacing + tokenWidth
      }
      indexes.append(line)
    }
    return indexes
  }
}

private struct IntroTitleLine: View {
  var text: String
  var index: Int
  var reduceMotion: Bool
  @Environment(\.onboardingMotion) private var motion
  @State private var shown = false

  var body: some View {
    Text(text)
      .font(.system(size: motion.titleSize, weight: .bold, design: .rounded))
      .tracking(motion.titleTracking)
      .foregroundStyle(.white)
      .blur(radius: shown || reduceMotion ? 0 : motion.titleBlur)
      .opacity(shown ? 1 : 0)
      .offset(y: shown || reduceMotion ? 0 : motion.titleRise)
      .onAppear {
        let animation = motion.curve(reduceMotion: reduceMotion)
          .delay(reduceMotion ? 0 : motion.scaled(motion.wordStagger) * Double(index))
        withAnimation(animation) { shown = true }
      }
  }
}

private struct IntroTitleToken: View {
  var text: String
  var index: Int
  var reduceMotion: Bool
  @Environment(\.onboardingMotion) private var motion
  @State private var shown = false

  var body: some View {
    Text(text)
      .font(.system(size: motion.titleSize, weight: .bold, design: .rounded))
      .tracking(motion.titleTracking)
      .foregroundStyle(.white)
      .blur(radius: shown || reduceMotion ? 0 : motion.titleBlur)
      .opacity(shown ? 1 : 0)
      .offset(y: shown || reduceMotion ? 0 : motion.titleRise)
      .onAppear {
        let animation = motion.curve(reduceMotion: reduceMotion)
          .delay(reduceMotion ? 0 : motion.scaled(motion.wordStagger) * Double(index))
        withAnimation(animation) { shown = true }
      }
      .transition(removal)
  }

  private var removal: AnyTransition {
    let blur: CGFloat = reduceMotion ? 0 : motion.titleBlur
    let shift: CGFloat = reduceMotion ? 0 : -motion.titleRise * motion.exitSpeedRatio
    return .modifier(
      active: IntroFadeShift(y: shift, opacity: 0, blur: blur),
      identity: IntroFadeShift(y: 0, opacity: 1, blur: 0)
    )
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

private struct IntroFadeShift: ViewModifier, Equatable {
  var y: CGFloat
  var opacity: Double
  var blur: CGFloat
  var scale: CGFloat = 1

  func body(content: Content) -> some View {
    content
      .offset(y: y)
      .opacity(opacity)
      .blur(radius: blur)
      .scaleEffect(scale)
  }
}

/// Flow layout. Each new line starts `lineAdvance` below the previous baseline slot,
/// which is allowed to be tighter than the glyph height.
private struct IntroTitleFlow: Layout {
  var spacing: CGFloat
  var lineAdvance: CGFloat
  var onePerRow = false

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let maxWidth = proposal.width ?? 0
    let rows = rows(maxWidth: maxWidth, subviews: subviews)
    guard let last = rows.last else { return CGSize(width: maxWidth, height: 0) }
    let height = lineAdvance * CGFloat(max(rows.count - 1, 0)) + last.height
    return CGSize(width: maxWidth, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let rows = rows(maxWidth: bounds.width, subviews: subviews)
    var y = bounds.minY
    var index = 0
    for row in rows {
      var x = bounds.minX
      for size in row.sizes {
        subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
        x += size.width + spacing
        index += 1
      }
      y += lineAdvance
    }
  }

  private func rows(maxWidth: CGFloat, subviews: Subviews) -> [(height: CGFloat, sizes: [CGSize])] {
    var rows: [(height: CGFloat, sizes: [CGSize])] = []
    var current: [CGSize] = []
    var lineWidth: CGFloat = 0
    var lineHeight: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      let next = lineWidth == 0 ? size.width : lineWidth + spacing + size.width
      if onePerRow ? lineWidth > 0 : (lineWidth > 0 && next > maxWidth) {
        rows.append((lineHeight, current))
        current = [size]
        lineWidth = size.width
        lineHeight = size.height
      } else {
        current.append(size)
        lineWidth = next
        lineHeight = max(lineHeight, size.height)
      }
    }
    if !current.isEmpty { rows.append((lineHeight, current)) }
    return rows
  }
}

private func introRoundedFont(size: Double) -> UIFont {
  let base = UIFont.systemFont(ofSize: CGFloat(size), weight: .bold)
  guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
  return UIFont(descriptor: descriptor, size: CGFloat(size))
}

private func introTextWidth(_ text: String, font: UIFont, tracking: Double) -> CGFloat {
  let attributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .kern: tracking,
  ]
  return ceil((text as NSString).size(withAttributes: attributes).width)
}

private enum IntroCTAKind: Equatable {
  case continueButton
  case logSet
  case resting(orange: Bool, getStarted: Bool)

  init(_ step: IntroOnboardingStep) {
    switch step {
    case .hero, .simple, .reps, .weight:
      self = .continueButton
    case .rest:
      self = .logSet
    case .buzz, .heartZone:
      self = .resting(orange: false, getStarted: false)
    case .watch:
      self = .resting(orange: true, getStarted: true)
    }
  }

  var label: String {
    switch self {
    case .continueButton: "Continue"
    case .logSet: "Log Set"
    case .resting(_, true): "Let's lift"
    case .resting: "Next"
    }
  }

  var accessibilityLabel: String { label }

  var fill: Color {
    switch self {
    case .continueButton: Color.brand
    case .logSet: Color(red: 0.18, green: 0.95, blue: 0.42)
    case .resting(true, _): Color(red: 1, green: 0.32, blue: 0.04)
    case .resting: Color(red: 0.18, green: 0.45, blue: 1)
    }
  }

  var foreground: Color {
    switch self {
    case .continueButton: .white
    case .logSet: Color(red: 0.05, green: 0.45, blue: 0.18)
    case .resting(true, _): .black
    case .resting: .white
    }
  }

  var chipFill: Color {
    switch self {
    case .continueButton: .clear
    case .logSet: .black
    case .resting: .white
    }
  }

  var chipText: Color {
    switch self {
    case .continueButton: .white
    case .logSet: Color(red: 0.18, green: 0.95, blue: 0.42)
    case .resting(false, _): Color.brand
    case .resting(true, _): .black
    }
  }

  var corner: CGFloat {
    self == .continueButton ? 28 : 32
  }

  var showsChrome: Bool { self != .continueButton }
}

private struct IntroCTA: View {
  var step: IntroOnboardingStep
  var showsContinue = true
  var zone: HeartRateZone?
  var countdownEnd: Date?
  var restSeconds: Int
  var namespace: Namespace.ID
  var onContinue: () -> Void
  var onLogSet: () -> Void
  var onNext: () -> Void

  private var kind: IntroCTAKind { IntroCTAKind(step) }
  private var fill: Color { zone?.restColor ?? .brand }
  private var ink: Color { zone?.usesDarkForeground == true ? .black : .white }
  private var onWhite: Color { zone?.usesDarkForeground == true ? .black : fill }

  var body: some View {
    Group {
      switch kind {
      case .continueButton where showsContinue:
        QSGlassButton(title: "Continue", tint: .brand, ink: .white, action: onContinue)
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
      case .continueButton:
        Color.clear
          .frame(height: 52)
          .padding(.bottom, 8)
          .accessibilityHidden(true)
      case .logSet where showsContinue:
        SessionLiftFooter(
          canLog: true,
          isComplete: false,
          kicker: "",
          matchesContinueButton: true,
          onLogSet: onLogSet,
          onAdvance: onLogSet
        )
      case .logSet:
        Color.clear
          .frame(height: 52)
          .padding(.bottom, 8)
          .accessibilityHidden(true)
      case .resting(_, _):
        Color.clear.frame(height: 0)
      }
    }
    .matchedGeometryEffect(id: "intro-cta", in: namespace)
    .accessibilityLabel(kind.accessibilityLabel)
    .accessibilityHidden(!showsContinue)
  }
}

/// Sheet → pill → ball → drop into the button → fill it. Only the watch step leaves `.sheet`.
enum IntroFinalePhase: Int, Comparable {
  case sheet, pill, ball, drop, spread, lit

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Bottom-up rect drawn inside the overlay. Width is `fraction * overlayWidth + offset`.
private struct IntroBlobShape: Shape {
  var widthFraction: CGFloat
  var widthOffset: CGFloat
  var bottom: CGFloat
  var height: CGFloat
  var topRadius: CGFloat
  var bottomRadius: CGFloat

  var animatableData: AnimatablePair<
    AnimatablePair<CGFloat, CGFloat>,
    AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>
  > {
    get {
      AnimatablePair(
        AnimatablePair(widthFraction, widthOffset),
        AnimatablePair(AnimatablePair(bottom, height), AnimatablePair(topRadius, bottomRadius))
      )
    }
    set {
      widthFraction = newValue.first.first
      widthOffset = newValue.first.second
      bottom = newValue.second.first.first
      height = newValue.second.first.second
      topRadius = newValue.second.second.first
      bottomRadius = newValue.second.second.second
    }
  }

  func path(in rect: CGRect) -> Path {
    let width = max(0, rect.width * widthFraction + widthOffset)
    let tall = max(0, height)
    let frame = CGRect(x: rect.midX - width / 2, y: rect.maxY - bottom - tall, width: width, height: tall)
    let limit = min(width, tall) / 2
    let top = min(topRadius, limit)
    let base = min(bottomRadius, limit)
    return UnevenRoundedRectangle(
      topLeadingRadius: top,
      bottomLeadingRadius: base,
      bottomTrailingRadius: base,
      topTrailingRadius: top,
      style: .continuous
    )
    .path(in: frame)
  }
}

/// Same bottom dock as the workout rest sheet. On the watch step it morphs into the CTA.
private struct IntroRestDock: View {
  var fill: Color
  var ink: Color
  var buttonInk: Color
  var countdownEnd: Date?
  var frozenAt: Date?
  var restSeconds: Int
  var showBounds: Bool
  var fade: Double
  /// Light tap on each descending second. Off once the heart haptics take over.
  var tickSeconds = false
  var title: String
  var phase: IntroFinalePhase = .sheet
  var beat = 0
  var reduceMotion = false
  var showsButton = true
  var action: () -> Void

  @Environment(\.onboardingMotion) private var motion
  @State private var timerHeight: CGFloat = 140

  private let buttonBottom: CGFloat = 8
  private let buttonHeight = FocusedWorkoutChrome.restCollapsedButtonHeight
  private let ballSize: CGFloat = 48
  private let pillTimerScale: CGFloat = 0.5
  private var buttonTop: CGFloat { buttonBottom + buttonHeight }
  private var pillHeight: CGFloat { timerHeight * pillTimerScale + 36 }

  var body: some View {
    ZStack(alignment: .bottom) {
      blob
        .fill(fill)
        .opacity(phase == .lit ? 0 : 1)
        .zIndex(phase >= .drop ? 2 : 0)
        .allowsHitTesting(false)

      timer
        .zIndex(1)

      if showsButton {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(.white)
          .frame(height: buttonHeight)
          .padding(.horizontal, 16)
          .padding(.bottom, buttonBottom)
          .opacity(phase == .lit ? 0 : 1)
          .zIndex(1)
          .allowsHitTesting(false)

        ctaButton
          .zIndex(3)
      }
    }
    .frame(maxWidth: .infinity)
    .animation(.easeInOut(duration: fade), value: fill)
  }

  private var blob: IntroBlobShape {
    switch phase {
    case .sheet:
      let height = showsButton
        ? buttonTop + 16 + timerHeight + 18
        : 16 + timerHeight + 18
      return IntroBlobShape(widthFraction: 1, widthOffset: 0, bottom: -300, height: height + 300, topRadius: 24, bottomRadius: 0)
    case .pill:
      return IntroBlobShape(
        widthFraction: 0.66,
        widthOffset: 0,
        bottom: buttonTop + 28,
        height: pillHeight,
        topRadius: pillHeight / 2,
        bottomRadius: pillHeight / 2
      )
    case .ball:
      return IntroBlobShape(
        widthFraction: 0,
        widthOffset: ballSize,
        bottom: buttonTop + 6,
        height: ballSize,
        topRadius: ballSize / 2,
        bottomRadius: ballSize / 2
      )
    case .drop:
      return IntroBlobShape(
        widthFraction: 0,
        widthOffset: ballSize,
        bottom: buttonBottom + (buttonHeight - ballSize) / 2,
        height: ballSize,
        topRadius: ballSize / 2,
        bottomRadius: ballSize / 2
      )
    case .spread, .lit:
      return IntroBlobShape(widthFraction: 1, widthOffset: -32, bottom: buttonBottom, height: buttonHeight, topRadius: 20, bottomRadius: 20)
    }
  }

  private var timerCenter: CGFloat {
    switch phase {
    case .sheet: (showsButton ? buttonTop + 16 : 16) + timerHeight / 2
    case .pill: buttonTop + 28 + pillHeight / 2
    default: buttonTop + 6 + ballSize / 2
    }
  }

  private var timerScale: CGFloat {
    switch phase {
    case .sheet: 1
    case .pill: pillTimerScale
    default: 0.12
    }
  }

  private var timer: some View {
    timerStack
      .onGeometryChange(for: CGFloat.self) { proxy in
        proxy.size.height
      } action: { timerHeight = $0 }
      .scaleEffect(timerScale)
      .opacity(phase <= .pill ? 1 : 0)
      .offset(y: -(timerCenter - timerHeight / 2))
      .allowsHitTesting(false)
      .introBounds(showBounds, .cyan)
  }

  private var ctaButton: some View {
    let gap = max(0.04, motion.lubDubGap)
    let lub = 1 + (motion.lubScale - 1) * 0.3
    let dub = 1 + (motion.dubScale - 1) * 0.3
    let pulses = phase == .lit && !reduceMotion
    return Button(action: action) {
      Text(title)
        .qsFont(16, weight: .bold)
        .foregroundStyle(phase >= .spread ? ink : buttonInk)
        .contentTransition(.interpolate)
        .frame(maxWidth: .infinity)
        .frame(height: buttonHeight)
        .background {
          if phase == .lit {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(fill)
          }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    .buttonStyle(.plain)
    .keyframeAnimator(initialValue: 1.0, trigger: beat) { content, scale in
      content.scaleEffect(pulses ? scale : 1)
    } keyframes: { _ in
      KeyframeTrack {
        CubicKeyframe(lub, duration: gap * 0.45)
        CubicKeyframe(1.0, duration: gap * 0.35)
        CubicKeyframe(dub, duration: gap * 0.45)
        CubicKeyframe(1.0, duration: gap * 0.55)
      }
    }
    .padding(.horizontal, 16)
    .padding(.bottom, buttonBottom)
  }

  private var timerStack: some View {
    VStack(spacing: 16) {
      VStack(spacing: FocusedWorkoutChrome.restSheetStackGap) {
        Text(RestTimerCopy.plain)
          .qsFont(14, weight: .black)
          .tracking(0.8)
          .textCase(.uppercase)
          .foregroundStyle(ink)
        Group {
          if let frozenAt {
            Text(clock(at: frozenAt))
          } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
              Text(clock(at: context.date))
            }
          }
        }
        .font(.system(size: FocusedWorkoutChrome.restTimerExpandedSize, weight: .black, design: .rounded))
        .fontWidth(.compressed)
        .monospacedDigit()
        .contentTransition(.numericText(countsDown: true))
        .foregroundStyle(ink)
        .minimumScaleFactor(0.6)
        .lineLimit(1)
        .background {
          if tickSeconds, let countdownEnd {
            IntroCountdownTicker(end: countdownEnd, master: motion.hapticMaster)
          }
        }
      }
    }
  }

  private func clock(at date: Date) -> String {
    let seconds: Int
    if let countdownEnd {
      seconds = max(0, Int(ceil(countdownEnd.timeIntervalSince(date))))
    } else {
      seconds = max(0, restSeconds)
    }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }
}

private struct IntroWorkoutStage: View {
  var step: IntroOnboardingStep
  var reduceMotion: Bool
  var replayToken: Int
  @Binding var repsText: String
  @Binding var weightText: String
  var restSeconds: Int
  var bpm: Int
  var zone: HeartRateZone
  var beat: Int
  var onEditRest: () -> Void
  @Environment(\.onboardingMotion) private var motion

  private var showExercise: Bool {
    step.rawValue >= IntroOnboardingStep.reps.rawValue && step.rawValue <= IntroOnboardingStep.buzz.rawValue
  }

  var body: some View {
    ZStack(alignment: .top) {
      if step == .hero {
        IntroBlock(delay: 0, reduceMotion: reduceMotion) {
          CharacterGIFArt(name: "CharacterRest3", fit: true)
            .frame(height: 288)
            .padding(.horizontal, 24)
        }
        .id(replayToken)
        .transition(heroExit)
        .introBounds(motion.showBounds, .orange)
      }

      if showExercise {
        VStack(spacing: 16) {
          IntroBlock(delay: 0, reduceMotion: reduceMotion) {
            HStack(spacing: 16) {
              SessionMetricTile(label: "REPS") {
                NumberPadTextField(text: $repsText, keyboard: .numberPad, fontSize: 40)
              }
              .introFieldHighlight(step == .reps)
              if step.rawValue >= IntroOnboardingStep.weight.rawValue {
                SessionMetricTile(label: "KG") {
                  NumberPadTextField(text: $weightText, keyboard: .decimalPad, fontSize: 40)
                }
                .introFieldHighlight(step == .weight)
                .transition(tileIn)
              }
              if step.rawValue >= IntroOnboardingStep.rest.rawValue {
                SessionMetricTile(label: "S") {
                  Button(action: onEditRest) {
                    Text("\(restSeconds)")
                      .qsNumberFont(40, weight: .bold)
                      .foregroundStyle(.white)
                      .frame(maxWidth: .infinity, maxHeight: .infinity)
                  }
                  .buttonStyle(.plain)
                }
                .introFieldHighlight(step == .rest)
                .transition(tileIn)
              }
            }
            .padding(.horizontal, 16)
          }
          .introBounds(motion.showBounds, .mint)
        }
        .overlay(alignment: .top) {
          if step == .buzz {
            IntroBlock(delay: 0, reduceMotion: reduceMotion) {
              CharacterGIFArt(name: CharacterArt.resting, fit: true)
                .frame(width: 160, height: 150)
            }
            .offset(y: -135)
            .allowsHitTesting(false)
          }
        }
        .transition(blockExit)
      }

      if step.rawValue >= IntroOnboardingStep.heartZone.rawValue {
        VStack(spacing: 18) {
          IntroBlock(delay: 0, reduceMotion: reduceMotion) {
            VStack(alignment: .leading, spacing: 10) {
              IntroZonePill(zone: zone, reduceMotion: reduceMotion)
              HStack(spacing: 12) {
                VStack(spacing: 4) {
                  Text("BPM")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                  IntroHeartbeat(beat: beat, reduceMotion: reduceMotion)
                }
                Text("\(bpm)")
                  .qsNumberFont(48, weight: .black)
                  .foregroundStyle(.white)
                  .contentTransition(.numericText())
                  .animation(.easeInOut(duration: motion.scaled(0.35)), value: bpm)
              }
            }
          }
          .introBounds(motion.showBounds, .pink)
          if step == .watch {
            HStack(spacing: 16) {
              IntroWatchEntrance(index: 0, reduceMotion: reduceMotion) { IntroWatchPlaceholder() }
              IntroWatchEntrance(index: 1, reduceMotion: reduceMotion) { IntroWatchPlaceholder() }
            }
            .padding(.horizontal, 28)
            .introBounds(motion.showBounds, .blue)
          }
        }
        .transition(tileIn)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private var heroExit: AnyTransition {
    .modifier(
      active: IntroFadeShift(y: 0, opacity: 0, blur: reduceMotion ? 0 : 10),
      identity: IntroFadeShift(y: 0, opacity: 1, blur: 0)
    )
    .combined(with: .scale(scale: reduceMotion ? 1 : 0.92))
  }

  private var blockExit: AnyTransition {
    .modifier(
      active: IntroFadeShift(
        y: reduceMotion ? 0 : -motion.riseDistance * motion.exitSpeedRatio,
        opacity: 0,
        blur: 0,
        scale: reduceMotion ? 1 : motion.entranceScale
      ),
      identity: IntroFadeShift(y: 0, opacity: 1, blur: 0, scale: 1)
    )
  }

  private var tileIn: AnyTransition {
    .modifier(
      active: IntroFadeShift(
        y: reduceMotion ? 0 : motion.riseDistance,
        opacity: 0,
        blur: reduceMotion ? 0 : motion.entranceBlur,
        scale: reduceMotion ? 1 : motion.entranceScale
      ),
      identity: IntroFadeShift(y: 0, opacity: 1, blur: 0, scale: 1)
    )
  }
}

/// Zone badge over the BPM. Colour, number, pop, glow, and a light sweep land together on each zone.
private struct IntroZonePill: View {
  var zone: HeartRateZone
  var reduceMotion: Bool
  @Environment(\.onboardingMotion) private var motion

  private let shape = Capsule(style: .continuous)

  var body: some View {
    KeyframeAnimator(initialValue: ZonePillPose(), trigger: zone) { pose in
      HStack(spacing: 8) {
        Image(systemName: "play.fill")
          .font(.system(size: 18, weight: .bold))
          .foregroundStyle(.white)
          .offset(x: reduceMotion ? 0 : pose.nudge)
        Text("Zone \(zone.rawValue)")
          .qsFont(18, weight: .bold)
          .foregroundStyle(zone.badgeForeground)
          .contentTransition(.numericText(value: Double(zone.rawValue)))
          .padding(.horizontal, 16)
          .frame(height: 36)
          .background {
            shape.fill(zone.restColor)
          }
          .overlay {
            if !reduceMotion, pose.sweep > 0, pose.sweep < 1 {
              sweep(pose.sweep)
            }
          }
          .clipShape(shape)
          .shadow(color: zone.restColor.opacity(reduceMotion ? 0 : 0.6 * pose.glow), radius: 16 * pose.glow)
          .scaleEffect(reduceMotion ? 1 : pose.scale, anchor: .leading)
      }
      .animation(.smooth(duration: motion.scaled(0.45)), value: zone)
    } keyframes: { _ in
      // Gentle single pop, no secondary bounce.
      KeyframeTrack(\.scale) {
        SpringKeyframe(1.055, duration: motion.scaled(0.22), spring: .snappy)
        SpringKeyframe(1, duration: motion.scaled(0.45), spring: .smooth)
      }
      KeyframeTrack(\.sweep) {
        LinearKeyframe(0, duration: motion.scaled(0.06))
        CubicKeyframe(1, duration: motion.scaled(0.52))
      }
      KeyframeTrack(\.glow) {
        CubicKeyframe(1, duration: motion.scaled(0.14))
        CubicKeyframe(0, duration: motion.scaled(0.5))
      }
      KeyframeTrack(\.nudge) {
        SpringKeyframe(4, duration: motion.scaled(0.2), spring: .snappy)
        SpringKeyframe(0, duration: motion.scaled(0.45), spring: .smooth)
      }
    }
    .onChange(of: zone) { old, new in
      guard new.rawValue > old.rawValue, new != .four else { return }
      introHaptic(.light, intensity: min(1, 0.6 * motion.hapticMaster))
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Heart rate zone \(zone.rawValue)")
  }

  private func sweep(_ progress: Double) -> some View {
    GeometryReader { geo in
      let band = geo.size.width * 0.4
      LinearGradient(
        colors: [.white.opacity(0), .white.opacity(0.4), .white.opacity(0)],
        startPoint: .leading,
        endPoint: .trailing
      )
      .frame(width: band)
      .offset(x: -band + progress * (geo.size.width + band))
      .blendMode(.plusLighter)
    }
    .allowsHitTesting(false)
  }
}

private struct ZonePillPose {
  var scale = 1.0
  var sweep = 1.0
  var glow = 0.0
  var nudge = 0.0
}

private struct IntroHeartbeat: View {
  var beat: Int
  var reduceMotion: Bool
  @Environment(\.onboardingMotion) private var motion

  var body: some View {
    let gap = max(0.04, motion.lubDubGap)
    KeyframeAnimator(initialValue: BeatPose(), trigger: beat) { pose in
      Image(systemName: "heart.fill")
        .font(.system(size: 28))
        .foregroundStyle(.red)
        .scaleEffect(reduceMotion ? 1 : pose.scale)
        .opacity(reduceMotion ? pose.opacity : 1)
    } keyframes: { _ in
      KeyframeTrack(\.scale) {
        CubicKeyframe(motion.lubScale, duration: gap * 0.45)
        CubicKeyframe(1.0, duration: gap * 0.35)
        CubicKeyframe(motion.dubScale, duration: gap * 0.45)
        CubicKeyframe(1.0, duration: gap * 0.55)
      }
      KeyframeTrack(\.opacity) {
        CubicKeyframe(1, duration: gap * 0.45)
        CubicKeyframe(0.55, duration: gap * 0.35)
        CubicKeyframe(1, duration: gap * 0.45)
        CubicKeyframe(0.7, duration: gap * 0.55)
      }
    }
    .accessibilityHidden(true)
  }
}

private struct BeatPose {
  var scale: Double = 1
  var opacity: Double = 1
}

private struct IntroBlock<Content: View>: View {
  var delay: Double
  var reduceMotion: Bool
  @ViewBuilder var content: () -> Content
  @Environment(\.onboardingMotion) private var motion
  @State private var shown = false

  var body: some View {
    content()
      .opacity(shown ? 1 : 0)
      .offset(y: shown || reduceMotion ? 0 : motion.riseDistance)
      .blur(radius: shown || reduceMotion ? 0 : motion.entranceBlur)
      .scaleEffect(shown || reduceMotion ? 1 : motion.entranceScale)
      .onAppear {
        withAnimation(motion.curve(reduceMotion: reduceMotion).delay(reduceMotion ? 0 : delay)) {
          shown = true
        }
      }
  }
}

private struct IntroWatchEntrance<Content: View>: View {
  var index: Int
  var reduceMotion: Bool
  @ViewBuilder var content: () -> Content
  @Environment(\.onboardingMotion) private var motion
  @State private var shown = false

  var body: some View {
    let direction: CGFloat = index == 0 ? -1 : 1
    content()
      .opacity(shown ? 1 : 0)
      .offset(x: shown || reduceMotion ? 0 : direction * motion.watchSlideDistance)
      .rotationEffect(.degrees(shown || reduceMotion ? 0 : direction * motion.watchRotation))
      .onAppear {
        let delay = motion.scaled(motion.watchDelay + motion.watchStagger * Double(index))
        withAnimation(motion.curve(reduceMotion: reduceMotion).delay(reduceMotion ? 0 : delay)) {
          shown = true
        }
      }
  }
}

private struct IntroFieldHighlightRing: View {
  @Environment(\.onboardingMotion) private var motion

  var body: some View {
    let ink = motion.fieldHighlightColor
    let amount = motion.fieldHighlightOpacity
    let glow = motion.fieldHighlightBrightness
    RoundedRectangle(cornerRadius: 16, style: .continuous)
      .fill(ink.opacity(amount * min(glow / 24, 1) * 0.35))
      .overlay {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(ink.opacity(amount), lineWidth: max(0, motion.fieldHighlightBorder))
      }
      .shadow(color: ink.opacity(amount), radius: glow)
      .allowsHitTesting(false)
  }
}

private extension View {
  @ViewBuilder
  func introFieldHighlight(_ on: Bool) -> some View {
    if on {
      overlay { IntroFieldHighlightRing() }
    } else {
      self
    }
  }

  @ViewBuilder
  func introBounds(_ on: Bool, _ color: Color) -> some View {
    if on {
      overlay {
        Rectangle().strokeBorder(color, lineWidth: 1).allowsHitTesting(false)
      }
    } else {
      self
    }
  }
}

private struct IntroWatchPlaceholder: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 28, style: .continuous)
      .fill(Color(white: 0.16))
      .frame(maxWidth: .infinity)
      .frame(height: 150)
      .overlay {
        Text("Watch")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white.opacity(0.45))
      }
      .accessibilityHidden(true)
  }
}

#if DEBUG
/// Home after LET'S LIFT!: pick a plan, connect Health, then the regular tiles.
/// Runs on a sandbox store so real routines, Watch and iCloud stay untouched.
struct OnboardingSetupHomeDemo: View {
  var onClose: () -> Void

  private enum Stage { case choose, connectHealth, ready }

  @State private var store = WorkoutStore(sandbox: [])
  @StateObject private var health = HealthKitManager()
  @State private var stage: Stage = .choose
  @State private var choice: RoutineChoice?

  var body: some View {
    HomeViewNew(
      store: store,
      onStart: { _ in },
      onShowHistory: {},
      speechOverride: speech,
      setupStage: setupStage
    )
    .environment(store)
    .environmentObject(health)
    .overlay(alignment: .topTrailing) {
      Button(action: onClose) {
        Image(systemName: "xmark")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 32, height: 32)
          .background(.black.opacity(0.85), in: Circle())
      }
      .buttonStyle(.plain)
      .padding(.trailing, 16)
      .padding(.top, 4)
      .accessibilityLabel("Close")
    }
  }

  private var speech: String {
    switch stage {
    case .choose: return "How do you train?"
    case .connectHealth: return "Let’s start tracking"
    case .ready: return choice?.program == nil ? "SET UP A ROUTINE, C'MON!" : "GIMME ME A NAME & GO LIFT"
    }
  }

  private var setupStage: HomeSetupStage? {
    switch stage {
    case .choose:
      return .choose { picked in
        choice = picked
        withAnimation(.smooth(duration: 0.35)) { stage = .connectHealth }
      }
    case .connectHealth:
      return .connectHealth {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
          await health.requestAuthorization()
          store.routines = choice?.program?.makeRoutines() ?? []
          withAnimation(.smooth(duration: 0.35)) { stage = .ready }
        }
      }
    case .ready:
      return nil
    }
  }
}

struct OnboardingDemoLabView: View {
  @State private var motion = OnboardingMotion()
  @State private var demo = OnboardingDemo()
  @State private var step = IntroOnboardingStep.hero
  @State private var replayToken = 0
  @State private var playing = false
  @State private var showsSetupHome = false
  @State private var slowMo = false
  @State private var scaleBeforeSlow = 1.0
  @State private var copied = ""

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        playback
        continueButtons
        springs
        entrances
        titles
        haptics
        heart
        fieldHighlight
        rest
        watches
        debug
        Text(copied)
          .font(.caption)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 16)
          .padding(.bottom, 12)
      }
      .padding(.top, 12)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      QSGlassButton(title: "Start onboarding", tint: .brand, ink: .white, action: startOnboarding)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color.black)
    }
    .background(Color.black)
    .fullScreenCover(isPresented: $playing) {
      ZStack {
        if showsSetupHome {
          OnboardingSetupHomeDemo(onClose: { playing = false })
            .transition(.opacity)
        } else {
          IntroOnboardingView(
            motion: $motion,
            demo: $demo,
            step: $step,
            showsCloseButton: true,
            replayToken: replayToken,
            onClose: { playing = false },
            onFinish: {
              withAnimation(.smooth(duration: 0.4)) { showsSetupHome = true }
            }
          )
          .transition(.opacity)
        }
      }
    }
    .navigationTitle("Onboarding demo")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Reset all", action: resetAll)
          .foregroundStyle(.white)
      }
      ToolbarItem(placement: .topBarTrailing) {
        Button("Copy as Swift", action: copySwift)
          .foregroundStyle(.white)
      }
    }
    .onChange(of: motion.timeScale) { _, new in
      if slowMo, abs(new - 0.25) > 0.02 { slowMo = false }
    }
  }

  private var playback: some View {
    group("Playback", startsOpen: true) {
      slider("Time scale", value: $motion.timeScale, range: 0.1...2, fallback: 1)
      Toggle("Slow-mo 0.25×", isOn: slowBinding)
        .tint(.green)
      Picker("Start at", selection: $demo.startStep) {
        ForEach(IntroOnboardingStep.allCases) { item in
          Text(item.labTitle).tag(item)
        }
      }
      .onChange(of: demo.startStep) { _, new in
        withAnimation(motion.curve(reduceMotion: motion.simulateReduceMotion)) { step = new }
      }
      Toggle("Autoplay", isOn: $demo.autoplay)
        .tint(.green)
      slider("Autoplay delay", value: $demo.autoplayDelay, range: 0.5...4, fallback: 1.5)
      Toggle("Step name", isOn: $demo.showStepName)
        .tint(.green)
    }
  }

  private var continueButtons: some View {
    group("Buttons", startsOpen: true) {
      Text("Off hides that page's button and moves on by itself. The tap haptic still plays. Double-tap a time to reset it.")
        .font(.caption)
        .foregroundStyle(.secondary)
      ForEach(IntroOnboardingStep.allCases) { item in
        Toggle(item.labTitle, isOn: continueVisibleBinding(item))
          .tint(.green)
        if !demo.showsContinue(on: item) {
          slider(
            "\(item.labTitle) wait",
            value: continueDelayBinding(item),
            range: 0.4...8,
            fallback: OnboardingDemo.continueAutoFallback
          )
        }
      }
    }
  }

  private func continueVisibleBinding(_ step: IntroOnboardingStep) -> Binding<Bool> {
    Binding(
      get: { demo.showsContinue(on: step) },
      set: { demo.continueVisible[step.rawValue] = $0 }
    )
  }

  private func continueDelayBinding(_ step: IntroOnboardingStep) -> Binding<Double> {
    Binding(
      get: { demo.continueDelay(on: step) },
      set: { demo.continueAutoDelay[step.rawValue] = $0 }
    )
  }

  private var springs: some View {
    group("Springs") {
      slider("Response", value: $motion.response, range: 0.15...1.2, fallback: 0.45)
      slider("Damping", value: $motion.dampingFraction, range: 0.4...1, fallback: 0.82)
      slider("Panel response", value: $motion.panelResponse, range: 0.15...1.2, fallback: 0.55)
      slider("Panel damping", value: $motion.panelDampingFraction, range: 0.4...1, fallback: 0.78)
      slider("Pop response", value: $motion.popResponse, range: 0.1...0.8, fallback: 0.3)
      slider("Pop damping", value: $motion.popDampingFraction, range: 0.3...1, fallback: 0.6)
      slider("Exit speed", value: $motion.exitSpeedRatio, range: 0.3...1.5, fallback: 0.7)
    }
  }

  private var entrances: some View {
    group("Entrances") {
      slider("Stagger", value: $motion.staggerDelay, range: 0...0.4, fallback: 0.06)
      slider("Rise", value: $motion.riseDistance, range: 0...40, fallback: 12)
      slider("Blur", value: $motion.entranceBlur, range: 0...20, fallback: 6)
      slider("Scale", value: $motion.entranceScale, range: 0.8...1, fallback: 0.96)
      slider("Debounce", value: $motion.debounce, range: 0...1.2, fallback: 0.35)
    }
  }

  private var titles: some View {
    group("Titles") {
      slider("Size", value: $motion.titleSize, range: 32...80, fallback: OnboardingMotion.defaults.titleSize, step: 1)
      slider(
        "Line height",
        value: $motion.titleLineHeight,
        range: 0.75...1.4,
        fallback: OnboardingMotion.defaults.titleLineHeight,
        readout: String(format: "%.2f · %.0fpt", motion.titleLineHeight, motion.titleLinePoints)
      )
      slider("Tracking", value: $motion.titleTracking, range: -3...3, fallback: OnboardingMotion.defaults.titleTracking)
      slider("Word stagger", value: $motion.wordStagger, range: 0...0.2, fallback: OnboardingMotion.defaults.wordStagger)
      slider("Title blur", value: $motion.titleBlur, range: 0...20, fallback: OnboardingMotion.defaults.titleBlur)
      slider("Title rise", value: $motion.titleRise, range: 0...24, fallback: OnboardingMotion.defaults.titleRise)
      Picker("Mode", selection: $motion.titleMode) {
        ForEach(IntroTitleMode.allCases) { mode in
          Text(mode.rawValue).tag(mode)
        }
      }
      .pickerStyle(.segmented)
    }
  }

  private var haptics: some View {
    group("Haptics") {
      slider("Master", value: $motion.hapticMaster, range: 0...1, fallback: 1)
      haptic("Continue / Next", event: $motion.continueHaptic, fallback: IntroHapticEvent(style: .soft))
      haptic("Log Set", event: $motion.logSetHaptic, fallback: IntroHapticEvent(style: .rigid))
      haptic("Set check", event: $motion.setCheckHaptic, fallback: IntroHapticEvent(style: .soft))
      haptic("Zone change", event: $motion.zoneChangeHaptic, fallback: IntroHapticEvent(intensity: 1, style: .rigid))
      haptic("Watches", event: $motion.watchesHaptic, fallback: IntroHapticEvent(style: .soft))
      haptic("Get started", event: $motion.getStartedHaptic, fallback: IntroHapticEvent(style: .rigid))
      Picker("Heartbeat", selection: $motion.heartbeatHaptic) {
        ForEach(IntroHeartbeatHaptic.allCases) { mode in
          Text(mode.rawValue).tag(mode)
        }
      }
      if motion.heartbeatHaptic == .firstBeats {
        slider("Heartbeat beats", value: $motion.heartbeatHapticBeats, range: 0...10, fallback: 4, step: 1)
      }
    }
  }

  private var heart: some View {
    group("Heart / BPM") {
      slider("Start BPM", value: $motion.startBPM, range: 60...180, fallback: 115, step: 1)
      slider("Target BPM", value: $motion.targetBPM, range: 80...200, fallback: 155, step: 1)
      slider("Zone at", value: $motion.zoneThreshold, range: 100...190, fallback: 152, step: 1)
      slider("Ramp delay", value: $motion.rampDelay, range: 0...3, fallback: 0.8)
      slider("Ramp duration", value: $motion.rampDuration, range: 0.3...4, fallback: 1.5)
      slider("Fluctuation ±", value: $motion.fluctuationRange, range: 0...8, fallback: 3, step: 1)
      slider("Fluctuation interval", value: $motion.fluctuationInterval, range: 0.4...4, fallback: 1.5)
      slider("Lub scale", value: $motion.lubScale, range: 1...1.4, fallback: OnboardingMotion.defaults.lubScale)
      slider("Dub scale", value: $motion.dubScale, range: 1...1.3, fallback: OnboardingMotion.defaults.dubScale)
      slider("Lub-dub gap", value: $motion.lubDubGap, range: 0.04...0.4, fallback: OnboardingMotion.defaults.lubDubGap)
      slider("Zone fade", value: $motion.zoneColorFade, range: 0.05...1.5, fallback: OnboardingMotion.defaults.zoneColorFade)
    }
  }

  private var fieldHighlight: some View {
    group("Field highlight") {
      HStack {
        Text("Color")
          .onTapGesture(count: 2) {
            motion.fieldHighlightRed = OnboardingMotion.defaults.fieldHighlightRed
            motion.fieldHighlightGreen = OnboardingMotion.defaults.fieldHighlightGreen
            motion.fieldHighlightBlue = OnboardingMotion.defaults.fieldHighlightBlue
          }
        Spacer()
        ColorPicker("Color", selection: fieldHighlightColor, supportsOpacity: false)
          .labelsHidden()
      }
      slider(
        "Brightness",
        value: $motion.fieldHighlightBrightness,
        range: 0...28,
        fallback: OnboardingMotion.defaults.fieldHighlightBrightness
      )
      slider(
        "Opacity",
        value: $motion.fieldHighlightOpacity,
        range: 0...1,
        fallback: OnboardingMotion.defaults.fieldHighlightOpacity
      )
      slider(
        "Border",
        value: $motion.fieldHighlightBorder,
        range: 0...8,
        fallback: OnboardingMotion.defaults.fieldHighlightBorder
      )
    }
  }

  private var fieldHighlightColor: Binding<Color> {
    Binding(
      get: { motion.fieldHighlightColor },
      set: { color in
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
        motion.fieldHighlightRed = Double(red)
        motion.fieldHighlightGreen = Double(green)
        motion.fieldHighlightBlue = Double(blue)
      }
    )
  }

  private var rest: some View {
    group("Rest timer") {
      slider("Seconds", value: $demo.restSeconds, range: 5...180, fallback: OnboardingDemo.defaults.restSeconds, step: 1)
      Toggle("Frozen", isOn: $demo.countdownFrozen)
        .tint(.green)
    }
  }

  private var watches: some View {
    group("Watches") {
      slider("Slide", value: $motion.watchSlideDistance, range: 0...120, fallback: OnboardingMotion.defaults.watchSlideDistance)
      slider("Rotation", value: $motion.watchRotation, range: -60...60, fallback: OnboardingMotion.defaults.watchRotation)
      slider("Delay", value: $motion.watchDelay, range: 0...4, fallback: OnboardingMotion.defaults.watchDelay)
      slider("Stagger", value: $motion.watchStagger, range: 0...0.8, fallback: OnboardingMotion.defaults.watchStagger)
    }
  }

  private var debug: some View {
    group("Debug") {
      Toggle("Element bounds", isOn: $motion.showBounds)
        .tint(.green)
      Toggle("Reduce Motion", isOn: $motion.simulateReduceMotion)
        .tint(.green)
    }
  }

  private var slowBinding: Binding<Bool> {
    Binding(
      get: { slowMo },
      set: { on in
        slowMo = on
        if on {
          scaleBeforeSlow = motion.timeScale
          motion.timeScale = 0.25
        } else {
          motion.timeScale = abs(scaleBeforeSlow - 0.25) < 0.02 ? 1 : scaleBeforeSlow
        }
      }
    )
  }

  private func group<Content: View>(_ title: String, startsOpen: Bool = false, @ViewBuilder content: @escaping () -> Content) -> some View {
    OnboardingLabGroup(title: title, startsOpen: startsOpen, content: content)
      .padding(.horizontal, 16)
      .padding(.vertical, 4)
  }

  private func slider(
    _ title: String,
    value: Binding<Double>,
    range: ClosedRange<Double>,
    fallback: Double,
    step: Double? = nil,
    readout: String? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title)
          .onTapGesture(count: 2) { value.wrappedValue = fallback }
        Spacer()
        Text(readout ?? onboardingLabNumber(value.wrappedValue))
          .font(.system(.caption, design: .monospaced))
          .foregroundStyle(.secondary)
      }
      if let step {
        Slider(value: value, in: range, step: step)
      } else {
        Slider(value: value, in: range)
      }
    }
  }

  private func haptic(_ title: String, event: Binding<IntroHapticEvent>, fallback: IntroHapticEvent) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Toggle(isOn: event.enabled) {
        Text(title)
          .onTapGesture(count: 2) { event.wrappedValue = fallback }
      }
      .tint(.green)
      if event.wrappedValue.enabled {
        slider("Intensity", value: event.intensity, range: 0...1, fallback: fallback.intensity)
        Picker("Style", selection: event.style) {
          ForEach(IntroHapticStyle.allCases) { style in
            Text(style.label).tag(style)
          }
        }
        .pickerStyle(.segmented)
      }
    }
  }

  private func startOnboarding() {
    step = demo.startStep
    replayToken += 1
    showsSetupHome = false
    playing = true
  }

  private func resetAll() {
    motion = .defaults
    demo = .defaults
    step = .hero
    replayToken += 1
    slowMo = false
    scaleBeforeSlow = 1
    copied = ""
  }

  private func copySwift() {
    UIPasteboard.general.string = motion.swiftLiteral + "\n\n" + demo.swiftLiteral
    copied = "Copied Swift."
  }
}

private struct OnboardingLabGroup<Content: View>: View {
  var title: String
  @ViewBuilder var content: () -> Content
  @State private var open: Bool

  init(title: String, startsOpen: Bool, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.content = content
    _open = State(initialValue: startsOpen)
  }

  var body: some View {
    DisclosureGroup(title, isExpanded: $open) {
      VStack(alignment: .leading, spacing: 10) {
        content()
      }
      .padding(.top, 8)
    }
  }
}

private func onboardingLabNumber(_ value: Double) -> String {
  if value == value.rounded() { return String(Int(value)) }
  var text = String(format: "%.3f", value)
  while text.contains("."), text.hasSuffix("0") || text.hasSuffix(".") {
    text.removeLast()
  }
  return text
}

private extension IntroHapticEvent {
  var swiftLiteral: String {
    "IntroHapticEvent(enabled: \(enabled), intensity: \(onboardingLabNumber(intensity)), style: .\(style.rawValue))"
  }
}

private extension OnboardingMotion {
  var swiftLiteral: String {
    """
    OnboardingMotion(
      timeScale: \(onboardingLabNumber(timeScale)),
      response: \(onboardingLabNumber(response)),
      dampingFraction: \(onboardingLabNumber(dampingFraction)),
      panelResponse: \(onboardingLabNumber(panelResponse)),
      panelDampingFraction: \(onboardingLabNumber(panelDampingFraction)),
      popResponse: \(onboardingLabNumber(popResponse)),
      popDampingFraction: \(onboardingLabNumber(popDampingFraction)),
      exitSpeedRatio: \(onboardingLabNumber(exitSpeedRatio)),
      staggerDelay: \(onboardingLabNumber(staggerDelay)),
      riseDistance: \(onboardingLabNumber(riseDistance)),
      entranceBlur: \(onboardingLabNumber(entranceBlur)),
      entranceScale: \(onboardingLabNumber(entranceScale)),
      debounce: \(onboardingLabNumber(debounce)),
      titleSize: \(onboardingLabNumber(titleSize)),
      titleLineHeight: \(onboardingLabNumber(titleLineHeight)),
      titleTracking: \(onboardingLabNumber(titleTracking)),
      wordStagger: \(onboardingLabNumber(wordStagger)),
      titleBlur: \(onboardingLabNumber(titleBlur)),
      titleRise: \(onboardingLabNumber(titleRise)),
      titleMode: .\(titleMode == .word ? "word" : titleMode == .letter ? "letter" : "line"),
      hapticMaster: \(onboardingLabNumber(hapticMaster)),
      continueHaptic: \(continueHaptic.swiftLiteral),
      logSetHaptic: \(logSetHaptic.swiftLiteral),
      setCheckHaptic: \(setCheckHaptic.swiftLiteral),
      zoneChangeHaptic: \(zoneChangeHaptic.swiftLiteral),
      watchesHaptic: \(watchesHaptic.swiftLiteral),
      getStartedHaptic: \(getStartedHaptic.swiftLiteral),
      heartbeatHaptic: .\(heartbeatHaptic == .off ? "off" : heartbeatHaptic == .zoneChange ? "zoneChange" : heartbeatHaptic == .firstBeats ? "firstBeats" : "everyBeat"),
      heartbeatHapticBeats: \(onboardingLabNumber(heartbeatHapticBeats)),
      startBPM: \(onboardingLabNumber(startBPM)),
      targetBPM: \(onboardingLabNumber(targetBPM)),
      zoneThreshold: \(onboardingLabNumber(zoneThreshold)),
      rampDelay: \(onboardingLabNumber(rampDelay)),
      rampDuration: \(onboardingLabNumber(rampDuration)),
      fluctuationRange: \(onboardingLabNumber(fluctuationRange)),
      fluctuationInterval: \(onboardingLabNumber(fluctuationInterval)),
      lubScale: \(onboardingLabNumber(lubScale)),
      dubScale: \(onboardingLabNumber(dubScale)),
      lubDubGap: \(onboardingLabNumber(lubDubGap)),
      zoneColorFade: \(onboardingLabNumber(zoneColorFade)),
      watchSlideDistance: \(onboardingLabNumber(watchSlideDistance)),
      watchRotation: \(onboardingLabNumber(watchRotation)),
      watchStagger: \(onboardingLabNumber(watchStagger)),
      watchDelay: \(onboardingLabNumber(watchDelay)),
      fieldHighlightRed: \(onboardingLabNumber(fieldHighlightRed)),
      fieldHighlightGreen: \(onboardingLabNumber(fieldHighlightGreen)),
      fieldHighlightBlue: \(onboardingLabNumber(fieldHighlightBlue)),
      fieldHighlightBrightness: \(onboardingLabNumber(fieldHighlightBrightness)),
      fieldHighlightOpacity: \(onboardingLabNumber(fieldHighlightOpacity)),
      fieldHighlightBorder: \(onboardingLabNumber(fieldHighlightBorder))
    )
    """
  }
}

private extension OnboardingDemo {
  var swiftLiteral: String {
    """
    OnboardingDemo(
      autoplay: \(autoplay),
      autoplayDelay: \(onboardingLabNumber(autoplayDelay)),
      showStepName: \(showStepName),
      restSeconds: \(onboardingLabNumber(restSeconds)),
      countdownFrozen: \(countdownFrozen),
      startStep: .\(String(describing: startStep)),
      continueVisible: \(continueVisible),
      continueAutoDelay: \(continueDelayLiteral)
    )
    """
  }

  var continueDelayLiteral: String {
    let body = continueAutoDelay
      .sorted { $0.key < $1.key }
      .map { "\($0.key): \(onboardingLabNumber($0.value))" }
      .joined(separator: ", ")
    return "[\(body)]"
  }
}
#endif

private struct IntroOnboardingHost: View {
  var startAt: IntroOnboardingStep
  @State private var motion = OnboardingMotion()
  @State private var demo: OnboardingDemo
  @State private var step: IntroOnboardingStep

  init(startAt: IntroOnboardingStep) {
    self.startAt = startAt
    _step = State(initialValue: startAt)
    var demo = OnboardingDemo()
    demo.startStep = startAt
    _demo = State(initialValue: demo)
  }

  var body: some View {
    IntroOnboardingView(motion: $motion, demo: $demo, step: $step, showsCloseButton: false)
  }
}

#Preview("Hero") {
  IntroOnboardingHost(startAt: .hero)
}

#Preview("Heart zone") {
  IntroOnboardingHost(startAt: .heartZone)
}
