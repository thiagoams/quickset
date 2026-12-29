import SwiftUI

/// The neighborhood supermarket: your head on a painted body, on offer today only. 390 × 693 points.
struct NewsMarketCard: View {
  var state: NewsState
  var clock: NewsClock

  private static let ink = Color(red: 0.051, green: 0.043, blue: 0.043)
  private static let red = Color(red: 0.910, green: 0.145, blue: 0.122)
  private static let yellow = Color(red: 1, green: 0.851, blue: 0.102)

  private var facts: NewsFacts { state.facts }
  private var t: Double { clock.t }
  private var count: Double { t.countUp(from: 3.3, for: 0.8) }
  private var pop: Double { t.progress(from: 3.25, for: 0.38, NewsCurve.pop) }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color(red: 0.404, green: 0.365, blue: 0.341)
      scene
      logo
      splash
      poster
      if facts.total > 0 { scale }
      coupon
      shutter
    }
    .frame(width: 390, height: 693, alignment: .topLeading)
    .clipped()
  }

  // MARK: Scene

  private var scene: some View {
    let closer = t.progress(from: 2.65, for: 0.42, NewsCurve.whip)
    let zoom = closer.mix(0.86, 1)
    let hand = [(0.0, 0.0), (2, -1), (-1, 2), (-2, -1)][clock.frame(4, every: 0.275)]
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "market-shelves", width: 504, height: 904)
        .offset(x: 790, y: 62)
      if t >= 1.5 {
        NewsMannequin(figure: state.figure, face: state.face, clock: clock)
          .rotationEffect(.degrees(drop.turn), anchor: .bottom)
          .offset(x: 861, y: 170 + drop.y)
      }
    }
    .frame(width: 1300, height: 1116, alignment: .topLeading)
    .scaleEffect(zoom, anchor: .topLeading)
    .offset(x: closer.mix(-701, -847) + hand.0, y: closer.mix(-76, -164) + hand.1)
    .frame(width: 390, height: 693, alignment: .topLeading)
  }

  /// The body falls from the ceiling and bounces twice.
  private var drop: (y: Double, turn: Double) {
    let age = min(t - 1.5, clock.since(state.figureAt)) / 0.75
    let values = newsKeyframes(age, [
      (0, [-800, -3]), (0.1, [-770, -3]), (0.25, [-590, -2.4]), (0.4, [-250, -1.2]), (0.5, [0, 0]),
      (0.58, [-17, 1.1]), (0.66, [-22, 1.4]), (0.74, [-14, 0.8]), (0.8, [0, 0]), (0.9, [-6, -0.6]), (1, [0, 0]),
    ])
    return (values[0], values[1])
  }

  // MARK: Signs

  private var logo: some View {
    let name = state.name.uppercased()
    return ZStack(alignment: .top) {
      NewsPicture(name: "market-logo", width: 124, height: 74)
      VStack(spacing: 0) {
        NewsType.text("SUPER", size: 17).foregroundStyle(Self.yellow).frame(height: 17)
        NewsType.text(name, size: NewsType.size(name, width: 80, max: 27))
          .foregroundStyle(.white)
          .fixedSize()
          .frame(height: 24)
      }
      .padding(.top, 16)
    }
    .frame(width: 124, height: 74, alignment: .top)
    .rotationEffect(.degrees(-7 * pop))
    .scaleEffect(pop)
    .offset(x: 6, y: 58)
  }

  private var splash: some View {
    let tick = clock.frame(4, every: 0.325)
    let turn = [9.0, 11, 13, 11][tick]
    let grow = [1.0, 1.025, 1.05, 1.025][tick]
    return ZStack(alignment: .top) {
      NewsPicture(name: "market-splash", width: 104, height: 104)
      VStack(spacing: 0) {
        let date = NewsNumber.date(facts.finishedAt, "MMM d").uppercased()
        if facts.isRerun {
          NewsType.text("EXPIRED", size: 19).foregroundStyle(Self.yellow).frame(height: 24)
          NewsType.text(date, size: 21).frame(height: 21)
        } else {
          NewsType.text("ONLY", size: 20).foregroundStyle(Self.yellow).frame(height: 18)
          NewsType.text("TODAY", size: 20).frame(height: 18)
          NewsType.text(date, size: 15).frame(height: 17)
        }
      }
      .foregroundStyle(.white)
      .padding(.top, 27)
    }
    .rotationEffect(.degrees(turn))
    .scaleEffect(grow * pop)
    .offset(x: 282, y: 56)
  }

  // MARK: Offer

  private var poster: some View {
    let lines = state.figure.headlines(name: state.name, facts: facts)
    let (title, small) = lines[state.marketLine % lines.count]
    let age = min(t - 2.65, clock.since(state.marketLineAt), clock.since(state.figureAt))
    let slap = newsKeyframes(age.progress(from: 0, for: 0.32, .easeInOut), [
      (0, [214, 9, 1]), (0.6, [0, -3, 1.05]), (1, [0, -1.5, 1]),
    ])
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "market-poster", width: 370, height: 178)
      ZStack {
        NewsType.text(title, size: NewsType.size(title, width: 326, max: 44))
          .foregroundStyle(Self.ink)
          .offset(x: 2, y: 2)
        NewsType.text(title, size: NewsType.size(title, width: 326, max: 44))
          .foregroundStyle(.white)
      }
      .fixedSize()
      .transformEffect(Self.slant)
      .place(22, 8, nil, 44, .leading)
      // Kept clear of the scale on the right.
      NewsType.text(small, size: NewsType.size(small, width: 262, max: 40))
        .foregroundStyle(Color(red: 0.114, green: 0.184, blue: 0.682))
        .fixedSize()
        .transformEffect(Self.slant)
        .place(22, 57, nil, 38, .leading)
      price.place(16, 95, 262, 72, .topLeading)
    }
    .frame(width: 370, height: 178, alignment: .topLeading)
    .rotationEffect(.degrees(slap[1]))
    .scaleEffect(slap[2])
    .offset(x: 10, y: 446 + slap[0])
    .opacity(age >= 0 ? 1 : 0)
  }

  /// Hand-painted letters lean to the right.
  private static let slant = CGAffineTransform(a: 1, b: 0, c: -0.158, d: 1, tx: 3, ty: 0)

  @ViewBuilder
  private var price: some View {
    if let highlight = facts.highlight {
      let final = NewsNumber.text(highlight.value)
      let value = count < 1 ? count.mix(facts.lowest, highlight.value).rounded() : highlight.value
      let size = min(68, 68 * 150 / max(1, NewsType.numberWidth(final, size: 68)))
      let width = NewsType.numberWidth(final, size: size)
      let room = 262 - width - 14
      let place = highlight.move.map { "ON THE \($0.uppercased())" } ?? "AND STILL STANDING"
      ZStack(alignment: .topLeading) {
        ZStack(alignment: .topLeading) {
          Text(NewsNumber.text(value)).foregroundStyle(Self.ink).offset(x: 3, y: 3)
          Text(NewsNumber.text(value)).foregroundStyle(Self.red)
        }
        .newsNumber(size)
        .fixedSize()
        .frame(height: 68, alignment: .leading)
        VStack(alignment: .leading, spacing: 0) {
          NewsType.text(highlight.unit, size: 32).fixedSize().frame(height: 30)
          NewsBlockText(block: NewsType.fit(place, width: room, height: 37, max: 18, leading: 1))
        }
        .foregroundStyle(Self.ink)
        .offset(x: width + 11, y: 2)
      }
    }
  }

  private var scale: some View {
    // The needle uses most of the dial, whatever was lifted.
    let capacity = sequence(first: 125.0) { $0 * 2 }.first { $0 >= facts.total } ?? facts.total
    let share = facts.total > 0 ? facts.total / capacity : 0
    let needle = t.progress(from: 3.35, for: 1.1, NewsCurve.bezier(0.25, 1.9, 0.45, 1)).mix(-135, 270 * share - 135)
    let swing = 1.2 * -cos(2 * .pi * clock.loop(1.6))
    let total = NewsNumber.text((facts.total * count).rounded())
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "market-scale", width: 128, height: 136)
      VStack(spacing: 0) {
        Text(total)
          .newsNumber(20)
          .minimumScaleFactor(0.6)
          .lineLimit(1)
          .frame(width: 74, height: 19)
        Text(facts.totalUnit.lowercased()).newsNumber(14).frame(height: 13)
      }
      .foregroundStyle(Self.ink)
      .place(0, 80, 128, nil, .top)
      Capsule()
        .fill(Self.red)
        .padding(2)
        .background(Self.ink, in: Capsule())
        .frame(width: 10, height: 46)
        .rotationEffect(.degrees(needle), anchor: UnitPoint(x: 0.5, y: 44 / 46))
        .offset(x: 59, y: 26)
      Circle().fill(Self.ink).frame(width: 14, height: 14).offset(x: 57, y: 63)
    }
    .frame(width: 128, height: 136, alignment: .topLeading)
    .rotationEffect(.degrees(swing), anchor: .top)
    .scaleEffect(0.8 * pop, anchor: .bottomTrailing)
    .offset(x: 258, y: 494)
  }

  private var coupon: some View {
    let beep = t - 4.3
    let sweep = newsKeyframes(beep / 0.8, [(0, [0]), (0.45, [94]), (0.9, [0]), (1, [0])])[0]
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "market-coupon", width: 370, height: 58)
      HStack(alignment: .top, spacing: 14) {
        couponNumber(WorkoutFinishStats.durationText(seconds: facts.duration * count), "of pain")
        Spacer(minLength: 0)
        if facts.sets > 0 {
          couponNumber("\(Int((Double(facts.sets) * count).rounded()))", facts.sets == 1 ? "set" : "sets")
        }
      }
      .foregroundStyle(Self.ink)
      .place(24, 8, 208, 42, .topLeading)
      if (0..<0.8).contains(beep) {
        Color(red: 1, green: 0.165, blue: 0.122)
          .frame(width: 3, height: 44)
          .offset(x: 250 + sweep, y: 7)
      }
    }
    .frame(width: 370, height: 58, alignment: .topLeading)
    .offset(x: 10, y: 627 + pop.mix(90, 0))
  }

  private func couponNumber(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(value).newsNumber(25).fixedSize().frame(height: 26)
      Text(label).newsNumber(14).frame(height: 14)
    }
  }

  // MARK: Opening

  @ViewBuilder
  private var shutter: some View {
    let up = t.progress(from: 0.85, for: 0.75, NewsCurve.bezier(0.5, 0, 0.5, 1))
    if up < 1 {
      let name = state.name.uppercased()
      ZStack(alignment: .top) {
        NewsPicture(name: "market-shutter", width: 390, height: 700)
        VStack(spacing: 0) {
          NewsType.text("SUPER", size: 92).foregroundStyle(Self.red).fixedSize().frame(height: 84)
          NewsType.text(name, size: NewsType.size(name, width: 285, max: 92))
            .foregroundStyle(Color(red: 0.114, green: 0.306, blue: 0.847))
            .fixedSize()
            .frame(height: 92)
        }
        .transformEffect(Self.slant)
        .padding(.top, 230)
      }
      .frame(width: 390, height: 700, alignment: .top)
      .offset(y: -705 * up)
    }
  }
}

