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
    #if os(watchOS)
    Button(action: action) {
      HStack(spacing: compact ? 6 : 10) {
        Image(systemName: "checkmark")
          .qsFont(compact ? 14 : 18, weight: .black)
        Text("U ROCK")
          .qsFont(compact ? 15 : 20, weight: .black)
      }
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
      .padding(.vertical, compact ? 12 : 18)
      .background(Color.routineGreen)
      .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("You rock. Finish workout.")
    #else
    QSGlassButton(
      title: "U ROCK",
      systemImage: "checkmark",
      tint: Color.routineGreen,
      ink: .black,
      action: action
    )
    .accessibilityLabel("You rock. Finish workout.")
    #endif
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
        .qsFont(compact ? 20 : 42, weight: .black)
        .foregroundStyle(.black)
        .frame(width: compact ? 40 : 84, height: compact ? 40 : 84)
        .background(Color.routineGreen, in: Circle())

      Text("U ROCK!")
        .qsFont(compact ? 24 : 54, weight: .black)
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

struct ConfettiTuning {
  var gravity: Double
  var life: Double
  var speed: ClosedRange<Double>
  var width: ClosedRange<Double>
  var height: ClosedRange<Double>
  var count: Int
  /// Pieces fade out over this many final seconds of their life.
  var fadeTail: Double = 0.6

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
    count: 18,
    fadeTail: 0.53
  )

  /// Finish celebration: bigger burst, organic 150ms stagger, 300ms fade tail.
  static let finish = ConfettiTuning(
    gravity: 1450,
    life: 1.6,
    speed: 400...880,
    width: 5...10,
    height: 9...17,
    count: 74,
    fadeTail: 0.3
  )

  /// Smaller secondary pop when the monthly compound crosses a stage.
  static let stageUp = ConfettiTuning(
    gravity: 1300,
    life: 1.1,
    speed: 260...520,
    width: 4...8,
    height: 7...13,
    count: 22,
    fadeTail: 0.3
  )
}

struct ConfettiPiece {
  var vx: Double
  var vy: Double
  var size: CGSize
  var color: Color
  /// Degrees per second.
  var spin: Double
  var delay: Double
  var isRound: Bool
  /// Larger 4-point star that rotates slowly.
  var isSparkle: Bool = false

  private static let palette: [Color] = [
    .brandYellow, .routineGreen, .characterPurple, .characterOrange, .brand, .white,
  ]

  static func burst(compact: Bool) -> [ConfettiPiece] {
    pieces(tuning: compact ? .watch : .phone, delaySpread: 0.12)
  }

  /// Phase 2 of the finish celebration: dense confetti plus slow sparkles.
  static func finishBurst() -> [ConfettiPiece] {
    var all = pieces(tuning: .finish, delaySpread: 0.15)
    for index in 0..<10 {
      let angle = Double.random(in: (-0.9 * Double.pi)...(-0.1 * Double.pi))
      let speed = Double.random(in: 240...460)
      let diameter = Double.random(in: 14...20)
      all.append(
        ConfettiPiece(
          vx: cos(angle) * speed,
          vy: sin(angle) * speed,
          size: CGSize(width: diameter, height: diameter),
          color: palette[index % palette.count],
          spin: Double.random(in: -140...140),
          delay: Double.random(in: 0...0.15),
          isRound: false,
          isSparkle: true
        )
      )
    }
    return all
  }

  static func stageUpBurst() -> [ConfettiPiece] {
    pieces(tuning: .stageUp, delaySpread: 0.1)
  }

  private static func pieces(tuning: ConfettiTuning, delaySpread: Double) -> [ConfettiPiece] {
    (0..<tuning.count).map { index in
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
        delay: Double.random(in: 0...delaySpread),
        isRound: index % 5 == 0
      )
    }
  }
}

struct ConfettiCanvas: View {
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
          let fadeStart = max(0, tuning.life - tuning.fadeTail)
          let opacity = t < fadeStart ? 1 : max(0, 1 - (t - fadeStart) / (tuning.life - fadeStart))

