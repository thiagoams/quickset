import SwiftUI
#if os(watchOS)
import WatchKit
#else
import UIKit
#endif

struct URockButton: View {
  var compact: Bool = false
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: compact ? 6 : 10) {
        Image(systemName: "checkmark")
          .font(.system(size: compact ? 14 : 18, weight: .black))
        Text("U ROCK")
          .font(.system(size: compact ? 15 : 20, weight: .black))
      }
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
      .padding(.vertical, compact ? 12 : 18)
      .background(Color.routineGreen)
      .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("You rock. Finish workout.")
  }
}

/// Full-screen finish burst: white flash, confetti cannon, impact rings and the U ROCK banner.
struct WorkoutCelebrationOverlay: View {
  var compact: Bool = false

  /// Held in state so a parent redraw (elapsed timer, heart rate…) can't relaunch the burst.
  @State private var confetti: [ConfettiPiece] = []
  @State private var launchedAt: Date?
  @State private var dim = false
  @State private var flash = true
  @State private var banner = false
  @State private var rings = false
  @State private var settled = false

  private var tuning: ConfettiTuning { compact ? .watch : .phone }

  var body: some View {
    ZStack {
      Color.black.opacity(dim ? 0.55 : 0)

      impactRings

      if let launchedAt {
        ConfettiCanvas(pieces: confetti, launchedAt: launchedAt, tuning: tuning, paused: settled)
      }

      bannerView

      Color.white.opacity(flash ? 0.85 : 0)
    }
    .allowsHitTesting(false)
    .onAppear(perform: run)
  }

  private var impactRings: some View {
    ZStack {
      ring(color: .white, delay: 0)
      ring(color: .routineGreen, delay: 0.08)
      ring(color: .brandYellow, delay: 0.16)
    }
  }

  private func ring(color: Color, delay: Double) -> some View {
    Circle()
      .strokeBorder(color, lineWidth: compact ? 3 : 6)
      .frame(width: compact ? 26 : 64, height: compact ? 26 : 64)
      .scaleEffect(rings ? (compact ? 6.5 : 7.5) : 0.2)
      .opacity(rings ? 0 : 0.9)
      .animation(.easeOut(duration: 0.8).delay(delay), value: rings)
  }

  private var bannerView: some View {
    VStack(spacing: compact ? 6 : 14) {
      Image(systemName: "checkmark")
        .font(.system(size: compact ? 20 : 42, weight: .black))
        .foregroundStyle(.black)
        .frame(width: compact ? 40 : 84, height: compact ? 40 : 84)
        .background(Color.routineGreen, in: Circle())

      Text("U ROCK!")
        .font(.system(size: compact ? 24 : 54, weight: .black))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
    .scaleEffect(banner ? 1 : 0.35)
    .rotationEffect(.degrees(banner ? 0 : -12))
    .opacity(banner ? 1 : 0)
  }

  private func run() {
    guard launchedAt == nil else { return }
    confetti = ConfettiPiece.burst(compact: compact)
    launchedAt = Date()

    withAnimation(.easeOut(duration: 0.18)) { dim = true }
    withAnimation(.easeOut(duration: 0.4)) { flash = false }
    withAnimation(.spring(response: 0.45, dampingFraction: 0.52)) { banner = true }
    rings = true

    Task { @MainActor in
      try? await Task.sleep(for: .seconds(tuning.life + 0.2))
      settled = true
    }
  }
}

private struct ConfettiTuning {
  var gravity: Double
  var life: Double
  var speed: ClosedRange<Double>
  var width: ClosedRange<Double>
  var height: ClosedRange<Double>
  var count: Int

  static let phone = ConfettiTuning(
    gravity: 1500,
    life: 1.6,
    speed: 380...820,
    width: 6...11,
    height: 10...19,
    count: 46
  )

  static let watch = ConfettiTuning(
    gravity: 700,
    life: 1.4,
    speed: 150...330,
    width: 3...5,
    height: 5...10,
    count: 18
  )
}

private struct ConfettiPiece {
  var vx: Double
  var vy: Double
  var size: CGSize
  var color: Color
  /// Degrees per second.
  var spin: Double
  var delay: Double
  var isRound: Bool

  static func burst(compact: Bool) -> [ConfettiPiece] {
    let tuning: ConfettiTuning = compact ? .watch : .phone
    let palette: [Color] = [
      .brandYellow, .routineGreen, .characterPurple, .characterOrange, .brand, .white,
    ]

    return (0..<tuning.count).map { index in
      // Upward fan so gravity can arc every piece back down.
      let angle = Double.random(in: (-0.94 * Double.pi)...(-0.06 * Double.pi))
      let speed = Double.random(in: tuning.speed)
      return ConfettiPiece(
        vx: cos(angle) * speed,
        vy: sin(angle) * speed,
        size: CGSize(
          width: Double.random(in: tuning.width),
          height: Double.random(in: tuning.height)
        ),
        color: palette[index % palette.count],
        spin: Double.random(in: -540...540),
        delay: Double.random(in: 0...0.12),
        isRound: index % 5 == 0
      )
    }
  }
}

private struct ConfettiCanvas: View {
  let pieces: [ConfettiPiece]
  let launchedAt: Date
  let tuning: ConfettiTuning
  let paused: Bool

  var body: some View {
    TimelineView(.animation(paused: paused)) { timeline in
      Canvas { context, size in
        let now = timeline.date.timeIntervalSince(launchedAt)
        let origin = CGPoint(x: size.width / 2, y: size.height / 2)

        for piece in pieces {
          let t = now - piece.delay
          guard t > 0, t < tuning.life else { continue }

          let x = origin.x + piece.vx * t
          let y = origin.y + piece.vy * t + 0.5 * tuning.gravity * t * t
          let fadeStart = tuning.life * 0.62
          let opacity = t < fadeStart ? 1 : max(0, 1 - (t - fadeStart) / (tuning.life - fadeStart))

          var layer = context
          layer.opacity = opacity
          layer.translateBy(x: x, y: y)
          layer.rotate(by: .degrees(piece.spin * t))

          let rect = CGRect(
            x: -piece.size.width / 2,
            y: -piece.size.height / 2,
            width: piece.size.width,
            height: piece.size.height
          )
          let path = piece.isRound
            ? Path(ellipseIn: rect)
            : Path(roundedRect: rect, cornerRadius: 1.5)
          layer.fill(path, with: .color(piece.color))
        }
      }
    }
  }
}

enum WorkoutCelebration {
  /// How long the overlay needs before the screen may be torn down.
  static var overlayDuration: TimeInterval {
    #if os(watchOS)
    1.5
    #else
    1.8
    #endif
  }

  static func playFeedback() {
    #if os(watchOS)
    WKInterfaceDevice.current().play(.success)
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(260))
      WKInterfaceDevice.current().play(.click)
    }
    #else
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    Task { @MainActor in
      let impact = UIImpactFeedbackGenerator(style: .heavy)
      impact.prepare()
      for delay in [180, 320] {
        try? await Task.sleep(for: .milliseconds(delay))
        impact.impactOccurred()
      }
    }
    #endif
  }
}
