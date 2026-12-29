import SwiftUI

/// Live TV: he walks out of the gym into a microphone. 390 × 693 points.
struct NewsTVCard: View {
  var state: NewsState
  var clock: NewsClock

  private var facts: NewsFacts { state.facts }
  private var t: Double { clock.t }

  /// The numbers on the strip count up while the line is drawn.
  private var count: Double { t.countUp(from: 4.45, for: 0.72) }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color(red: 0.404, green: 0.365, blue: 0.341)
      scene
      Color.white.opacity(flash)
      bug
      lowerThird
      stinger
    }
    .frame(width: 390, height: 693, alignment: .topLeading)
    .clipped()
  }

  // MARK: Scene

  private var scene: some View {
    let whip = t.progress(from: 1.95, for: 0.42, NewsCurve.whip)
    let settle = t.progress(from: 3.85, for: 0.42, NewsCurve.whip)
    let x = settle.mix(whip.mix(-6, -538), -494)
    let y = settle.mix(whip.mix(0, -20), -22)
    let scale = settle.mix(0.66, 0.62)
    let hand = [(0.0, 0.0), (2, -1), (-1, 2), (-2, -1)][clock.frame(4, every: 0.275)]
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "tv-door", width: 2000, height: 1116)
      if t < 1.45 {
        NewsLampOff()
          .fill(Color(red: 0.227, green: 0.204, blue: 0.188).opacity(0.82))
          .frame(width: 380, height: 356)
          .offset(x: 116, y: 80)
      } else {
        RadialGradient(
          colors: [Color(red: 1, green: 0.96, blue: 0.47).opacity(0.75), Color(red: 1, green: 0.94, blue: 0.24).opacity(0)],
          center: UnitPoint(x: 300 / 700, y: 260 / 700),
          startRadius: 0,
          endRadius: 370
        )
        .frame(width: 700, height: 700)
      }
      if t >= 2.35 {
        walker
          .frame(width: 1490, height: 1116, alignment: .topLeading)
          .clipped()
      }
      reporter
    }
    .frame(width: 2000, height: 1116, alignment: .topLeading)
    .scaleEffect(scale, anchor: .topLeading)
    .offset(x: x + hand.0, y: y + hand.1)
    .frame(width: 390, height: 693, alignment: .topLeading)
  }

  private var walker: some View {
    let step = newsKeyframes((t - 2.35) / 1.25, [
      (0, [640, -34, 0]), (0.14, [530, -58, -5]), (0.28, [420, -26, 3]), (0.42, [310, -46, -5]),
      (0.56, [210, -14, 3]), (0.70, [110, -30, -4]), (0.85, [36, -2, 3]), (1, [0, 0, 0]),
    ])
    // He squints at every flash.
    let blinks = (0..<0.26).contains(flashAge)
    return NewsPicture(
      name: "tv-walker",
      frame: blinks ? 3 : clock.frame(3, every: 0.22),
      of: 4,
      width: 370,
      height: 742
    )
    .rotationEffect(.degrees(step[2]), anchor: .bottom)
    .offset(x: 858 + step[0], y: 158 + step[1])
  }

  private var reporter: some View {
    let shove = t.progress(from: 3.35, for: 0.38, NewsCurve.bezier(0.2, 1.6, 0.4, 1))
    let poke = [(0.0, 0.0, 0.0), (-5, 2.5, -0.3), (-10, 5, -0.6), (-5, 2.5, -0.3)][clock.frame(4, every: 0.35)]
    return NewsPicture(name: "tv-reporter", frame: clock.frame(3, every: 0.22), of: 3, width: 830, height: 1116)
      .rotationEffect(.degrees(poke.2 + shove.mix(8, 0)))
      .offset(x: 1170 + poke.0 + shove.mix(560, 0), y: poke.1)
      .opacity(shove > 0 ? 1 : 0)
  }

  /// Seconds since the last camera flash.
  private var flashAge: Double {
    [t - 1.45, t - 3.85, clock.since(state.photoAt)].filter { $0 >= 0 }.min() ?? .infinity
  }

  private var flash: Double {
    flashAge < 0.5 ? 0.95 * pow(1 - flashAge / 0.5, 2) : 0
  }

  // MARK: On screen

  private var bug: some View {
    HStack {
      HStack(spacing: 6) {
        if !facts.isRerun {
          Circle()
            .fill(.white)
            .frame(width: 8, height: 8)
            .opacity(clock.frame(2, every: 0.6) == 0 ? 1 : 0.25)
        }
        Text(facts.isRerun ? "RERUN" : "LIVE").font(.system(size: 15, weight: .heavy))
      }
      .padding(.horizontal, 9)
      .frame(height: 28)
      .background(Color.newsRed)
      Spacer()
      Text(NewsNumber.date(facts.finishedAt, "h:mm a"))
        .newsNumber(15, weight: .heavy)
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(.black)
    }
    .foregroundStyle(.white)
    .place(14, 70, 362, 28)
    .offset(y: t.progress(from: 3.85, for: 0.35, NewsCurve.bezier(0.2, 1.3, 0.4, 1)).mix(-130, 0))
  }

  private var lowerThird: some View {
    VStack(alignment: .leading, spacing: 0) {
      tag
      headline
      strip
      ticker
    }
    .frame(width: 390, height: 693, alignment: .bottomLeading)
    .offset(y: t.progress(from: 3.85, for: 0.45, NewsCurve.land).mix(320, 0))
  }

  private var tag: some View {
    let rumor = state.currentStory.isRumor
    return NewsType.text(rumor ? "UNCONFIRMED" : "BREAKING NEWS", size: 29)
      .foregroundStyle(rumor ? .black : .white)
      .padding(.horizontal, 11)
      .frame(height: 38)
      .background(rumor ? Color.newsYellow : .newsRed)
      .padding(.leading, 14)
  }

  private var headline: some View {
    let slide = clock.since(state.storyAt).progress(from: 0, for: 0.28, NewsCurve.bezier(0.2, 1.2, 0.4, 1))
    return NewsBlockText(block: NewsType.fit(state.currentStory.text, width: 330, height: 82, max: 46))
      .foregroundStyle(.black)
      .offset(y: slide.mix(46, 0))
      .padding(.horizontal, 12)
      .frame(width: 362, height: 90, alignment: .leading)
      .background(.white)
      .clipped()
      .padding(.leading, 14)
  }

  private var strip: some View {
    VStack(spacing: 0) {
      HStack(alignment: .bottom, spacing: 12) {
        number
        NewsPulse(facts: facts, drawn: count)
          .frame(width: 236, height: 76)
      }
      .frame(height: 76, alignment: .bottom)
      Rectangle()
        .fill(Color(white: 0.23))
        .frame(height: 1)
        .padding(.top, 9)
      HStack {
        Text("\(WorkoutFinishStats.durationText(seconds: facts.duration * count)) inside")
        Spacer(minLength: 6)
        if facts.total > 0 {
          Text("\(NewsNumber.text((facts.total * count).rounded())) \(facts.totalUnit.lowercased())")
        }
        if facts.sets > 0 {
          Spacer(minLength: 6)
          Text("\(Int((Double(facts.sets) * count).rounded())) \(facts.sets == 1 ? "set" : "sets")")
        }
      }
      .newsNumber(15, weight: .bold)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .frame(height: 18)
      .padding(.top, 7)
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 12)
    .padding(.top, 10)
    .padding(.bottom, 9)
    .frame(width: 362)
    .background(.black)
    .padding(.leading, 14)
    .padding(.bottom, 12)
  }

  @ViewBuilder
  private var number: some View {
    if let highlight = facts.highlight {
      let value = count < 1 ? count.mix(facts.lowest, highlight.value).rounded() : highlight.value
      let text = NewsNumber.text(value)
      let final = NewsNumber.text(highlight.value)
      let moveFont = UIFont.systemFont(ofSize: 15, weight: .heavy)
      let isLong = highlight.move.map { ($0 as NSString).size(withAttributes: [.font: moveFont]).width > 88 } ?? false
      let size = min(isLong ? 38 : 45, 45 * 90 / max(1, NewsType.numberWidth(final, size: 45)))
      VStack(alignment: .leading, spacing: 0) {
        Text(text)
          .newsNumber(size)
          .fixedSize()
          .frame(height: isLong ? 31 : 36, alignment: .bottomLeading)
        Text(highlight.unit == "MIN" ? "minutes" : "\(highlight.unit == "BPM" ? "BPM" : highlight.unit.lowercased()) max")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(Color(white: 0.82))
          .frame(height: isLong ? 14 : 16)
        if let move = highlight.move {
          Text(move)
            .font(.system(size: isLong ? 11 : 15, weight: .heavy))
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .frame(maxHeight: 26, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(width: 90, alignment: .leading)
    }
  }

  private var ticker: some View {
    var news = [NewsNumber.date(facts.finishedAt, "EEEE, MMM d") + (facts.routine.isEmpty ? "" : ": \(facts.routine)")]
    if let liters = facts.sweatLiters, liters >= 0.05 {
      news.append("\(NewsNumber.text(liters)) L of sweat recovered at the scene")
    }
    if let record = facts.record { news.append("\(record.move) up \(record.amount.lowercased()), sources say") }
    if let calories = facts.calories { news.append("\(NewsNumber.text(calories.rounded())) kcal still missing") }
    news.append("\(state.name) declined to comment")
    let line = news.joined(separator: "      ") + "      "
    let font = UIFont.systemFont(ofSize: 16, weight: .heavy)
    let rounded = font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 16) } ?? font
    let width = max(200, (line as NSString).size(withAttributes: [.font: rounded]).width)
    let copies = Int((390 / width).rounded(.up)) + 1
    return HStack(spacing: 0) {
      ForEach(0..<copies, id: \.self) { _ in
        Text(line)
          .font(.system(size: 16, weight: .heavy, design: .rounded))
          .fixedSize()
          .frame(width: width, alignment: .leading)
      }
    }
    .foregroundStyle(.black)
    .offset(x: -width * clock.loop(Double(width) / 42))
    .frame(width: 390, height: 34, alignment: .leading)
    .background(Color.newsYellow)
    .clipped()
  }

  // MARK: Opening

  @ViewBuilder
  private var stinger: some View {
    let open = t.progress(from: 0.95, for: 0.4, NewsCurve.bezier(0.7, 0, 0.3, 1))
    if open < 1 {
      VStack(spacing: 0) {
        NewsType.text("BREAKING", size: 77)
          .foregroundStyle(.black)
          .fixedSize()
          .frame(height: 72)
          .frame(width: 390, height: 346.5, alignment: .bottom)
          .background(Color.newsYellow)
          .clipped()
          .offset(y: -350 * open)
        NewsType.text("NEWS", size: 130)
          .foregroundStyle(.white)
          .fixedSize()
          .frame(height: 122)
          .frame(width: 390, height: 346.5, alignment: .top)
          .background(Color.newsRed)
          .clipped()
          .offset(y: 350 * open)
      }
    }
  }
}

