import Charts
import SwiftUI

// MARK: - Numbers

/// A finished workout's heart rate, matched with the sets that caused it.
struct WorkoutHeart {
  /// Sets logged in the same moment: one set, a drop set, or both halves of a superset.
  struct Round {
    var start: Date
    var end: Date
    var entries: [SetEntry]
    var exercises: [LoggedExercise]
  }

  /// Which exercise was behind each part of the curve.
  struct Efforts {
    /// Rounds in a row on the same exercise. Supersets come back to it later.
    struct Stretch: Identifiable {
      var id: Int
      var exercises: [LoggedExercise]
      var start: Date
      var end: Date

      var key: [UUID] { exercises.map(\.id) }
    }

    struct Effort {
      var peak: Int
      var average: Int
      var zone: HeartRateZone
    }

    var rounds: [Round]
    var stretches: [Stretch]
    var byStretch: [[UUID]: Effort]
    var byExercise: [UUID: Effort]
    /// The one that pushed the heart rate highest.
    var hardest: [LoggedExercise]
  }

  var breakdown: HeartRateZoneBreakdown
  var start: Date
  var end: Date
  var peak: HeartRateZoneBreakdown.Sample
  /// Thinned out for drawing. Highs and lows survive.
  var curve: [HeartRateZoneBreakdown.Sample]
  /// Nil when the sets were all logged at the end, so nobody knows when each one happened.
  var efforts: Efforts?

  /// Heart rate keeps climbing for a moment after the set is logged.
  private static let lag: TimeInterval = 20
  /// Sets closer than this were logged together.
  private static let roundGap: TimeInterval = 3
  private static let maxCurvePoints = 320

  init?(breakdown: HeartRateZoneBreakdown, session: WorkoutSession, exercises: [LoggedExercise]) {
    guard let first = breakdown.samples.first,
          let last = breakdown.samples.last,
          let peak = breakdown.samples.max(by: { $0.bpm < $1.bpm })
    else { return nil }
    self.breakdown = breakdown
    self.peak = peak
    start = min(session.startDate, first.date)
    end = max(session.endDate ?? last.date, last.date, start.addingTimeInterval(60))
    curve = Self.thinned(breakdown.samples)
    efforts = Self.efforts(
      breakdown: breakdown,
      rounds: Self.rounds(in: session, from: start, exercises: exercises),
      exerciseCount: exercises.count
    )
  }

  func sample(near date: Date) -> HeartRateZoneBreakdown.Sample {
    breakdown.samples.min {
      abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
    } ?? peak
  }

  private static func rounds(
    in session: WorkoutSession,
    from start: Date,
    exercises: [LoggedExercise]
  ) -> [Round] {
    var rounds: [Round] = []
    for entry in session.entries.sorted(by: { $0.timestamp < $1.timestamp }) {
      guard let exercise = exercises.first(where: { $0.id == entry.exerciseId }) else { continue }
      if let last = rounds.indices.last, let previous = rounds[last].entries.last,
         entry.timestamp.timeIntervalSince(previous.timestamp) < roundGap {
        rounds[last].end = max(rounds[last].end, entry.timestamp)
        rounds[last].entries.append(entry)
        if !rounds[last].exercises.contains(where: { $0.id == exercise.id }) {
          rounds[last].exercises.append(exercise)
        }
      } else {
        let from = rounds.last?.end ?? start
        rounds.append(Round(
          start: from,
          end: max(from, entry.timestamp),
          entries: [entry],
          exercises: [exercise]
        ))
      }
    }
    return rounds
  }

  /// A workout that reached the iPhone when it was over has every set in one spot.
  private static func areTimesReal(_ rounds: [Round], exerciseCount: Int) -> Bool {
    guard let first = rounds.first, let last = rounds.last else { return false }
    if exerciseCount == 1 { return true }
    let logging = last.end.timeIntervalSince(first.end)
    let total = last.end.timeIntervalSince(first.start)
    return logging * 4 >= total && rounds.allSatisfy { round in
      round.exercises.count == 1 || (round.exercises.count == 2 && round.entries.count == 2)
    }
  }

