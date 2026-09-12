import SwiftUI
import WatchKit

/// Rest timer screen, pushed when the user opens an exercise from the session.
/// The action button cycles through the set: Rest (start) -> Skip Rest (counting) -> GO LIFT (done).
struct WatchRestView: View {
  let exercise: ExerciseTemplate
  @Binding var completedSets: [UUID: Int]
  /// Whether the shared rest timer currently belongs to this exercise.
  let isActiveExercise: Bool
  @Bindable var restTimer: RestTimerManager
  var sessionCompletedSets: Int
  var sessionTargetSets: Int
  var speechToken: Int = 0
  var speechText: String = CharacterSpeechLine.start
  var onRest: () -> Void
  var onSkip: () -> Void
  var onGoLift: () -> Void
  /// Tap a completed set square (0-based) to undo that set and any after it.
  var onUncompleteSet: (Int) -> Void = { _ in }

  private var completed: Int { completedSets[exercise.id] ?? 0 }
  private var allSetsDone: Bool { completed >= exercise.targetSets }

  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var selectedPage = 0
  @State private var showBurst = false
  @State private var burstToken = 0
  @State private var burstDuration: TimeInterval = CharacterArt.watchRestOverlayDuration

  private enum Phase: Equatable {
    case idle      // waiting to start the next rest
    case resting   // countdown running
    case finished  // hit zero -> brief "GO LIFT" flash, then back to idle
  }

  private var phase: Phase {
    guard isActiveExercise else { return .idle }
    if restTimer.isActive { return .resting }
    if restTimer.isFinished { return .finished }
    return .idle
  }

  private var bigNumber: String {
    switch phase {
    case .idle: return "\(exercise.restSeconds)"
    case .resting: return "\(max(0, Int(ceil(restTimer.timeRemaining))))"
    case .finished: return "00"
    }
  }

  private var zoneColor: Color {
    hkManager.heartRateZone?.restColor ?? .brand
  }

  private var zoneForeground: Color {
    hkManager.heartRateZone?.usesDarkForeground == true ? .black : .white
  }

  private var onWhite: Color {
    hkManager.heartRateZone?.onWhiteFill ?? .black
  }

  private var completedSetInk: Color {
    hkManager.heartRateZone?.markOnWhite ?? Color.brand
  }

  private var zoneChromeScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  var body: some View {
    Group {
      if characterEnabled {
        TabView(selection: $selectedPage) {
          restPage
            .tag(0)
          characterPage
            .tag(1)
        }
        .tabViewStyle(.verticalPage)
      } else {
        restPage
      }
    }
    .overlay {
      if characterEnabled, showBurst {
        WatchRestBurstOverlay(
          progress: CharacterProgress(
            completedSets: sessionCompletedSets,
            totalSets: sessionTargetSets
          ),
          duration: burstDuration,
          speechText: CharacterSpeechLine.logSet,
          speechToken: burstToken,
          onDismiss: finishBurst
        )
      }
    }
    .navigationTitle(exercise.name)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(false)
    .toolbarColorScheme(zoneChromeScheme, for: .navigationBar)
    .animation(.easeInOut(duration: 0.25), value: hkManager.heartRateZone)
    .task(id: phase) {
      guard phase == .finished else { return }
      try? await Task.sleep(for: .seconds(1.5))
      onGoLift()
    }
    .task(id: restTimer.isActive ? restTimer.startedAt : nil) {
      runBurstIfNeeded()
    }
  }

  private func runBurstIfNeeded() {
    guard characterEnabled else {
      finishBurst()
      return
    }
    guard let remaining = CharacterArt.watchRestOverlayRemaining(
      since: restTimer.isActive ? restTimer.startedAt : nil
    ) else {
      finishBurst()
      return
    }
    burstToken += 1
    burstDuration = remaining
    showBurst = true
  }

  private func finishBurst() {
    burstToken += 1
    var transaction = Transaction()
    transaction.animation = nil
    withTransaction(transaction) { showBurst = false }
  }