/// The part of the drawing the lamp lights up, dimmed until it comes on.
private struct NewsLampOff: Shape {
  func path(in rect: CGRect) -> Path {
    let points: [(CGFloat, CGFloat)] = [
      (0.28, 0.02), (0.85, 0.09), (0.74, 0.34), (0.97, 0.27), (0.97, 0.81), (0.73, 0.76),
      (0.83, 0.97), (0.60, 0.96), (0.55, 0.87), (0.03, 0.90), (0.05, 0.23), (0.18, 0.28),
    ]
    var path = Path()
    path.addLines(points.map { CGPoint(x: rect.width * $0.0, y: rect.height * $0.1) })
    path.closeSubpath()
    return path
  }
}

/// The heart rate as a line in the colors of its zones. Without one, a column per set.
private struct NewsPulse: View {
  var facts: NewsFacts
  var drawn: Double

  var body: some View {
    Canvas { context, size in
      let plot = CGSize(width: size.width, height: 62)
      func spot(_ point: NewsFacts.Point) -> CGPoint {
        CGPoint(x: point.x * plot.width, y: plot.height - 2 - point.y * (plot.height - 8))
      }

      for move in facts.moves {
        let x = move.from * plot.width
        let width = max(2, (move.to - move.from) * plot.width - 2)
        context.fill(
          Path(roundedRect: CGRect(x: x, y: 68, width: width, height: 8), cornerRadius: 2.5),
          with: .color(move.isHighlight ? .white : Color(white: 0.33))
        )
        if move.isHighlight, facts.isHeart {
          context.fill(
            Path(CGRect(x: x, y: 0, width: width, height: 64)),
            with: .color(.white.opacity(0.16))
          )
        }
      }

      if facts.isHeart {
        let shown = facts.points.prefix(max(1, Int((Double(facts.points.count) * drawn).rounded())))
        for (a, b) in zip(shown, shown.dropFirst()) {
          var line = Path()
          line.move(to: spot(a))
          line.addLine(to: spot(b))
          context.stroke(
            line,
            with: .color(a.y > b.y ? a.color : b.color),
            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
          )
        }
        if drawn >= 1, let peak = facts.peak {
          let center = spot(peak)
          let dot = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
          context.fill(Path(ellipseIn: dot.insetBy(dx: -1, dy: -1)), with: .color(.white))
          context.fill(Path(ellipseIn: dot.insetBy(dx: 1, dy: 1)), with: .color(.newsPink))
        }
      } else {
        let slot = plot.width / CGFloat(max(facts.points.count, 1))
        for point in facts.points {
          let height = max(3, point.y * (plot.height - 4) * drawn)
          let width = min(slot - 2, 16)
          context.fill(
            Path(
              roundedRect: CGRect(x: point.x * plot.width - width / 2, y: 64 - height, width: width, height: height),
              cornerRadius: min(3, width / 2)
            ),
            with: .color(point.color)
          )
        }
      }
    }
    .accessibilityHidden(true)
  }
}