  private static func efforts(
    breakdown: HeartRateZoneBreakdown,
    rounds: [Round],
    exerciseCount: Int
  ) -> Efforts? {
    guard areTimesReal(rounds, exerciseCount: exerciseCount) else { return nil }

    var stretches: [Efforts.Stretch] = []
    var byStretch: [[UUID]: [Double]] = [:]
    var byExercise: [UUID: [Double]] = [:]
    for (index, round) in rounds.enumerated() {
      // Either half of a superset can be logged first.
      let team = round.exercises.sorted { $0.number < $1.number }
      let key = team.map(\.id)
      if let last = stretches.indices.last, stretches[last].key == key {
        stretches[last].end = round.end
      } else {
        stretches.append(.init(id: stretches.count, exercises: team, start: round.start, end: round.end))
      }
      let from = index == 0 ? round.start : round.start.addingTimeInterval(lag)
      let to = round.end.addingTimeInterval(lag)
      let bpms = breakdown.samples.filter { $0.date >= from && $0.date < to }.map(\.bpm)
      byStretch[key, default: []] += bpms
      for id in key { byExercise[id, default: []] += bpms }
    }

    func effort(_ bpms: [Double]) -> Efforts.Effort? {
      guard let peak = bpms.max() else { return nil }
      return Efforts.Effort(
        peak: Int(peak.rounded()),
        average: Int((bpms.reduce(0, +) / Double(bpms.count)).rounded()),
        zone: breakdown.zone(for: peak)
      )
    }
    let stretchEfforts = byStretch.compactMapValues(effort)
    let hardest = stretches
      .filter { stretchEfforts[$0.key] != nil }
      .max { (stretchEfforts[$0.key]?.peak ?? 0) < (stretchEfforts[$1.key]?.peak ?? 0) }
    guard let hardest else { return nil }
    return Efforts(
      rounds: rounds,
      stretches: stretches,
      byStretch: stretchEfforts,
      byExercise: byExercise.compactMapValues(effort),
      hardest: hardest.exercises
    )
  }

  private static func thinned(
    _ samples: [HeartRateZoneBreakdown.Sample]
  ) -> [HeartRateZoneBreakdown.Sample] {
    guard samples.count > maxCurvePoints else { return samples }
    let size = Int((Double(samples.count) / Double(maxCurvePoints / 2)).rounded(.up))
    return stride(from: 0, to: samples.count, by: size).flatMap { index in
      let chunk = samples[index..<min(index + size, samples.count)]
      let low = chunk.min { $0.bpm < $1.bpm }
      let high = chunk.max { $0.bpm < $1.bpm }
      return [low, high].compactMap { $0 }.sorted { $0.date < $1.date }
    }
  }
}

extension HeartRateZone {
  /// Zone 1's blue is too dark for a thin line on black.
  var curveColor: Color {
    self == .one ? Color(red: 0.36, green: 0.48, blue: 1) : restColor
  }
}

// MARK: - Section

struct WorkoutHeartSection: View {
  var heart: WorkoutHeart

  @State private var touched: Date?
  /// The exercises of a stretch, which can come up more than once.
  @State private var picked: [UUID]?
  @State private var pickedZone: HeartRateZone?

  private static let plotHeight: CGFloat = 150
  private static let limitWidth: CGFloat = 26
  private static let limitGap: CGFloat = 8

  private var breakdown: HeartRateZoneBreakdown { heart.breakdown }

  /// At rest, the exercise the headline is about.
  private var lit: [UUID]? {
    if let picked { return picked }
    guard touched == nil, pickedZone == nil,
          let efforts = heart.efforts, efforts.stretches.count > 1
    else { return nil }
    return efforts.hardest.map(\.id)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .qsNumberFont(26, weight: .black)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)

      readout
        .padding(.top, 14)
        .padding(.bottom, 10)

      HStack(spacing: Self.limitGap) {
        chart
        limitLabels
      }
      .frame(height: Self.plotHeight)

      Group {
        if let efforts = heart.efforts {
          exerciseStrip(efforts)
        }
        timeLabels
      }
      .padding(.trailing, Self.limitWidth + Self.limitGap)
      .padding(.top, 4)