  private var restPage: some View {
    VStack(spacing: 4) {
      bpmRow

      setRow

      Text(bigNumber)
        .font(.qsNumber(64, weight: .black))
        .fontWidth(.compressed)
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: bigNumber)
        .frame(maxWidth: .infinity)
        .frame(height: 52)

      actionButton
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .animation(.easeInOut(duration: 0.2), value: phase)
    .containerBackground(zoneColor, for: .navigation)
    // Force chrome redraw when zone changes mid-rest (watchOS can cache backgrounds).
    .id(hkManager.heartRateZone?.rawValue ?? -1)
  }

  private var characterPage: some View {
    CharacterProgressCard(
      name: characterName,
      progress: CharacterProgress(
        completedSets: sessionCompletedSets,
        totalSets: sessionTargetSets
      ),
      heartRate: hkManager.heartRate,
      zone: hkManager.heartRateZone,
      style: .watch,
      activeCalories: hkManager.activeCalories,
      restStartedAt: restTimer.isActive ? restTimer.startedAt : nil,
      startSpeechToken: speechToken,
      speechText: speechText
    )
    .containerBackground(Color.characterPurple, for: .navigation)
  }

  private var setRow: some View {
    HStack(spacing: 8) {
      ForEach(0..<exercise.targetSets, id: \.self) { i in
        setSquare(index: i)
      }
    }
    .id("\(completed)-\(phase)")
  }

  private func setSquare(index: Int) -> some View {
    // Log Set increments `completed` immediately, then rest runs for that set.
    // During rest the active square is outlined, not filled; it turns white when rest ends.
    let restingIndex = (phase == .resting && completed > 0) ? completed - 1 : nil
    let done = index < completed && index != restingIndex
    let isRestingSet = index == restingIndex

    return Button {
      guard done else { return }
      onUncompleteSet(index)
    } label: {
      Text("\(index + 1)")
        .font(.qsNumber(17))
        .foregroundStyle(done ? completedSetInk : zoneForeground)
        .frame(width: 30, height: 30)
        .background(done ? Color.white : zoneForeground.opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
          if isRestingSet {
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(zoneForeground, lineWidth: 2)
          }
        }
    }
    .buttonStyle(.plain)
    .allowsHitTesting(done)
  }

