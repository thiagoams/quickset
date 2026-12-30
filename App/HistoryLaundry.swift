import SwiftUI

// MARK: - Numbers

/// Sweat from calories. A guess with real physics behind it, not a measurement.
enum SweatEstimate {
  /// About 80% of active energy leaves as heat, and a liter of sweat carries off about 580 kcal.
  static let litersPerKcal = 0.8 / 580
  /// Stand-in for workouts saved without calories.
  private static let fallbackKcalPerMinute = 6.0
  private static let longestCountedWorkout: TimeInterval = 3 * 60 * 60

  static func kcal(for session: WorkoutSession) -> Double {
    if let cal = session.activeCalories, cal.isFinite, cal > 0 {
      return min(cal, 9_999)
    }
    guard let end = session.endDate else { return 0 }
    let length = min(max(0, end.timeIntervalSince(session.startDate)), longestCountedWorkout)
    return length / 60 * fallbackKcalPerMinute
  }

  static func liters(for session: WorkoutSession) -> Double {
    kcal(for: session) * litersPerKcal
  }
}

/// How bad one workout left the socks.
enum SockFilth: CaseIterable {
  case fresh, used, ripe, toxic

  init(kcal: Double) {
    switch kcal {
    case ..<200: self = .fresh
    case ..<330: self = .used
    case ..<500: self = .ripe
    default: self = .toxic
    }
  }

  init(session: WorkoutSession) {
    self.init(kcal: SweatEstimate.kcal(for: session))
  }

  var imageName: String {
    switch self {
    case .fresh: return "TubeSocksPair"
    case .used: return "SocksUsed"
    case .ripe: return "SocksRipe"
    case .toxic: return "SocksToxic"
    }
  }

  var verdict: String {
    switch self {
    case .fresh: return "Barely damp. Were you even there?"
    case .used: return "Smells like effort."
    case .ripe: return "Do not put this near your face."
    case .toxic: return "Disgusting. Proud of you."
    }
  }
}

/// One month of workouts, counted in sweat and socks.
struct LaundryMonth {
  /// "November"
  var name: String
  /// "NOV"
  var tag: String
  var dayCount: Int
  var isCurrent: Bool
  /// Oldest first, the order they hang on the rope.
  var sessions: [WorkoutSession]
  /// One decimal, the same number the card shows, so comparisons add up on screen.
  var liters: Double

  init(name: String, tag: String, dayCount: Int, isCurrent: Bool, sessions: [WorkoutSession]) {
    self.name = name
    self.tag = tag
    self.dayCount = dayCount
    self.isCurrent = isCurrent
    self.sessions = sessions.sorted { $0.startDate < $1.startDate }
    self.liters = Self.rounded(sessions.reduce(0) { $0 + SweatEstimate.liters(for: $1) })
  }

  var pairs: Int { sessions.count }

  static func rounded(_ value: Double) -> Double { (value * 10).rounded() / 10 }

  static func text(_ liters: Double) -> String { String(format: "%.1f", liters) }
}

/// What fills each kettlebell. The best month so far, with some room left on top.
struct LaundryScale {
  private static let headroom = 1.15
  /// Three workouts a week for a month. Keeps a first workout from filling the glass.
  private static let minimumPairs = 12
  private static let typicalWorkoutKcal = 300.0

  var liters: Double
  var pairs: Double

  init(bestLiters: Double, bestPairs: Int) {
    let minimumLiters = Double(Self.minimumPairs) * Self.typicalWorkoutKcal * SweatEstimate.litersPerKcal
    liters = max(bestLiters, minimumLiters) * Self.headroom
    pairs = Double(max(bestPairs, Self.minimumPairs)) * Self.headroom
  }

  func sweatFill(_ month: LaundryMonth) -> Double { min(1, month.liters / liters) }
  func socksFill(_ month: LaundryMonth) -> Double { min(1, Double(month.pairs) / pairs) }
}

// MARK: - What the character says