      VStack(spacing: 0) {
        ForEach(breakdown.rows) { row in
          Divider().overlay(.white.opacity(0.1))
          zoneRow(row)
        }
      }
      .padding(.top, 16)

      Text(zoneRemark)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white.opacity(0.78))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 10)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onChange(of: touched) { _, date in
      guard date != nil else { return }
      picked = nil
      pickedZone = nil
    }
  }

  private var title: String {
    if let efforts = heart.efforts, let effort = efforts.byStretch[efforts.hardest.map(\.id)] {
      return "\(efforts.hardest.map(\.name).joined(separator: " and ")) took you to \(effort.peak)."
    }
    return "You hit \(Int(heart.peak.bpm.rounded())) at \(Self.clock(heart.peak.date))."
  }

  private var zoneRemark: String {
    let minutes = Int((breakdown.rows.first { $0.zone == .one }?.duration ?? 0) / 60)
    switch minutes {
    case 0: return "Zero minutes in Zone 1. Do you even rest?"
    case 1: return "1 minute in Zone 1. That's you on your phone."
    default: return "\(minutes) minutes in Zone 1. That's you on your phone."
    }
  }

  // MARK: Readout

  @ViewBuilder
  private var readout: some View {
    HStack(alignment: .top, spacing: 24) {
      if let touched {
        let sample = heart.sample(near: touched)
        reading(sample.bpm, label: "BPM at \(Self.clock(sample.date))")
        if let efforts = heart.efforts {
          if let round = efforts.rounds.first(where: { $0.end >= sample.date }) {
            named(Self.names(round.exercises), detail: Self.setLabel(round))
          } else {
            named("Done", detail: "Catching your breath")
          }
        } else {
          named(breakdown.zone(for: sample.bpm).title, detail: nil)
        }
      } else if let picked, let efforts = heart.efforts, let effort = efforts.byStretch[picked] {
        reading(Double(effort.peak), label: "BPM max")
        named(
          Self.names(efforts.stretches.first { $0.key == picked }?.exercises ?? []),
          detail: "\(effort.average) BPM average"
        )
      } else {
        reading(breakdown.averageBPM, label: "BPM average")
        reading(heart.peak.bpm, label: "BPM max at \(Self.clock(heart.peak.date))")
      }
      Spacer(minLength: 0)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
  }

  private static func names(_ exercises: [LoggedExercise]) -> String {
    exercises.map(\.name).joined(separator: " + ")
  }

  private static func setLabel(_ round: WorkoutHeart.Round) -> String {
    guard let first = round.entries.first, let last = round.entries.last else { return "" }
    if first.kind == .warmup { return "Warmup" }
    if first.setNumber == last.setNumber { return "Set \(first.setNumber)" }
    return round.exercises.count > 1 ? "Superset" : "Sets \(first.setNumber)–\(last.setNumber)"
  }

  private func reading(_ bpm: Double, label: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Circle()
          .fill(breakdown.zone(for: bpm).curveColor)
          .frame(width: 11, height: 11)
        Text("\(Int(bpm.rounded()))")
          .qsNumberFont(32, weight: .heavy)
          .monospacedDigit()
          .foregroundStyle(.white)
      }
      Text(label)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private func named(_ name: String, detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      // Same line height as the big number, so the chart below stays put.
      ZStack(alignment: .leading) {
        Text(" ").qsNumberFont(32, weight: .heavy)
        Text(name)
          .qsNumberFont(20, weight: .heavy)
          .foregroundStyle(.white)
      }
      Text(detail ?? " ")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  // MARK: Curve

  private var scale: ClosedRange<Double> {
    let low = (heart.curve.map(\.bpm).min() ?? 60) - 8
    // Headroom for the peak's own label.
    let high = heart.peak.bpm + 17
    return low...max(high, low + 60)
  }

  private var visibleLimits: [Double] {
    breakdown.limits.filter { $0 > scale.lowerBound + 4 && $0 < scale.upperBound - 4 }
  }

  private var chart: some View {
    Chart {
      if let lit {
        ForEach(heart.efforts?.stretches.filter { $0.key == lit } ?? []) { stretch in
          RectangleMark(
            xStart: .value("Start", stretch.start),
            xEnd: .value("End", stretch.end)
          )
          .foregroundStyle(.white.opacity(0.12))
          .accessibilityHidden(true)
        }
      }

      ForEach(visibleLimits, id: \.self) { limit in
        RuleMark(y: .value("Zone limit", limit))
          .foregroundStyle(.white.opacity(0.14))
          .lineStyle(StrokeStyle(lineWidth: 1))
          .accessibilityHidden(true)
      }

      ForEach(heart.curve, id: \.date) { sample in
        LineMark(
          x: .value("Time", sample.date),
          y: .value("BPM", sample.bpm)
        )
      }
      .foregroundStyle(zoneGradient)
      .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      .alignsMarkStylesWithPlotArea()

      if let touched {
        let sample = heart.sample(near: touched)
        RuleMark(x: .value("Time", sample.date))
          .foregroundStyle(.white.opacity(0.6))
          .lineStyle(StrokeStyle(lineWidth: 1))
        dot(sample, color: .white)
      } else if pickedZone == nil {
        dot(heart.peak, color: breakdown.zone(for: heart.peak.bpm).curveColor)
          .annotation(position: .top, spacing: 3) {
            Text("\(Int(heart.peak.bpm.rounded()))")
              .font(.system(size: 13, weight: .heavy, design: .rounded))
              .foregroundStyle(.white)
          }
      }
    }
    .chartXAxis(.hidden)
    .chartYAxis(.hidden)
    .chartLegend(.hidden)
    .chartXScale(domain: heart.start...heart.end)
    .chartYScale(domain: scale)
    .chartXSelection(value: $touched)
    .accessibilityLabel("Heart rate during the workout")
  }

  private func dot(_ sample: HeartRateZoneBreakdown.Sample, color: Color) -> some ChartContent {
    PointMark(x: .value("Time", sample.date), y: .value("BPM", sample.bpm))
      .symbol {
        Circle()
          .fill(color)
          .stroke(.black, lineWidth: 2)
          .frame(width: 12, height: 12)
      }
  }

  /// Hard steps at each limit, so the line changes color exactly where the zone does.
  private var zoneGradient: LinearGradient {
    let span = scale.upperBound - scale.lowerBound
    let edges = [0] + breakdown.limits.map { min(1, max(0, ($0 - scale.lowerBound) / span)) } + [1]
    let stops = zip(HeartRateZone.allCases, zip(edges, edges.dropFirst())).flatMap { zone, edge in
      let color = zone.curveColor.opacity(pickedZone == nil || pickedZone == zone ? 1 : 0.22)
      return [Gradient.Stop(color: color, location: edge.0), Gradient.Stop(color: color, location: edge.1)]
    }
    return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
  }

  private var limitLabels: some View {
    let span = scale.upperBound - scale.lowerBound
    return ZStack(alignment: .topTrailing) {
      ForEach(visibleLimits, id: \.self) { limit in
        Text("\(Int(limit.rounded(.down)) + 1)")
          .font(.system(size: 11, weight: .semibold))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .position(
            x: Self.limitWidth / 2,
            y: Self.plotHeight * (1 - (limit - scale.lowerBound) / span)
          )
      }
    }
    .frame(width: Self.limitWidth)
    .accessibilityHidden(true)
  }

  private var timeLabels: some View {
    let middle = heart.start.addingTimeInterval(heart.end.timeIntervalSince(heart.start) / 2)
    return HStack {
      Text(Self.clock(heart.start))
      Spacer()
      Text(Self.clock(middle))
      Spacer()
      Text(Self.clock(heart.end))
    }
    .font(.caption.weight(.semibold))
    .monospacedDigit()
    .foregroundStyle(.secondary)
    .accessibilityHidden(true)
  }

  // MARK: Exercises under the curve

  private func exerciseStrip(_ efforts: WorkoutHeart.Efforts) -> some View {
    GeometryReader { geo in
      let total = heart.end.timeIntervalSince(heart.start)
      ForEach(efforts.stretches) { stretch in
        let x = geo.size.width * stretch.start.timeIntervalSince(heart.start) / total
        let width = geo.size.width * stretch.end.timeIntervalSince(stretch.start) / total
        stripButton(stretch, width: max(2, width - 2))
          .offset(x: x + 1)
      }
    }
    .frame(height: 44)
  }

  private func stripButton(_ stretch: WorkoutHeart.Efforts.Stretch, width: CGFloat) -> some View {
    let isLit = lit == stretch.key
    let isPicked = picked == stretch.key
    let peak = heart.efforts?.byStretch[stretch.key]?.peak
    let number = stretch.exercises.map { "\($0.number)" }.joined(separator: "+")

    return Button {
      pickedZone = nil
      picked = isPicked ? nil : stretch.key
    } label: {
      RoundedRectangle(cornerRadius: min(5, width / 3), style: .continuous)
        .fill(.white.opacity(isLit ? 1 : 0.2))
        .frame(width: width, height: 26)
        .overlay {
          if width >= CGFloat(number.count) * 9 + 6 {
            Text(number)
              .font(.system(size: 13, weight: .heavy, design: .rounded))
              .foregroundStyle(isLit ? .black : .white)
          }
        }
        .frame(height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Self.names(stretch.exercises))
    .accessibilityValue(peak.map { "Max \($0) BPM" } ?? "")
    .accessibilityAddTraits(isPicked ? .isSelected : [])
  }

  // MARK: Zones

  private func zoneRow(_ row: HeartRateZoneBreakdown.Row) -> some View {
    let fraction = min(1, row.duration / max(breakdown.maxDuration, 1))
    let isPicked = pickedZone == row.zone

    return Button {
      picked = nil
      pickedZone = isPicked ? nil : row.zone
    } label: {
      HStack(spacing: 10) {
        Text(row.zone.title)
          .qsFont(15, weight: .semibold)
          .frame(width: 58, alignment: .leading)
        GeometryReader { geo in
          Capsule()
            .fill(row.zone.curveColor)
            .frame(width: row.duration > 0 ? max(8, geo.size.width * fraction) : 0, height: 8)
            .frame(maxHeight: .infinity)
        }
        Text(row.durationLabel)
          .qsFont(15, weight: .semibold)
          .monospacedDigit()
          .frame(width: 50, alignment: .trailing)
        Text(row.rangeLabel)
          .qsFont(13, weight: .medium)
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .frame(width: 74, alignment: .trailing)
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(.white)
      .frame(height: 44)
      .opacity(pickedZone == nil || isPicked ? 1 : 0.45)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
  }

  private static func clock(_ date: Date) -> String {
    clockFormatter.string(from: date)
  }

  private static let clockFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "HH:mm"
    return df
  }()
}

// MARK: - No Watch, no curve

struct NoPulseSection: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("No pulse found. We're assuming you made it.")
        .qsNumberFont(26, weight: .black)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      FlatlineShape()
        .stroke(
          HeartRateZone.five.curveColor,
          style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
        )
        .frame(height: 64)
        .padding(.vertical, 14)
        .accessibilityHidden(true)
      Text("Wear your Apple Watch next time to see your heart rate and zones here. Wore it? Check that QuickSet can read Health.")
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.78))
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One last beat, then nothing.
private struct FlatlineShape: Shape {
  /// Points from the left edge, and how far above or below the line, as a share of the height.
  private static let beat: [(x: CGFloat, y: CGFloat)] = [
    (46, 0), (53, -0.14), (61, 0), (70, 0), (76, 0.12), (85, -0.6),
    (95, 0.35), (102, 0), (112, 0), (120, -0.12), (128, 0),
  ]

  func path(in rect: CGRect) -> Path {
    let line = rect.minY + rect.height * 0.62
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: line))
    for point in Self.beat {
      path.addLine(to: CGPoint(x: rect.minX + point.x, y: line + point.y * rect.height))
    }
    path.addLine(to: CGPoint(x: rect.maxX, y: line))
    return path
  }
}