          var layer = context
          layer.opacity = opacity
          layer.translateBy(x: x, y: y)
          layer.rotate(by: .degrees(piece.spin * t))

          let path: Path
          if piece.isSparkle {
            path = Self.sparklePath(radius: piece.size.height / 2)
          } else {
            let rect = CGRect(
              x: -piece.size.width / 2,
              y: -piece.size.height / 2,
              width: piece.size.width,
              height: piece.size.height
            )
            path = piece.isRound
              ? Path(ellipseIn: rect)
              : Path(roundedRect: rect, cornerRadius: 1.5)
          }
          layer.fill(path, with: .color(piece.color))
        }
      }
    }
  }

  /// Concave 4-point star centered on the origin.
  static func sparklePath(radius r: CGFloat) -> Path {
    var path = Path()
    let pinch = r * 0.2
    path.move(to: CGPoint(x: 0, y: -r))
    path.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: pinch, y: -pinch))
    path.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: pinch, y: pinch))
    path.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -pinch, y: pinch))
    path.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -pinch, y: -pinch))
    path.closeSubpath()
    return path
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

  #if os(iOS)
  /// "Boom-tss": strong impact, then a lighter one 80ms later.
  static func playFinishImpact() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    let heavy = UIImpactFeedbackGenerator(style: .heavy)
    heavy.prepare()
    heavy.impactOccurred(intensity: 1)
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(80))
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
  }

  /// One tap per shape swap while the character evolves.
  static func playEvolutionTick(_ intensity: Double) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: intensity)
  }

  static func playStageUpFeedback() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
  }
  #endif

  #if os(watchOS)
  static func playFinishImpact() {
    WKInterfaceDevice.current().play(.success)
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(80))
      WKInterfaceDevice.current().play(.click)
    }
  }
  #endif
}

/// Numbers captured at FINISH IT time, before the session is committed to history.
struct WorkoutFinishStats {
  var duration: TimeInterval
  var activeCalories: Double?
  var averageHeartRate: Double?
  var maxHeartRate: Double? = nil
  var sweatLiters: Double? = nil
  var startedAt: Date? = nil
  var endedAt: Date? = nil
  var workoutTitle: String = ""

  static func durationText(seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.towardZero)))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
  }
}

/// Photo + white receipt with a perforated tear — fiscal-note coupon.
struct WorkoutFinishFiscalNote: View {
  var stats: WorkoutFinishStats
  var compact: Bool = false
  var countStart: Date?
  var settled: Bool
  var songTitle: String = ""
  var songArtist: String = ""
  var isLoadingSong: Bool = false
  var onAddSong: (() -> Void)? = nil
  var phrase: String? = nil
  var onShuffle: (() -> Void)? = nil

