import SwiftUI
import UIKit

/// Full screen, played once per stage. The character turns into white light, flickers between
/// the old and the new shape faster and faster, then a flash shows the new stage in color.
/// A tap skips to the reveal.
struct EvolutionScene: View {
  var change: EvolutionStage.Change
  var onDone: () -> Void

  @AppStorage(AppPreferenceKey.characterName) private var savedName = CharacterDefaults.name
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityDimFlashingLights) private var dimFlashingLights

  /// 0 is full color, 1 is a white shape.
  @State private var glow = 0.0
  @State private var showsNew = false
  @State private var scale: CGFloat = 1
  @State private var flash = 0.0
  @State private var chargeStart: Date?
  @State private var revealed = false
  @State private var flexing = false
  @State private var titleIn = false
  @State private var buttonIn = false
  @State private var confetti: [ConfettiPiece] = []
  @State private var confettiLaunchedAt: Date?
  @State private var runTask: Task<Void, Never>?

  private static let yellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  private static let rayYellow = Color(red: 1, green: 0.84, blue: 0)
  private static let ink = FocusedWorkoutChrome.screenBackground

  /// Seconds each shape stays up. An odd count, so it ends on the new one. Two swaps make one
  /// flash, so nothing here may go under 0.17: that is the 3 flashes a second safety limit.
  private static let swaps: [Double] =
    [0.5, 0.42, 0.35, 0.29, 0.24, 0.2] + Array(repeating: 0.17, count: 9)

  private var isCalm: Bool { reduceMotion || dimFlashingLights }

  private var name: String {
    let trimmed = savedName.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
  }

  var body: some View {
    ZStack {
      (revealed ? Self.yellow : Self.ink)
        .ignoresSafeArea()

      VStack(spacing: 0) {
        title
          .frame(height: 132, alignment: .bottom)
          .padding(.top, 8)
          .zIndex(1)

        GeometryReader { geo in
          figure(height: figureHeight(in: geo.size))
            .frame(width: geo.size.width, height: geo.size.height)
            .background { backdrop }
        }

        VStack(spacing: 14) {
          messageBox
          // Holds its height while empty, so the box above stays put.
          Color.clear
            .frame(height: 56)
            .overlay { footer }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .zIndex(1)
      }

      if let confettiLaunchedAt {
        ConfettiCanvas(pieces: confetti, launchedAt: confettiLaunchedAt, tuning: .finish, paused: false)
          .ignoresSafeArea()
          .allowsHitTesting(false)
      }

      Color.white
        .opacity(flash)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
    .contentShape(Rectangle())
    .onTapGesture { skip() }
    .statusBarHidden()
    .accessibilityAddTraits(.isModal)
    .onAppear {
      AccessibilityNotification.Announcement("\(name) is evolving").post()
      runTask = Task { @MainActor in await run() }
    }
    .onDisappear { runTask?.cancel() }
  }

  // MARK: - Character

  /// Both shapes share one height and one foot line, so only the body changes.
  private func figure(height: CGFloat) -> some View {
    ZStack(alignment: .bottom) {
      form(change.from, asset: change.from.homeAsset, height: height)
        .opacity(showsNew ? 0 : 1)
      form(change.to, asset: flexing ? change.to.liftAssets[0] : change.to.homeAsset, height: height)
        .opacity(showsNew ? 1 : 0)
    }
    .brightness(glow)
    .scaleEffect(scale, anchor: .bottom)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(revealed ? "\(name), \(change.to.title)" : name)
  }

  @ViewBuilder
  private func form(_ stage: EvolutionStage, asset: String, height: CGFloat) -> some View {
    if stage.isDrawn || stage == change.from {
      CharacterGIFArt(name: asset, fit: true)
        .id(asset)
        .frame(width: height * (CharacterArt.sessionCanvasAspect(for: asset) ?? 1), height: height)
    } else {
      // Only the Developer preview gets here: the real scene waits for the art.
      Image("EvolutionSilhouette")
        .resizable()
        .scaledToFit()
        .frame(height: height * 0.9)
        .padding(.bottom, height * 0.07)
    }
  }

  private func figureHeight(in size: CGSize) -> CGFloat {
    let assets = [change.from.homeAsset, change.to.homeAsset, change.to.liftAssets[0]]
    let widest = assets.compactMap { CharacterArt.sessionCanvasAspect(for: $0) }.max() ?? 1
    return min(size.height, size.width / widest)
  }

  @ViewBuilder
  private var backdrop: some View {
    if revealed {
      TimelineView(.animation(minimumInterval: 1 / 30, paused: isCalm)) { context in
        let seconds = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
        Sunburst(rays: 12)
          .fill(Self.rayYellow)
          .frame(width: 1800, height: 1800)
          .rotationEffect(.degrees(isCalm ? 0 : seconds * 6))
      }
    } else {
      // Without the light, the black outline and hair get lost in the dark.
      RadialGradient(
        colors: [Color(red: 72 / 255, green: 78 / 255, blue: 98 / 255), Self.ink],
        center: .center,
        startRadius: 40,
        endRadius: 330
      )
      .frame(width: 900, height: 900)
      if let chargeStart, !isCalm {
        ChargeLines(startedAt: chargeStart)
          .frame(width: 900, height: 900)
      }
    }
  }

  // MARK: - Text

  private var title: some View {
    VStack(spacing: -4) {
      Text("\(change.to.workoutsNeeded, format: .number.grouping(.never)) WORKOUTS LATER")
        .font(.headline.weight(.black))
        .fontWidth(.expanded)
      Text(change.to.title)
        .font(.system(size: 92, weight: .black))
        .fontWidth(.expanded)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
    }
    .foregroundStyle(Self.ink)
    .padding(.horizontal, 20)
    .scaleEffect(titleIn || isCalm ? 1 : 2.4)
    .opacity(titleIn ? 1 : 0)
    .accessibilityElement(children: .combine)
    .accessibilityHidden(!titleIn)
  }

  private var message: String {
    if revealed { return "\(name) EVOLVED INTO \(change.to.title)!" }
    return chargeStart == nil ? "HOLD ON…" : "\(name) IS EVOLVING!"
  }

  private var messageBox: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(message)
        .font(.title3.weight(.black))
        .fontWidth(.expanded)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .id(message)
        .transition(.blurReplace)
      if revealed {
        Text(change.to.evolvedLine)
          .font(.callout.weight(.semibold))
          .fontDesign(.rounded)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
      }
    }
    .foregroundStyle(Self.ink)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 18)
    .frame(height: 104)
    .background {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(.white)
        .padding(4)
        .background(Self.ink, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
  }

  @ViewBuilder
  private var footer: some View {
    if buttonIn {
      Button(action: onDone) {
        Text("Hell yeah")
      }
      .font(.system(size: 17, weight: .semibold, design: .rounded))
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.capsule)
      .buttonSizing(.flexible)
      .controlSize(.large)
      .tint(Self.ink)
      .foregroundStyle(.white)
      .transition(.opacity)
    } else if !revealed {
      Button("Tap to skip", action: skip)
        .font(.footnote.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.6))
    }
  }

  // MARK: - Timeline

  @MainActor
  private func run() async {
    let art = [change.from.homeAsset, change.to.homeAsset, change.to.liftAssets[0]]
    await prewarmCharacterGIFs(art)
    guard await wait(1.4) else { return }

    withAnimation(.easeOut(duration: 0.3)) { chargeStart = Date() }
    WorkoutCelebration.playEvolutionTick(1)
    withAnimation(.easeIn(duration: 0.7)) { glow = 1 }
    guard await wait(isCalm ? 1.6 : 0.9) else { return }

    if !isCalm {
      withAnimation(.easeIn(duration: Self.swaps.reduce(0, +))) { scale = 1.1 }
      for (index, hold) in Self.swaps.enumerated() {
        showsNew.toggle()
        WorkoutCelebration.playEvolutionTick(0.3 + 0.7 * Double(index) / Double(Self.swaps.count))
        guard await wait(hold) else { return }
      }
    }
    await reveal()
  }

  @MainActor
  private func reveal() async {
    if isCalm {
      withAnimation(.easeInOut(duration: 0.7)) { show() }
    } else {
      withAnimation(.easeIn(duration: 0.12)) { flash = 1 }
      guard await wait(0.16) else { return }
      show()
      scale = 1.25
      confetti = ConfettiPiece.finishBurst()
      confettiLaunchedAt = Date()
      withAnimation(.easeOut(duration: 0.7)) { flash = 0 }
      withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { scale = 1 }
    }
    WorkoutCelebration.playFinishImpact()
    AccessibilityNotification.Announcement("\(name) evolved into \(change.to.title)").post()

    guard await wait(0.25) else { return }
    withAnimation(isCalm ? .easeOut(duration: 0.3) : .spring(response: 0.34, dampingFraction: 0.62)) { titleIn = true }
    WorkoutCelebration.playStageUpFeedback()

    guard await wait(0.9) else { return }
    withAnimation(.easeOut(duration: 0.25)) { buttonIn = true }

    guard await wait(2.2) else { return }
    flexing = false
  }

  /// The new stage in color, flexing.
  private func show() {
    showsNew = true
    glow = 0
    flexing = true
    revealed = true
  }

  private func skip() {
    guard !revealed else { return }
    runTask?.cancel()
    runTask = Task { @MainActor in await reveal() }
  }

  /// False when the scene was skipped or closed meanwhile.
  private func wait(_ seconds: Double) async -> Bool {
    try? await Task.sleep(for: .seconds(seconds))
    return !Task.isCancelled
  }
}