/// A painted body with a whole head on top: his, or yours. 362 × 643 points.
/// Nothing cuts or frames the head.
struct NewsMannequin: View {
  static let headBox = CGRect(x: 71, y: 32, width: 220, height: 240)

  var figure: NewsBody
  var face: UIImage?
  var clock: NewsClock
  var hidesHead = false

  var body: some View {
    ZStack(alignment: .topLeading) {
      NewsPicture(name: "body-\(figure.rawValue)", frame: clock.frame(3, every: 0.22), of: 3, width: 362, height: 643)
      if let face, !hidesHead {
        // A photo does not wobble by itself, so it is nudged to match the drawing.
        let nudge = [(0.0, 0.0), (1, -1), (-1, 1)][clock.frame(3, every: 0.22)]
        Image(uiImage: face)
          .resizable()
          .frame(width: Self.headBox.width, height: Self.headBox.height)
          .offset(x: Self.headBox.minX + nudge.0, y: Self.headBox.minY + nudge.1)
      } else if !hidesHead {
        let blinks = clock.loop(2.88) > 0.93
        NewsPicture(name: "head-bensinho", frame: blinks ? 3 : clock.frame(3, every: 0.18), of: 4, width: 136, height: 207)
          .offset(x: 118, y: 63)
      }
    }
    .frame(width: 362, height: 643, alignment: .topLeading)
  }
}
