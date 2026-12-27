import SwiftUI

/// The card taken off the stage: it flies up from its place, tilts with a finger, turns over
/// with a tap, and flies back when closed. Shown in a clear full-screen cover.
struct CardInHand: View {
  var title: String
  var stats: [FreakPackStat]
  /// Where the card sits on the stage, in window coordinates. Asked for each time, since the
  /// phone may turn while the card is up.
  var stagePlace: () -> CGRect
  @ObservedObject var motion: FreakPackMotion
  /// The big card is on screen, so the one on the stage can go.
  var onTaken: () -> Void
  /// The card is back in its place.
  var onReturned: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @State private var isUp = false
  @State private var isLeaving = false
  @State private var angle = 0.0
  @State private var held = CGPoint.zero
  @State private var grip: CGFloat = 0

  private static let flight = 0.7
  private static let flightBack = 0.42

  var body: some View {
    GeometryReader { geo in
      let window = geo.frame(in: .global)
      let width = min(288, geo.size.width - 64, max(120, geo.size.height - 180) * FreakPackTiltedCard.aspect)
      let height = width / FreakPackTiltedCard.aspect
      let center = CGPoint(x: geo.size.width / 2, y: max(geo.size.height * 0.437, height / 2 + 64))
      let isHome = !isUp && !reduceMotion
      let origin = stagePlace()

      ZStack {
        ZStack {
          Rectangle().fill(.ultraThinMaterial)
          Color.black.opacity(0.8)
        }
        .opacity(isUp ? 1 : 0)
        .onTapGesture(perform: close)
        .accessibilityHidden(true)

        card
          .frame(width: width, height: height)
          .contentShape(.rect)
          .onTapGesture(perform: flip)
          .gesture(tilt(in: CGSize(width: width, height: height)))
          .accessibilityElement()
          .accessibilityLabel("\(title) card")
          .accessibilityValue(stats.map { "\($0.name) \($0.value)" }.joined(separator: ", "))
          .accessibilityAddTraits(.isButton)
          .accessibilityHint("Flips the card")
          .accessibilityAction(.default, flip)
          .scaleEffect(isHome ? origin.width / width : 1)
          .position(
            x: isHome ? origin.midX - window.minX : center.x,
            y: isHome ? origin.midY - window.minY : center.y
          )
          .opacity(isUp || !reduceMotion ? 1 : 0)

        Text(reduceMotion ? "Tap to flip." : "Drag to tilt. Tap to flip.")
          .font(.subheadline)
          .foregroundStyle(.white.opacity(0.7))
          .position(x: center.x, y: center.y + height / 2 + 38)
          .opacity(isUp ? 1 : 0)
          .accessibilityHidden(true)
      }
    }
    .ignoresSafeArea()
    .overlay(alignment: .topTrailing) {
      Button("Close the card", systemImage: "xmark", action: close)
        .labelStyle(.iconOnly)
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .contentShape(.circle)
        .glassEffect(.regular.interactive(), in: .circle)
        .buttonStyle(.plain)
        .padding(.trailing, 16)
        // On its side the phone has no safe area on top.
        .padding(.top, verticalSizeClass == .compact ? 16 : 0)
        .opacity(isUp ? 1 : 0)
    }
    .background { LightStatusBar() }
    .preferredColorScheme(.dark)
    .accessibilityAction(.escape, close)
    .onAppear(perform: takeUp)
  }

  private var card: some View {
    TimelineView(.animation(paused: reduceMotion)) { timeline in
      let time = timeline.date.timeIntervalSinceReferenceDate
      FreakPackTiltedCard(
        title: title,
        stats: stats,
        light: reduceMotion ? .zero : motion.light(at: time),
        held: held,
        grip: grip,
        angle: angle,
        time: time
      )
    }
  }

  private func takeUp() {
    guard !isUp else { return }
    onTaken()
    playImpact(.rigid)
    guard !reduceMotion else {
      withAnimation(.easeOut(duration: 0.2)) { isUp = true }
      return
    }
    motion.start()
    let tuning = FreakPackTuning.defaults
    withAnimation(.spring(duration: Self.flight, bounce: 0.18)) { isUp = true }
    withAnimation(.timingCurve(0.08, tuning.spinCurveSharpness, 0.2, 1, duration: tuning.spinDuration)) {
      angle = tuning.spinTurns * 360
    }
  }

  private func flip() {
    guard isUp, !isLeaving else { return }
    playImpact(.soft, intensity: 0.7)
    withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.2)) { angle += 180 }
  }

  private func tilt(in size: CGSize) -> some Gesture {
    DragGesture(minimumDistance: 6)
      .onChanged { drag in
        guard !reduceMotion, !isLeaving else { return }
        let reach = { (value: CGFloat, side: CGFloat) in min(1, max(-1, (value - side / 2) / (side * 0.6))) }
        withAnimation(.interactiveSpring) {
          held = CGPoint(x: reach(drag.location.x, size.width), y: reach(drag.location.y, size.height))
          grip = 1
        }
      }
      .onEnded { _ in
        withAnimation(.spring(duration: 0.6, bounce: 0.3)) { grip = 0 }
      }
  }

  private func close() {
    guard isUp, !isLeaving else { return }
    isLeaving = true
    let length = reduceMotion ? 0.2 : Self.flightBack
    withAnimation(.easeInOut(duration: length)) {
      isUp = false
      grip = 0
      // Face forward again, whichever way is closer.
      if !reduceMotion { angle = (angle / 360).rounded() * 360 }
    } completion: {
      onReturned()
    }
  }
}