enum LaundryLine {
  static let emptyRoom = "Smells too good in here. Fix it."
  private static let beerCanLiters = 0.355

  static func sweat(_ month: LaundryMonth, previous: LaundryMonth?) -> [String] {
    guard let worst = worstSession(in: month) else { return ["Bone dry. Go lift."] }

    let cans = Int((month.liters / beerCanLiters).rounded())
    let total = LaundryMonth.text(month.liters)
    var lines = [
      cans < 1
        ? "\(total) L. Not even a beer can."
        : "\(total) L. That's \(cans) beer \(cans == 1 ? "can" : "cans") of\u{00A0}you."
    ]

    if let previous {
      let gap = LaundryMonth.rounded(month.liters - previous.liters)
      let size = LaundryMonth.text(abs(gap))
      if gap == 0 {
        lines.append("Exactly as sweaty as \(previous.name).")
      } else if gap > 0 {
        lines.append("\(size) L sweatier than \(previous.name).")
      } else if month.isCurrent {
        lines.append("\(size) L left to beat \(previous.name).")
      } else {
        lines.append("\(size) L drier than \(previous.name).")
      }
    }

    let liters = String(format: "%.2f", SweatEstimate.liters(for: worst))
    lines.append("\(worst.historyTitle.uppercased()), \(day(worst)): \(liters)\u{00A0}L. \(reaction(to: worst))")
    return lines
  }

  static func socks(_ month: LaundryMonth, previous: LaundryMonth?) -> [String] {
    guard let worst = worstSession(in: month) else { return ["No socks. Suspiciously clean."] }

    var lines: [String] = []
    if let previous {
      let gap = month.pairs - previous.pairs
      let size = "\(abs(gap)) \(abs(gap) == 1 ? "pair" : "pairs")"
      if gap == 0 {
        lines.append("Tied with \(previous.name).")
      } else {
        lines.append("\(size) \(gap > 0 ? "ahead of" : "behind") \(previous.name).")
      }
    }
    lines.append("\(month.pairs) \(month.pairs == 1 ? "pair" : "pairs"). Nobody visits anymore.")

    switch SockFilth(session: worst) {
    case .ripe, .toxic: lines.append("The \(day(worst)) pair is legally a weapon.")
    case .fresh, .used: lines.append("The \(day(worst)) pair is still wearable.")
    }
    return lines
  }

  static func day(_ session: WorkoutSession) -> String {
    dayFormatter.string(from: session.startDate)
  }

  private static func worstSession(in month: LaundryMonth) -> WorkoutSession? {
    month.sessions.max { SweatEstimate.kcal(for: $0) < SweatEstimate.kcal(for: $1) }
  }

  private static func reaction(to session: WorkoutSession) -> String {
    switch SockFilth(session: session) {
    case .fresh: return "Barely damp."
    case .used: return "Smells like effort."
    case .ripe, .toxic: return "Disgusting. Proud."
    }
  }

  private static let dayFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    // The space doesn't break, so a balloon never splits a date in two.
    df.dateFormat = "MMM\u{00A0}d"
    return df
  }()
}

// MARK: - Rope

/// One pair per workout, hung on the day it happened. A gap in the rope is a gap in the month.
struct SockRope: View {
  var month: LaundryMonth
  var onOpen: (WorkoutSession) -> Void

  static let sockSize = CGSize(width: 32, height: 41)
  /// Rope, sag, sock and stink. What the rope needs below its ends.
  static let height: CGFloat = 78
  private static let sag: CGFloat = 34
  private static let margin: CGFloat = 8
  /// Pegs left waiting on a rope with no socks.
  private static let barePegs = 5

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let days = month.sessions.map { Calendar.current.component(.day, from: $0.startDate) }
      let spots = Self.positions(days: days, dayCount: month.dayCount, width: width)