  private var ink: Color { Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255) }

  var body: some View {
    #if os(iOS)
    if compact {
      compactBody
    } else {
      phoneBody
    }
    #else
    compactBody
    #endif
  }

  #if os(iOS)

  private var phoneBody: some View {
    let shownPhrase = phrase ?? WorkoutTapePhrase.line(seed: stats.startedAt)
    let hasSong = !songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return VStack(spacing: 0) {
      ReceiptTearShape(teeth: 18)
        .fill(Color.white)
        .frame(height: 12)
        .scaleEffect(y: -1)

      VStack(alignment: .leading, spacing: 22) {
        Color.clear
          .frame(maxWidth: .infinity)
          .frame(height: 210)
          .overlay {
            Image("ShareCharacter")
              .resizable()
              .scaledToFit()
          }
          .clipped()
          .accessibilityLabel("Character celebrating")

        HStack(alignment: .center, spacing: 10) {
          Text(shownPhrase)
            .font(.system(size: 32, weight: .black, design: .rounded))
            .foregroundStyle(ink)
            .lineSpacing(-1)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let onShuffle {
            Button(action: onShuffle) {
              Image(systemName: "shuffle")
                .font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .tint(.white)
            .foregroundStyle(.black)
            .accessibilityLabel("Shuffle phrase")
          }
        }

        if isLoadingSong {
          ProgressView()
            .frame(maxWidth: .infinity)
        } else if hasSong {
          songRow
        } else if onAddSong != nil {
          addSongButton
        }

        VStack(spacing: 10) {
          if !stats.workoutTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(stats.workoutTitle)
              .font(.system(size: 17, weight: .bold))
              .foregroundStyle(ink)
              .frame(maxWidth: .infinity, alignment: .leading)
              .lineLimit(2)
          }
          statRow("Total time") {
            CountUpText(
              target: stats.duration,
              start: countStart,
              settled: settled
            ) { WorkoutFinishStats.durationText(seconds: $0) }
          }
          // No reading, no line: a receipt full of dashes is not worth sharing.
          if hasValue(stats.activeCalories) {
            statRow("Active calories", symbol: "flame.fill", symbolColor: .orange) {
              optionalCount(stats.activeCalories) { "\(Int($0.rounded())) kcal" }
            }
          }
          if hasValue(stats.sweatLiters) {
            statRow("Sweat lost", symbol: "drop.fill", symbolColor: .brandYellow) {
              optionalCount(stats.sweatLiters) { String(format: "%.2f L", $0) }
            }
          }
          if hasValue(stats.averageHeartRate) {
            statRow("Avg heart rate", symbol: "heart.fill", symbolColor: .red) {
              optionalCount(stats.averageHeartRate) { "\(Int($0.rounded())) bpm" }
            }
          }
          if hasValue(stats.maxHeartRate) {
            statRow("Max heart rate", symbol: "bolt.heart.fill", symbolColor: .red) {
              optionalCount(stats.maxHeartRate) { "\(Int($0.rounded())) bpm" }
            }
          }
        }
      }
      .padding(.horizontal, 22)
      .padding(.top, 8)
      .padding(.bottom, 22)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.white)

      ReceiptTearShape(teeth: 18)
        .fill(Color.white)
        .frame(height: 12)
    }
    .frame(maxWidth: .infinity)
    .clipped()
  }

  private func hasValue(_ value: Double?) -> Bool {
    guard let value else { return false }
    return value.isFinite && value > 0
  }

  private var songRow: some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "music.note")
        .font(.system(size: 22, weight: .medium))
        .foregroundStyle(ink)
      VStack(alignment: .leading, spacing: 1) {
        if songArtist.isEmpty {
          Text(songTitle)
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(ink)
        } else {
          Text(songArtist)
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .foregroundStyle(ink)
          Text(songTitle)
            .font(.system(size: 17, weight: .regular, design: .rounded))
            .foregroundStyle(ink.opacity(0.72))
        }
      }
      Spacer(minLength: 8)
      if let onAddSong {
        Button("Edit", action: onAddSong)
          .font(.system(size: 15, weight: .semibold, design: .rounded))
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .controlSize(.small)
          .tint(.white)
          .foregroundStyle(.black)
      }
    }
  }

  private var addSongButton: some View {
    HStack {
      Spacer()
      Button(action: { onAddSong?() }) {
        Label("Add Song", systemImage: "music.note")
          .font(.system(size: 15, weight: .semibold, design: .rounded))
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.capsule)
      .controlSize(.small)
      .tint(.white)
      .foregroundStyle(.black)
      Spacer()
    }
  }

  private func statRow<Value: View>(
    _ label: String,
    symbol: String? = nil,
    symbolColor: Color = .primary,
    @ViewBuilder value: () -> Value
  ) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(label)
        .font(.system(size: 17, weight: .regular))
        .foregroundStyle(ink)
      Spacer(minLength: 8)
      if let symbol {
        Image(systemName: symbol)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(symbolColor)
      }
      value()
        .font(.system(size: 17, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(ink)
    }
  }
  #endif

  private var compactBody: some View {
    VStack(spacing: 0) {
      CharacterGIFArt(name: CharacterArt.celebrateAsset, fit: CharacterArt.celebratesWithEvolvedPose)
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .clipped()
        .overlay {
          Rectangle()
            .strokeBorder(Color.black, lineWidth: 1.2)
        }
        .zIndex(1)
        .accessibilityLabel("Character celebrating")

      VStack(spacing: 8) {
        receiptRow(label: "Total time") {
          CountUpText(
            target: stats.duration,
            start: countStart,
            settled: settled
          ) { WorkoutFinishStats.durationText(seconds: $0) }
        }
        receiptRow(label: "Calories") {
          optionalCount(stats.activeCalories) { "\(Int($0.rounded())) kcal" }
        }
        receiptRow(label: "Avg HR") {
          optionalCount(stats.averageHeartRate) { "\(Int($0.rounded())) bpm" }
        }
      }
      .padding(.horizontal, 8)
      .padding(.top, 12)
      .padding(.bottom, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.white)
      .padding(.top, -10)

      ReceiptTearShape(teeth: 14)
        .fill(Color.white)
        .frame(height: 8)
        .padding(.horizontal, 1)
        .allowsHitTesting(false)
    }
  }

  private func receiptRow(label: String, @ViewBuilder value: () -> some View) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Spacer(minLength: 4)
      value()
        .qsNumberFont(13, weight: .black)
        .monospacedDigit()
        .foregroundStyle(ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .tracking(0.4)
  }

  @ViewBuilder
  private func optionalCount(_ value: Double?, format: @escaping (Double) -> String) -> some View {
    if let value, value.isFinite, value > 0 {
      CountUpText(target: value, start: countStart, settled: settled, format: format)
    } else {
      Text("—")
    }
  }
}