/// Light pulled into the character while it charges.
private struct ChargeLines: View {
  var startedAt: Date

  var body: some View {
    TimelineView(.animation) { timeline in
      Canvas { context, size in
        let elapsed = timeline.date.timeIntervalSince(startedAt)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for index in 0..<min(54, Int(elapsed * 16)) {
          let angle = Double(index) * 2.39996
          let period = 0.8 + Double(index % 7) * 0.1
          let progress = (elapsed / period + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
          let radius = 440 - 370 * progress * progress
          let length = 14 + 34 * progress
          var line = Path()
          line.move(to: CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
          line.addLine(to: CGPoint(
            x: center.x + cos(angle) * (radius + length),
            y: center.y + sin(angle) * (radius + length)
          ))
          context.stroke(
            line,
            with: .color((index % 3 == 0 ? FocusedWorkoutChrome.liftGreen : .white).opacity(sin(.pi * progress))),
            style: StrokeStyle(lineWidth: 3, lineCap: .round)
          )
        }
      }
    }
    .accessibilityHidden(true)
  }
}

private struct Sunburst: Shape {
  var rays: Int

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let step = Double.pi / Double(rays)
    for ray in 0..<rays {
      let start = Double(ray) * 2 * step
      path.move(to: center)
      path.addArc(
        center: center,
        radius: rect.width / 2,
        startAngle: .radians(start),
        endAngle: .radians(start + step),
        clockwise: false
      )
      path.closeSubpath()
    }
    return path
  }
}