      RopeCurve(sag: Self.sag)
        .stroke(Color(red: 0.17, green: 0.14, blue: 0.11), lineWidth: 4.5)
      RopeCurve(sag: Self.sag)
        .stroke(Color(red: 0.85, green: 0.75, blue: 0.54), lineWidth: 2)

      if month.sessions.isEmpty {
        ForEach(0..<Self.barePegs, id: \.self) { index in
          let x = width * (CGFloat(index) + 0.5) / CGFloat(Self.barePegs) - Self.sockSize.width / 2
          MissingSocks(lean: Double((index * 37) % 9) - 4)
            .offset(x: x, y: RopeCurve.drop(at: x + Self.sockSize.width / 2, width: width, sag: Self.sag) - 5)
        }
      }

      ForEach(Array(zip(month.sessions, spots).enumerated()), id: \.element.0.id) { index, item in
        HangingSocks(
          session: item.0,
          lean: Double((days[index] * 37) % 9) - 4,
          onOpen: { onOpen(item.0) }
        )
        .offset(
          x: item.1,
          y: RopeCurve.drop(at: item.1 + Self.sockSize.width / 2, width: width, sag: Self.sag) - 5
        )
      }
    }
    .frame(height: Self.height)
  }

  /// Left edge of each pair. Days set the place, then crowded pairs spread enough to stay tappable.
  static func positions(days: [Int], dayCount: Int, width: CGFloat) -> [CGFloat] {
    guard !days.isEmpty else { return [] }
    let last = max(margin, width - margin - sockSize.width)
    let span = last - margin
    let gap = min(10, span / CGFloat(max(1, days.count - 1)))

    var spots = days.map { day in
      margin + span * CGFloat(day - 1) / CGFloat(max(1, dayCount - 1))
    }
    for i in spots.indices.dropFirst() {
      spots[i] = max(spots[i], spots[i - 1] + gap)
    }
    spots[spots.count - 1] = min(spots[spots.count - 1], last)
    for i in spots.indices.dropLast().reversed() {
      spots[i] = min(spots[i], spots[i + 1] - gap)
    }
    return spots
  }
}

private struct RopeCurve: Shape {
  var sag: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: -4, y: 0))
    path.addQuadCurve(
      to: CGPoint(x: rect.width + 4, y: 0),
      control: CGPoint(x: rect.width / 2, y: sag)
    )
    return path
  }

  /// How far the rope hangs at `x`.
  static func drop(at x: CGFloat, width: CGFloat, sag: CGFloat) -> CGFloat {
    let t = (x + 4) / (width + 8)
    return sag * 2 * t * (1 - t)
  }
}

private struct HangingSocks: View {
  var session: WorkoutSession
  var lean: Double
  var onOpen: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var swings = 0
  @State private var openTask: Task<Void, Never>?

  private var filth: SockFilth { SockFilth(session: session) }

  var body: some View {
    Button(action: tap) {
      ZStack(alignment: .topLeading) {
        Image(filth.imageName)
          .resizable()
          .scaledToFit()
          .frame(width: SockRope.sockSize.width, height: SockRope.sockSize.height)
          .rotationEffect(.degrees(lean), anchor: UnitPoint(x: 0.56, y: 0))
          .offset(y: 5)
        ClothesPeg()
          .offset(x: 17)
        if filth == .toxic {
          StinkLines(moves: !reduceMotion)
            .offset(x: 4, y: 47)
        }
      }
      .frame(width: SockRope.sockSize.width, height: 62, alignment: .topLeading)
      .contentShape(Rectangle())
      .keyframeAnimator(initialValue: 0.0, trigger: swings) { view, angle in
        view.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.56, y: 0.08))
      } keyframes: { _ in
        CubicKeyframe(17, duration: 0.13)
        CubicKeyframe(-12, duration: 0.17)
        CubicKeyframe(6, duration: 0.17)
        CubicKeyframe(0, duration: 0.2)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      "\(session.historyTitle), \(LaundryLine.day(session)), \(String(format: "%.2f", SweatEstimate.liters(for: session))) liters of sweat"
    )
    .accessibilityHint("Shows workout details")
    .onDisappear { openTask?.cancel() }
  }

  /// The pair swings first, then the workout opens.
  private func tap() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    openTask?.cancel()
    guard !reduceMotion else {
      onOpen()
      return
    }
    swings += 1
    openTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(480))
      guard !Task.isCancelled else { return }
      onOpen()
    }
  }
}