enum WorkoutTapePhrase {
  static let lines = [
    "Contemplated life",
    "Sweated bullets",
    "Bargained hard",
    "Survived this",
    "Stared it down",
    "Held it together",
  ]

  static func index(seed: Date?) -> Int {
    let tick = Int((seed ?? .distantPast).timeIntervalSince1970)
    return abs(tick) % lines.count
  }

  static func line(at index: Int) -> String {
    let safe = abs(index) % lines.count
    return "\(lines[safe]) listening to:"
  }

  static func line(seed: Date?) -> String {
    line(at: index(seed: seed))
  }
}

struct CassetteTapeLabel: View {
  var phrase: String
  var songTitle: String
  var songArtist: String
  var isLoading: Bool
  var onTap: (() -> Void)?

  private var credit: String {
    let artist = songArtist.trimmingCharacters(in: .whitespacesAndNewlines)
    let title = songTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    if artist.isEmpty { return title.uppercased() }
    return "\(artist) - \(title)".uppercased()
  }

  var body: some View {
    Image("CassetteTape")
      .resizable()
      .scaledToFit()
      .overlay {
        VStack(spacing: 4) {
          Text(phrase)
            .font(.system(size: 15, weight: .black, design: .rounded))
            .multilineTextAlignment(.center)
          Text("LISTENING TO:")
            .font(.system(size: 13, weight: .black, design: .rounded))
          Spacer(minLength: 0)
          if isLoading {
            ProgressView()
              .controlSize(.small)
          } else if credit.isEmpty {
            if onTap != nil {
              tapeButton("Add Song", systemImage: "music.note", fill: Color.brand, ink: .white)
            }
          } else {
            if onTap != nil {
              tapeButton("Edit", systemImage: "music.note", fill: Color.black.opacity(0.55), ink: .white)
            }
            Text(credit)
              .font(.system(size: 12, weight: .black, design: .rounded))
              .multilineTextAlignment(.center)
              .lineLimit(2)
              .minimumScaleFactor(0.6)
          }
          Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 36)
        .padding(.top, 14)
        .padding(.bottom, 28)
      }
      .accessibilityElement(children: .combine)
  }

  private func tapeButton(_ title: String, systemImage: String, fill: Color, ink: Color) -> some View {
    Button(action: { onTap?() }) {
      Label(title, systemImage: systemImage)
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(fill, in: Capsule())
    }
    .buttonStyle(.plain)
    .disabled(onTap == nil)
  }
}

private struct CelebrationScrollMetrics: Equatable {
  var offset: CGFloat = 0
  var contentHeight: CGFloat = 0
  var containerHeight: CGFloat = 0