  @ViewBuilder
  private var actionButton: some View {
    switch phase {
    case .idle:
      if allSetsDone {
        HStack(alignment: .center, spacing: 6) {
          Image(systemName: "checkmark")
          Text("Completed")
        }
        .font(.body.bold())
        .foregroundStyle(onWhite)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
      } else {
        Button(action: onRest) {
          HStack(alignment: .center, spacing: 6) {
            Image(systemName: "dumbbell.fill")
            Text("Log Set")
          }
          .font(.body.bold())
          .foregroundStyle(onWhite)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .background(.white)
          .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
      }

    case .resting:
      Button(action: onSkip) {
        Text("Skip Rest")
          .font(.body.bold())
          .foregroundStyle(zoneForeground)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .overlay {
            RoundedRectangle(cornerRadius: 10)
              .strokeBorder(zoneForeground, lineWidth: 1.5)
          }
      }
      .buttonStyle(.plain)

    case .finished:
      Text("GO LIFT")
        .font(.title3.weight(.black))
        .fontWidth(.compressed)
        .foregroundStyle(onWhite)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
  }

  private var bpmRow: some View {
    HStack(spacing: 2) {
      Image(systemName: "heart.fill")
        .font(.caption2.bold())
        .foregroundStyle(zoneForeground.opacity(0.85))
      Text("\(bpmText) BPM")
        .font(.qsNumber(13))
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity)
    .debugHeartRateZoneControl(hkManager)
  }

  private var bpmText: String {
    hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
  }
}

/// Free-floating rest modal (no exercise / set binding). Opened when the iPhone
/// starts a loose rest timer, or when the shared timer has no exercise id.
struct WatchFreeRestView: View {
  var restTimer: RestTimerManager
  var sessionCompletedSets: Int = 0
  var sessionTargetSets: Int = 0
  var onSkip: () -> Void
  var onDone: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.dismiss) private var dismiss
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var selectedPage = 0
  @State private var showBurst = false
  @State private var burstToken = 0
  @State private var burstDuration: TimeInterval = CharacterArt.watchRestOverlayDuration

  private var isResting: Bool { restTimer.isActive }
  private var isFinished: Bool { restTimer.isFinished }

  private var bigNumber: String {
    if isResting { return "\(max(0, Int(ceil(restTimer.timeRemaining))))" }
    if isFinished { return "00" }
    return "--"
  }

  private var zoneColor: Color {
    hkManager.heartRateZone?.restColor ?? .brand
  }

  private var zoneForeground: Color {
    hkManager.heartRateZone?.usesDarkForeground == true ? .black : .white
  }

  private var onWhite: Color {
    hkManager.heartRateZone?.onWhiteFill ?? .black
  }

  private var zoneChromeScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  var body: some View {
    Group {
      if characterEnabled {
        TabView(selection: $selectedPage) {
          freeRestPage
            .tag(0)
          CharacterProgressCard(
            name: characterName,
            progress: CharacterProgress(
              completedSets: sessionCompletedSets,
              totalSets: sessionTargetSets
            ),
            heartRate: hkManager.heartRate,
            zone: hkManager.heartRateZone,
            style: .watch,
            activeCalories: hkManager.activeCalories,
            restStartedAt: restTimer.isActive ? restTimer.startedAt : nil
          )
          .containerBackground(Color.characterPurple, for: .navigation)
          .tag(1)
        }
        .tabViewStyle(.verticalPage)
      } else {
        freeRestPage
      }
    }
    .overlay {
      if characterEnabled, showBurst {
        WatchRestBurstOverlay(
          progress: CharacterProgress(
            completedSets: sessionCompletedSets,
            totalSets: sessionTargetSets
          ),
          duration: burstDuration,
          onDismiss: finishBurst
        )
      }
    }
    .navigationTitle("Rest")
    .navigationBarTitleDisplayMode(.inline)
    .toolbarColorScheme(zoneChromeScheme, for: .navigationBar)
    .task(id: isFinished) {
      guard isFinished else { return }
      try? await Task.sleep(for: .seconds(1.5))
      onDone()
      dismiss()
    }
    .task(id: restTimer.isActive ? restTimer.startedAt : nil) {
      runBurstIfNeeded()
    }
  }

  private func runBurstIfNeeded() {
    guard characterEnabled else {
      finishBurst()
      return
    }
    guard let remaining = CharacterArt.watchRestOverlayRemaining(
      since: restTimer.isActive ? restTimer.startedAt : nil
    ) else {
      finishBurst()
      return
    }
    burstToken += 1
    burstDuration = remaining
    showBurst = true
  }

  private func finishBurst() {
    burstToken += 1
    var transaction = Transaction()
    transaction.animation = nil
    withTransaction(transaction) { showBurst = false }
  }

  private var freeRestPage: some View {
    VStack(spacing: 8) {
      Text(isFinished ? "DONE" : "RESTING")
        .font(.caption.bold())
        .tracking(1)
        .foregroundStyle(zoneForeground.opacity(0.9))

      Text(bigNumber)
        .font(.qsNumber(64, weight: .black))
        .fontWidth(.compressed)
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: bigNumber)
        .frame(maxWidth: .infinity)
        .frame(height: 52)

      if isResting {
        Button(action: onSkip) {
          Text("Skip Rest")
            .font(.body.bold())
            .foregroundStyle(zoneForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .overlay {
              RoundedRectangle(cornerRadius: 10)
                .strokeBorder(zoneForeground, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
      } else if isFinished {
        Text("GO LIFT")
          .font(.title3.weight(.black))
          .fontWidth(.compressed)
          .foregroundStyle(onWhite)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 8)
          .background(.white)
          .clipShape(RoundedRectangle(cornerRadius: 10))
      }

      HStack(spacing: 2) {
        Image(systemName: "heart.fill")
          .font(.caption2.bold())
          .foregroundStyle(zoneForeground.opacity(0.85))
        Text(bpmText)
          .font(.qsNumber(13))
          .monospacedDigit()
          .foregroundStyle(zoneForeground)
        Text("BPM")
          .font(.caption.bold())
          .foregroundStyle(zoneForeground)
      }
      .padding(.top, 2)
      .padding(.bottom, 4)
      .debugHeartRateZoneControl(hkManager)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .containerBackground(zoneColor, for: .navigation)
    .id(hkManager.heartRateZone?.rawValue ?? -1)
  }

  private var bpmText: String {
    hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
  }
}

/// Transparent rest celebration: GIF + HP fill over the live timer (no page swipe).
private struct WatchRestBurstOverlay: View {
  var progress: CharacterProgress
  var duration: TimeInterval
  var speechText: String? = nil
  var speechToken: Int = 1
  var onDismiss: () -> Void

  @State private var landed = false
  @State private var squash = false
  @State private var launched = false
  @State private var flash: Double = 0
  @State private var ring: Double = 0
  @State private var hpIn = false
  @State private var bob = false
  @State private var dismissing = false
  @State private var shownFraction: Double = 0
  @State private var gainBump = false
  @State private var tipGlow = false
  @State private var shimmer: Double = 1

  private let artSide: CGFloat = 86

  var body: some View {
    ZStack {
      backdropGlow

      VStack(spacing: 8) {
        hpBar
          .frame(width: artSide)
          .offset(y: hpIn ? 0 : -12)
          .opacity(hpIn && !launched ? 1 : 0)
          .scaleEffect(x: launched ? 0.45 : 1, y: launched ? 0.2 : 1)

        ZStack {
          Circle()
            .stroke(Color.white.opacity(0.85 * (1 - ring)), lineWidth: 3)
            .frame(width: artSide, height: artSide)
            .scaleEffect(0.55 + ring * 1.15)
            .opacity(landed && !launched ? 1 : 0)

          Color.clear
            .frame(width: artSide, height: artSide)
            .overlay {
              CharacterGIFArt(name: CharacterArt.rest)
                .scaledToFill()
            }
            .clipped()
            .overlay {
              Rectangle()
                .strokeBorder(Color.black, lineWidth: 2)
            }
            .overlay {
              Color.white.opacity(flash)
            }
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
        }
        .scaleEffect(x: gifScaleX, y: gifScaleY)
        .rotationEffect(.degrees(gifRotation))
        .offset(y: gifOffsetY)
        .opacity(launched ? 0 : (landed ? 1 : 0))
      }
      .overlay(alignment: .top) {
        CharacterSpeechOverlay(
          token: landed ? max(speechToken, 1) : 0,
          text: speechText ?? CharacterSpeechLine.logSet,
          compact: true,
          holdDuration: duration,
          restPoseActive: landed && !launched,
          popAnchor: .bottom
        )
        .padding(.top, 2)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(.horizontal, 6)
    .padding(.top, 2)
    .contentShape(Rectangle())
    .onTapGesture { dismiss(haptic: true) }
    .onAppear(perform: playIntro)
    .task(id: duration) {
      let wait = max(0.4, duration)
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled, !dismissing else { return }
      dismiss(haptic: false)
    }
  }

  private var gifScaleX: CGFloat {
    if launched { return 0.16 }
    if squash { return 1.22 }
    return landed ? 1 : 0.18
  }

  private var gifScaleY: CGFloat {
    if launched { return 0.55 }
    if squash { return 0.68 }
    return landed ? 1 : 0.18
  }

  private var gifRotation: Double {
    if launched { return 22 }
    return landed ? 0 : -16
  }

  private var gifOffsetY: CGFloat {
    if launched { return -56 }
    if landed { return bob ? -3 : 3 }
    return 34
  }

  private var backdropGlow: some View {
    Circle()
      .fill(
        RadialGradient(
          stops: [
            .init(color: .black.opacity(0.9), location: 0),
            .init(color: .black.opacity(0.62), location: 0.42),
            .init(color: .black.opacity(0.18), location: 0.72),
            .init(color: .clear, location: 1)
          ],
          center: .center,
          startRadius: 0,
          endRadius: 120
        )
      )
      .frame(width: 236, height: 236)
      .blur(radius: 18)
      .offset(y: -6)
      .scaleEffect(backdropScale)
      .opacity(backdropOpacity)
      .allowsHitTesting(false)
  }

  private var backdropScale: CGFloat {
    if launched { return 0.28 }
    return landed ? 1 : 0.2
  }

  private var backdropOpacity: Double {
    launched ? 0 : (landed ? 1 : 0)
  }

  private var hpBar: some View {
    HStack(spacing: 6) {
      Text("HP")
        .font(.system(size: 11, weight: .black))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.55), radius: 1, y: 1)
        .scaleEffect(gainBump ? 1.16 : 1)

      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.black.opacity(0.72))
        .frame(height: 18)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            let inset: CGFloat = 2
            let innerW = max(0, geo.size.width - inset * 2)
            let innerH = max(0, geo.size.height - inset * 2)
            let fillW = max(innerH, innerW * max(0.04, shownFraction))
            RoundedRectangle(cornerRadius: 2, style: .continuous)
              .fill(Color.brandYellow)
              .frame(width: fillW, height: innerH)
              .overlay(alignment: .trailing) {
                Rectangle()
                  .fill(.white)
                  .frame(width: tipGlow ? 4 : 1.5)
                  .opacity(tipGlow ? 1 : 0.4)
              }
              .overlay {
                LinearGradient(
                  colors: [.clear, .white.opacity(0.85), .clear],
                  startPoint: .leading,
                  endPoint: .trailing
                )
                .frame(width: max(14, fillW * 0.35))
                .offset(x: (fillW + 20) * (shimmer - 0.5))
                .opacity(shimmer >= 1 ? 0 : 1)
              }
              .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
              .padding(inset)
          }
        }
        .scaleEffect(x: gainBump ? 1.02 : 1, y: gainBump ? 1.18 : 1)
        .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
    }
  }

  private func playIntro() {
    shownFraction = CharacterProgress(
      completedSets: max(0, progress.completedSets - 1),
      totalSets: progress.totalSets
    ).fraction

    withAnimation(.spring(response: 0.4, dampingFraction: 0.52)) {
      landed = true
    }
    withAnimation(.easeOut(duration: 0.08)) { flash = 0.72 }
    withAnimation(.easeOut(duration: 0.45)) { ring = 1 }

    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(90))
      withAnimation(.easeOut(duration: 0.22)) { flash = 0 }

      try? await Task.sleep(for: .milliseconds(70))
      withAnimation(.spring(response: 0.42, dampingFraction: 0.7)) { hpIn = true }
      playHP()

      withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
        bob = true
      }
    }
  }

  private func playHP() {
    shimmer = 0
    tipGlow = true
    gainBump = true
    withAnimation(.spring(response: 0.55, dampingFraction: 0.68)) {
      shownFraction = progress.fraction
    }
    withAnimation(.easeInOut(duration: 0.7)) { shimmer = 1 }

    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(160))
      withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { gainBump = false }
      try? await Task.sleep(for: .milliseconds(400))
      withAnimation(.easeOut(duration: 0.3)) { tipGlow = false }
    }
  }

  private func dismiss(haptic: Bool) {
    guard !dismissing else { return }
    dismissing = true
    if haptic { playDismissHaptic() }

    withAnimation(.easeIn(duration: 0.08)) { squash = true }
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(70))
      withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
        launched = true
        hpIn = false
      }
      try? await Task.sleep(for: .milliseconds(280))
      onDismiss()
    }
  }

  private func playDismissHaptic() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    WKInterfaceDevice.current().play(.click)
  }
}