/// The shadow of a pair that hasn't been earned yet.
private struct MissingSocks: View {
  var lean: Double

  var body: some View {
    ZStack(alignment: .topLeading) {
      Image(SockFilth.fresh.imageName)
        .resizable()
        .renderingMode(.template)
        .scaledToFit()
        .foregroundStyle(.black.opacity(0.18))
        .frame(width: SockRope.sockSize.width, height: SockRope.sockSize.height)
        .rotationEffect(.degrees(lean), anchor: UnitPoint(x: 0.56, y: 0))
        .offset(y: 5)
      ClothesPeg()
        .offset(x: 17)
    }
    .frame(width: SockRope.sockSize.width, height: 62, alignment: .topLeading)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct ClothesPeg: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
      .fill(Color(red: 0.79, green: 0.56, blue: 0.31))
      .strokeBorder(Color(red: 0.17, green: 0.14, blue: 0.11), lineWidth: 1.2)
      .frame(width: 5, height: 14)
  }
}

private struct StinkLines: View {
  var moves: Bool

  var body: some View {
    if moves {
      squiggles
        .phaseAnimator([false, true]) { view, low in
          view.offset(y: low ? 3 : 0).opacity(low ? 0.45 : 1)
        } animation: { _ in
          .easeInOut(duration: 0.9)
        }
    } else {
      squiggles
    }
  }

  private var squiggles: some View {
    Path { path in
      for x in [4.0, 11.0, 18.0] {
        path.move(to: CGPoint(x: x, y: 1))
        path.addQuadCurve(to: CGPoint(x: x, y: 7), control: CGPoint(x: x - 3, y: 4))
        path.addQuadCurve(to: CGPoint(x: x, y: 13), control: CGPoint(x: x + 3, y: 10))
      }
    }
    .stroke(
      Color(red: 0.42, green: 0.48, blue: 0.11),
      style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
    )
    .frame(width: 22, height: 14)
  }
}

// MARK: - Workout details

/// The pair from this workout, up close.
struct WorkoutSocksCard: View {
  var session: WorkoutSession

  private static let ink = Color(red: 0.11, green: 0.09, blue: 0.02)

  var body: some View {
    let filth = SockFilth(session: session)

    HStack(spacing: 18) {
      Image(filth.imageName)
        .resizable()
        .scaledToFit()
        .frame(width: 88, height: 112)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
          Text("\(String(format: "%.2f", SweatEstimate.liters(for: session))) L")
            .qsNumberFont(34, weight: .heavy)
          Text("of sweat")
            .qsNumberFont(18)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        Text(caption)
          .font(.subheadline.weight(.semibold))
        Text(filth.verdict)
          .font(.subheadline.weight(.black))
          .padding(.top, 8)
      }
      .foregroundStyle(Self.ink)
      .fixedSize(horizontal: false, vertical: true)

      Spacer(minLength: 0)
    }
    .padding(16)
    .background(
      Color(red: 0.89, green: 0.87, blue: 0.84),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .accessibilityElement(children: .combine)
  }

  /// Says where the number comes from, since it is a guess either way.
  private var caption: String {
    let minutes = max(0, Int((session.endDate ?? session.startDate).timeIntervalSince(session.startDate) / 60))
    let time = "\(minutes) \(minutes == 1 ? "minute" : "minutes")"
    guard let kcal = session.activeCalories, kcal.isFinite, kcal > 0 else {
      return "Guessed from \(time)"
    }
    return "\(Int(min(kcal, 9_999))) kcal in \(time)"
  }
}