  var overflows: Bool { contentHeight > containerHeight + 1 }
}

/// Stays on screen while the celebration content is taller than the viewport.
/// The system indicator hides itself on iOS, which made the extra content easy to miss.
private struct CelebrationScrollBar: View {
  var metrics: CelebrationScrollMetrics

  var body: some View {
    GeometryReader { geo in
      let track = geo.size.height
      let visible = metrics.contentHeight > 0
        ? min(1, metrics.containerHeight / metrics.contentHeight)
        : 1
      let thumb = max(36, track * visible)
      let travel = max(0, metrics.contentHeight - metrics.containerHeight)
      let progress = travel > 0 ? min(1, max(0, metrics.offset / travel)) : 0
      Capsule()
        .fill(.white.opacity(0.55))
        .frame(width: 3, height: thumb)
        .offset(y: progress * max(0, track - thumb))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    .frame(width: 3)
    .opacity(metrics.overflows ? 1 : 0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Sawtooth tear at the bottom of a receipt / fiscal note.
struct ReceiptTearShape: Shape {
  var teeth: Int = 22

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let count = max(teeth, 2)
    let width = rect.width / CGFloat(count)
    path.move(to: CGPoint(x: 0, y: 0))
    for index in 0..<count {
      let leading = CGFloat(index) * width
      path.addLine(to: CGPoint(x: leading + width * 0.5, y: rect.height))
      path.addLine(to: CGPoint(x: leading + width, y: 0))
    }
    path.closeSubpath()
    return path
  }
}

/// Ease-out count-up driven by TimelineView; renders the final value once done.
private struct CountUpText: View {
  var target: Double
  var start: Date?
  var settled: Bool
  var duration: Double = 0.7
  var format: (Double) -> String

  @State private var finished = false

  var body: some View {
    Group {
      if finished || settled {
        Text(format(target))
      } else if let start {
        TimelineView(.animation) { timeline in
          let raw = min(1, max(0, timeline.date.timeIntervalSince(start) / duration))
          let eased = 1 - pow(1 - raw, 3)
          Text(format(target * eased))
        }
      } else {
        Text(format(0))
      }
    }
    .contentTransition(.identity)
    .task(id: start) {
      guard start != nil else { return }
      try? await Task.sleep(for: .seconds(duration + 0.05))
      finished = true
    }
  }
}

#if os(iOS)

/// Phase 0 — anticipation. Breathing pulse + glow while the last set is logged,
/// squash-and-overshoot on tap before handing off to the overlay.
struct FinishItButton: View {
  var action: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var breathing = false
  @State private var pressScale: CGFloat = 1
  @State private var firing = false

  var body: some View {
    QSGlassButton(
      title: "FINISH IT",
      systemImage: "checkmark",
      tint: Color.routineGreen,
      ink: .black,
      action: fire
    )
    .scaleEffect(pressScale * (breathing ? 1.03 : 1))
    .shadow(
      color: Color.routineGreen.opacity(breathing ? 0.5 : 0.22),
      radius: breathing ? 18 : 10
    )
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
        breathing = true
      }
    }
    .accessibilityLabel("Finish workout")
  }

  private func fire() {
    guard !firing else { return }
    firing = true
    guard !reduceMotion else {
      action()
      return
    }
    // Phase 1 impact: squash 0.92 → overshoot 1.15, then the overlay takes over.
    withAnimation(.easeIn(duration: 0.06)) { pressScale = 0.92 }
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(60))
      withAnimation(.easeOut(duration: 0.09)) { pressScale = 1.15 }
      try? await Task.sleep(for: .milliseconds(90))
      action()
    }
  }
}

/// Full-screen finish celebration. Timeline (ms):
/// 0 impact · 100–900 particles · 250 coupon · 400 text · 800 count-up · 1400 rest.
/// Any tap skips straight to the rest state. No auto-dismiss.
struct WorkoutFinishCelebrationView: View {
  var stats: WorkoutFinishStats
  var onDone: () -> Void
  var onSongChange: (String, String) -> Void = { _, _ in }

  @State private var songDraft = WorkoutSongDraft()
  @State private var savedSongTitle = ""
  @State private var savedSongArtist = ""
  @State private var sharePhrase = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var flashOpacity: Double = 0
  @State private var shockwave = false
  @State private var confetti: [ConfettiPiece] = []
  @State private var confettiLaunchedAt: Date?
  @State private var confettiPaused = false
  @State private var couponIn = false
  @State private var shakeX: CGFloat = 0
  @State private var headlineIn = false
  @State private var kickerIn = false
  @State private var countStart: Date?
  @State private var restState = false
  @State private var settledJump = false
  @State private var runTask: Task<Void, Never>?
  @State private var celebrationScroll = CelebrationScrollMetrics()

  private static let headlineLine1 = "YOU DID"
  private static let headlineLine2 = "THE THING."

  var body: some View {
    ZStack {
      FocusedWorkoutChrome.screenBackground
        .ignoresSafeArea()
        .onTapGesture { skipToRest() }

      if let confettiLaunchedAt {
        ConfettiCanvas(
          pieces: confetti,
          launchedAt: confettiLaunchedAt,
          tuning: .finish,
          paused: confettiPaused
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
      }

      shockwaveRing

      // Top stays in the safe area so the headline clears the status bar.
      // Bottom extends through the home-indicator strip.
      content
        .padding(.top, 16)
        .offset(x: shakeX)

      Color.white
        .opacity(flashOpacity * 0.25)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(FocusedWorkoutChrome.screenBackground.ignoresSafeArea())
    .persistentSystemOverlays(.visible)
    .onAppear {
      WorkoutCelebration.playFinishImpact()
      runTask = Task { @MainActor in await run() }
    }
    .onDisappear { runTask?.cancel() }
  }

  private var shockwaveRing: some View {
    Circle()
      .strokeBorder(Color.white, lineWidth: 2)
      .frame(width: 96, height: 96)
      .scaleEffect(shockwave ? 3.5 : 0.01)
      .opacity(shockwave ? 0 : 1)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      .padding(.bottom, 52)
      .allowsHitTesting(false)
  }

  private var content: some View {
    Group {
      if restState {
        ScrollView(.vertical) {
          VStack(spacing: 28) {
            headlineBlock
            WorkoutTapeCoupon(
              stats: stats,
              songTitle: savedSongTitle,
              songArtist: savedSongArtist,
              countStart: countStart,
              settled: settledJump,
              onCommit: { title, artist in
                savedSongTitle = title
                savedSongArtist = artist
                songDraft.title = title
                songDraft.artist = artist
                onSongChange(title, artist)
              },
              onPhraseChange: { sharePhrase = $0 }
            )
            #if os(iOS)
            VStack(spacing: 12) {
              Button(action: onDone) {
                Label("Done", systemImage: "flame.fill")
              }
              .font(.system(size: 17, weight: .semibold, design: .rounded))
              .buttonStyle(.glassProminent)
              .buttonBorderShape(.capsule)
              .buttonSizing(.flexible)
              .controlSize(.large)
              .tint(FocusedWorkoutChrome.liftGreen)
              .foregroundStyle(.black)

              Button(action: shareCard) {
                Label("Share the pain", systemImage: "square.and.arrow.up")
              }
              .font(.system(size: 17, weight: .semibold, design: .rounded))
              .buttonStyle(.glass)
              .buttonBorderShape(.capsule)
              .buttonSizing(.flexible)
              .controlSize(.large)
              .tint(.white)
              .foregroundStyle(.white)
            }
            #endif
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 24)
          .padding(.bottom, 8)
          .safeAreaPadding(.bottom)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CelebrationScrollMetrics.self) { geometry in
          CelebrationScrollMetrics(
            offset: geometry.contentOffset.y + geometry.contentInsets.top,
            contentHeight: geometry.contentSize.height,
            containerHeight: geometry.containerSize.height
          )
        } action: { _, metrics in
          celebrationScroll = metrics
        }
        .overlay(alignment: .trailing) {
          CelebrationScrollBar(metrics: celebrationScroll)
            .padding(.trailing, 6)
            .padding(.vertical, 10)
        }
        .ignoresSafeArea(edges: .bottom)
        .transition(.opacity)
      } else {
        VStack(spacing: 0) {
          VStack(spacing: 40) {
            headlineBlock
            WorkoutFinishFiscalNote(
              stats: stats,
              countStart: countStart,
              settled: settledJump
            )
            .opacity(couponIn ? 1 : 0)
            .offset(y: couponIn ? 0 : 360)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .contentShape(Rectangle())
          .onTapGesture { skipToRest() }
        }
      }
    }
    .padding(.horizontal, restState ? 0 : 24)
    .padding(.top, 4)
    .padding(.bottom, restState ? 0 : 8)
  }

  private var headlineBlock: some View {
    VStack(spacing: 12) {
      Text("WORKOUT COMPLETE!")
        .font(.title3.weight(.semibold))
        .tracking(1)
        .foregroundStyle(.white)
        .opacity(kickerIn ? 1 : 0)

      VStack(spacing: 0) {
        ViewThatFits(in: .horizontal) {
          headlineRow(Self.headlineLine1, size: 62, extraDelay: 0)
          headlineRow(Self.headlineLine1, size: 46, extraDelay: 0)
        }
        ViewThatFits(in: .horizontal) {
          headlineRow(Self.headlineLine2, size: 62, extraDelay: 0.12)
          headlineRow(Self.headlineLine2, size: 46, extraDelay: 0.12)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("YOU DID THE THING.")
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .textCase(.uppercase)
  }

  private func headlineRow(_ text: String, size: CGFloat, extraDelay: Double) -> some View {
    HStack(spacing: 0) {
      ForEach(Array(text.enumerated()), id: \.offset) { index, char in
        Text(String(char))
          .qsNumberFont(size, weight: .black)
          .foregroundStyle(.white)
          .opacity(headlineIn ? 1 : 0)
          .offset(y: headlineIn ? 0 : -20)
          .animation(characterDropAnimation(index: index, extraDelay: extraDelay), value: headlineIn)
      }
    }
    .fixedSize(horizontal: true, vertical: false)
    .frame(maxWidth: .infinity)
  }

  private func characterDropAnimation(index: Int, extraDelay: Double) -> Animation? {
    if settledJump { return nil }
    if reduceMotion { return .easeOut(duration: 0.25) }
    return .spring(response: 0.32, dampingFraction: 0.58)
      .delay(extraDelay + Double(index) * 0.04)
  }

  @MainActor
  private func run() async {
    withAnimation(.easeIn(duration: 0.06)) { flashOpacity = 1 }
    if !reduceMotion {
      withAnimation(.easeOut(duration: 0.35)) { shockwave = true }
      confetti = ConfettiPiece.finishBurst()
      confettiLaunchedAt = Date()
    }
    try? await Task.sleep(for: .milliseconds(60))
    guard !Task.isCancelled else { return }
    withAnimation(.easeOut(duration: 0.2)) { flashOpacity = 0 }

    try? await Task.sleep(for: .milliseconds(190))
    guard !Task.isCancelled else { return }
    if reduceMotion {
      withAnimation(.easeOut(duration: 0.3)) { couponIn = true }
    } else {
      withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { couponIn = true }
    }

    try? await Task.sleep(for: .milliseconds(150))
    guard !Task.isCancelled else { return }
    headlineIn = true
    withAnimation(.easeOut(duration: 0.25)) { kickerIn = true }

    if !reduceMotion {
      try? await Task.sleep(for: .milliseconds(30))
      guard !Task.isCancelled else { return }
      for x in [3.0, -3.0, 2.0, 0.0] {
        withAnimation(.linear(duration: 0.045)) { shakeX = x }
        try? await Task.sleep(for: .milliseconds(45))
        guard !Task.isCancelled else { return }
      }
    }

    try? await Task.sleep(for: .milliseconds(reduceMotion ? 370 : 220))
    guard !Task.isCancelled else { return }
    countStart = Date()

    try? await Task.sleep(for: .milliseconds(600))
    guard !Task.isCancelled else { return }
    withAnimation(.easeOut(duration: 0.25)) { restState = true }

    try? await Task.sleep(for: .milliseconds(900))
    guard !Task.isCancelled else { return }
    confettiPaused = true
  }

  private func shareCard() {
    let phrase = sharePhrase.isEmpty ? WorkoutTapePhrase.line(seed: stats.startedAt) : sharePhrase
    let card = WorkoutShareCard(
      title: savedSongTitle,
      artist: savedSongArtist,
      phrase: phrase,
      stats: stats
    )
    .frame(width: 360)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 3
    if let image = renderer.uiImage {
      WorkoutSharePresenter.present(
        image: image,
        caption: WorkoutShareCaption.text(
          phrase: phrase,
          title: savedSongTitle,
          artist: savedSongArtist
        )
      )
    }
  }

  private func skipToRest() {
    guard !restState else { return }
    runTask?.cancel()
    settledJump = true
    flashOpacity = 0
    shockwave = true
    confettiLaunchedAt = nil
    shakeX = 0
    couponIn = true
    headlineIn = true
    kickerIn = true
    countStart = nil
    restState = true
  }
}

#endif

#if os(watchOS)

struct FinishItButton: View {
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: "checkmark")
          .qsFont(14, weight: .black)
        Text("FINISH IT")
          .qsFont(15, weight: .black)
      }
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
      .background(Color.routineGreen, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Finish workout")
  }
}

/// Compact scroll page — same coupon as iPhone, sized for the Watch.
struct WorkoutFinishCelebrationView: View {
  var stats: WorkoutFinishStats
  var onDone: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appeared = false
  @State private var countStart: Date?
  @State private var confetti: [ConfettiPiece] = []
  @State private var confettiLaunchedAt: Date?
  @State private var confettiPaused = false

  var body: some View {
    GeometryReader { geo in
      page(topInset: geo.safeAreaInsets.top)
        .ignoresSafeArea()
    }
  }

  private func page(topInset: CGFloat) -> some View {
    ZStack {
      Color.black

      if let confettiLaunchedAt {
        ConfettiCanvas(
          pieces: confetti,
          launchedAt: confettiLaunchedAt,
          tuning: .watch,
          paused: confettiPaused
        )
        .allowsHitTesting(false)
      }

      ScrollView {
        VStack(spacing: 10) {
          Text("WORKOUT COMPLETE!")
            .qsFont(11, weight: .semibold)
            .tracking(0.8)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .textCase(.uppercase)
            .opacity(appeared ? 1 : 0)

          VStack(spacing: -2) {
            Text("YOU DID")
            Text("THE THING.")
          }
          .qsNumberFont(22, weight: .black)
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .minimumScaleFactor(0.7)
          .textCase(.uppercase)
          .opacity(appeared ? 1 : 0)

          WorkoutFinishFiscalNote(
            stats: stats,
            compact: true,
            countStart: countStart,
            settled: false
          )
          .opacity(appeared ? 1 : 0)
          .offset(y: appeared ? 0 : 24)

          Button(action: onDone) {
            HStack(spacing: 4) {
              Image(systemName: "flame.fill")
                .qsFont(12, weight: .bold)
              Text("Done, well done")
                .qsFont(13, weight: .bold)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
          }
          .buttonStyle(.plain)
          .padding(.top, 6)
        }
        .padding(.horizontal, 4)
        .padding(.top, topInset)
        .padding(.bottom, 8)
        .clockShade()
      }
    }
    .navigationBarBackButtonHidden(true)
    .onAppear {
      WorkoutCelebration.playFinishImpact()
      if !reduceMotion {
        confetti = ConfettiPiece.burst(compact: true)
        confettiLaunchedAt = Date()
      }
      withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.42, dampingFraction: 0.78)) {
        appeared = true
      }
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(350))
        countStart = Date()
        try? await Task.sleep(for: .seconds(1.6))
        confettiPaused = true
      }
    }
  }
}

#endif
