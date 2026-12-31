import SwiftUI

/// Now playing: the song, a phrase and the heart rate as its sound wave. 390 × 693 points.
struct NewsMusicCard: View {
  var state: NewsState
  var clock: NewsClock

  private static let orange = Color(red: 0.941, green: 0.337, blue: 0.184)
  private static let ink = Color(red: 0.047, green: 0.043, blue: 0.043)
  private static let gray = Color(red: 0.788, green: 0.773, blue: 0.761)
  private static let beat = 0.674
  private static let bars = 52

  private var facts: NewsFacts { state.facts }
  private var t: Double { clock.t }
  private var count: Double { t.countUp(from: 4.15, for: 0.72) }

  /// Head and cover nod to the same beat.
  private var nod: Double { pow(sin(.pi * clock.loop(Self.beat)), 2) }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Self.orange
      if t < 1.42 {
        nowPlaying
      } else {
        listener
        paper
        player
        Color.white.opacity(pow(1 - t.progress(from: 1.42, for: 0.4), 2))
      }
    }
    .frame(width: 390, height: 693, alignment: .topLeading)
    .clipped()
  }

  // MARK: Opening

  private var nowPlaying: some View {
    let arrive = t.progress(from: 0.25, for: 0.5, NewsCurve.bezier(0.2, 1.3, 0.4, 1))
    let dive = t.progress(from: 1.15, for: 0.27, NewsCurve.bezier(0.7, 0, 1, 0.6))
    let words = t.progress(from: 0.41, for: 0.4, NewsCurve.bezier(0.2, 1.3, 0.4, 1))
    let song = state.shownSong
    let title = Self.titleSize(song.title)
    return ZStack(alignment: .topLeading) {
      NewsCover(song: song, size: 270, radius: 20)
        .scaleEffect(x: 1, y: 1 - 0.025 * nod, anchor: .bottom)
        .rotationEffect(.degrees(arrive.mix(-14, 0) + dive * 5))
        .scaleEffect(dive.mix(1, 4.2))
        .offset(x: 60, y: 128 + arrive.mix(560, 0))
      VStack(alignment: .leading, spacing: 0) {
        NewsType.text("NOW PLAYING", size: 30)
          .foregroundStyle(Color.newsYellow)
          .padding(.horizontal, 10)
          .frame(height: 40)
          .background(.black)
        Text(song.title)
          .font(.system(size: title, weight: .black, design: .rounded))
          .lineLimit(2)
          .padding(.top, 12)
        Text(song.artist)
          .font(.system(size: 18, weight: .semibold))
          .lineLimit(1)
          .padding(.top, 2)
      }
      .foregroundStyle(.black)
      .place(60, 424, 270)
      .offset(y: words.mix(40, 0))
      .opacity(min(1, words * 2) * (1 - t.progress(from: 1.15, for: 0.12)))
    }
  }

  // MARK: Card

  private var listener: some View {
    NewsPicture(name: "music-headphones", frame: clock.frame(3, every: 0.22), of: 3, width: 390, height: 344)
      .scaleEffect(x: 1, y: 1 - 0.025 * nod, anchor: .bottom)
      .offset(y: 9 * nod)
      .frame(width: 390, height: 344)
      .scaleEffect(t.progress(from: 2.25, for: 0.5, NewsCurve.bezier(0.3, 1.2, 0.5, 1)).mix(2.08, 1), anchor: .top)
      .offset(y: -38)
  }

  private var paper: some View {
    ZStack(alignment: .topLeading) {
      Self.orange.frame(width: 390, height: 500)
      Color.black.frame(width: 390, height: 4)
      phrase.place(14, 14, 362, 146, .bottomLeading)
      NewsType.text("LISTENING TO", size: 22)
        .foregroundStyle(.black)
        .place(14, 162, 362, 24, .leading)
    }
    .frame(width: 390, height: 500, alignment: .topLeading)
    .offset(y: 206 + t.progress(from: 2.25, for: 0.4, NewsCurve.bezier(0.2, 1.05, 0.3, 1)).mix(500, 0))
  }

  /// The name starts the sentence, in white. The phrase goes on from it, in black.
  private var phrase: some View {
    let name = state.name.uppercased()
    let nameWords = name.split(separator: " ").count
    let block = NewsType.fit("\(name) \(NewsPhrase.text(state.musicLine))", width: 360, height: 146, max: 76)
    // The words are stamped one by one, when the card opens and when the phrase changes.
    let opening = t - 2.25
    let change = clock.since(state.musicLineAt)
    var order = 0
    let rows = block.rows.map { row in
      row.split(separator: " ").map { word -> (String, Int) in
        defer { order += 1 }
        return (String(word), order)
      }
    }
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { _, words in
        HStack(spacing: NewsType.width(" ", size: block.size)) {
          ForEach(words, id: \.1) { word, index in
            let isName = index < nameWords
            let age = isName ? opening : min(opening, change + 0.2 * Double(nameWords))
            let stamp = age.progress(from: 0.25 + 0.2 * Double(index), for: 0.16, .easeOut)
            NewsType.text(word, size: block.size)
              .foregroundStyle(isName ? .white : .black)
              .fixedSize()
              .scaleEffect(stamp.mix(1.7, 1), anchor: UnitPoint(x: 0, y: 0.6))
              .opacity(stamp)
          }
        }
        .frame(height: block.lineHeight)
      }
    }
  }

  // MARK: Player

  private var player: some View {
    ZStack(alignment: .topLeading) {
      Self.ink
      song
      wave.place(12, 98, 338, 132)
      sticker
      HStack(alignment: .firstTextBaseline) {
        Text(WorkoutFinishStats.durationText(seconds: facts.duration * count))
        Spacer(minLength: 8)
        if facts.total > 0 {
          amount(NewsNumber.text((facts.total * count).rounded()), facts.totalUnit.lowercased())
        }
        if facts.sets > 0 {
          Spacer(minLength: 8)
          amount("\(Int((Double(facts.sets) * count).rounded()))", facts.sets == 1 ? "set" : "sets")
        }
      }
      .newsNumber(29)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .place(14, 235, 334, 34, .leading)
    }
    .foregroundStyle(.white)
    .frame(width: 362, height: 282, alignment: .topLeading)
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .offset(x: 14, y: 397 + t.progress(from: 3.7, for: 0.45, NewsCurve.bezier(0.2, 1.15, 0.4, 1)).mix(310, 0))
  }

  private func amount(_ value: String, _ unit: String) -> Text {
    let small = Text(unit)
      .font(.system(size: 15, weight: .black, design: .rounded))
      .foregroundStyle(Self.gray)
    return Text("\(Text(value)) \(small)")
  }

  /// The old song leaves to the left and the new one comes back from there.
  private var song: some View {
    let age = clock.since(state.songAt)
    let leaving = state.lastSong != nil && age < 0.28
    let song = leaving ? state.lastSong ?? state.shownSong : state.shownSong
    let x = leaving
      ? age.progress(from: 0, for: 0.28, NewsCurve.bezier(0.6, 0, 0.9, 0.5)).mix(0, -380)
      : age.progress(from: 0.33, for: 0.42, NewsCurve.bezier(0.2, 1.15, 0.4, 1)).mix(-380, 0)
    return HStack(spacing: 12) {
      NewsCover(song: song, size: 80, radius: 8)
      VStack(alignment: .leading, spacing: 2) {
        Text(song.title)
          .font(.system(size: Self.titleSize(song.title), weight: .black, design: .rounded))
          .lineLimit(2)
          .minimumScaleFactor(0.8)
        if !song.artist.isEmpty {
          Text(song.artist)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Self.gray)
            .lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .place(12, 12, 338, 80, .leading)
    .offset(x: x)
  }

  private static func titleSize(_ title: String) -> CGFloat { title.count < 13 ? 32 : 21 }

  // MARK: Wave

  private struct Bar {
    var height: CGFloat
    var color: Color
  }

  private var waveBars: [Bar] {
    let points = facts.points
    guard !points.isEmpty else { return [] }
    return (0..<Self.bars).map { index in
      let from = Double(index) / Double(Self.bars)
      let to = Double(index + 1) / Double(Self.bars)
      let middle = (from + to) / 2
      if facts.isHeart {
        let inside = points.filter { $0.x >= from && $0.x < to }
        let point = inside.max { $0.y < $1.y }
          ?? points.min { abs($0.x - middle) < abs($1.x - middle) } ?? points[0]
        return Bar(height: 12 + 58 * point.y, color: point.color)
      }
      // One hill per set, as tall as its weight.
      let slot = min(points.count - 1, Int(middle * Double(points.count)))
      let inside = middle * Double(points.count) - Double(slot)
      return Bar(height: 10 + 60 * points[slot].y * (0.3 + 0.7 * sin(.pi * inside)), color: points[slot].color)
    }
  }

  private var peakBar: Int {
    min(Self.bars - 1, Int((facts.peak?.x ?? 0) * Double(Self.bars)))
  }

  private var wave: some View {
    let bars = waveBars
    let lit = Int((Double(bars.count) * count).rounded())
    let breathe = t > 4.9 ? 1 - 0.1 * nod : 1
    return Canvas { context, _ in
      for (index, bar) in bars.enumerated() {
        let height = index < lit ? bar.height * breathe : 5
        context.fill(
          Path(
            roundedRect: CGRect(x: CGFloat(index) * 6.5, y: 98 - height, width: 4.7, height: height),
            cornerRadius: 2.2
          ),
          with: .color(index < lit ? bar.color : Color(white: 0.23))
        )
      }
      for move in facts.moves {
        let color: Color = move.isHighlight ? .white : Color(red: 0.647, green: 0.627, blue: 0.612)
        let x = move.from * 338
        let width = max(3, (move.to - move.from) * 338 - 4)
        context.fill(
          Path(roundedRect: CGRect(x: x, y: 104, width: width, height: 3), cornerRadius: 1.5),
          with: .color(color)
        )
      }
      for label in labels {
        context.draw(
          Text(label.text)
            .font(.system(size: 14, weight: .black, design: .rounded))
            .foregroundStyle(label.color),
          at: CGPoint(x: label.x, y: 119),
          anchor: .leading
        )
      }
    }
  }

  private struct Label {
    var text: String
    var x: CGFloat
    var width: CGFloat
    var color: Color
  }

  /// The exercise of the peak always gets its name. The others do when there is room for it.
  private var labels: [Label] {
    var taken: [Label] = []
    let moves = facts.moves.sorted { $0.isHighlight && !$1.isHighlight }
    for move in moves {
      if taken.contains(where: { $0.text == move.name }) { continue }
      var name = move.name
      var width = NewsType.numberWidth(name, size: 14)
      let isFirst = taken.isEmpty && move.isHighlight
      if isFirst, width > 334 {
        name = String(name.prefix(34)).trimmingCharacters(in: .whitespaces) + "…"
        width = NewsType.numberWidth(name, size: 14)
      }
      let x = min(move.from * 338, max(0, 338 - width))
      let room = isFirst ? 338 : (move.to - move.from) * 338
      guard width <= room, !taken.contains(where: { x < $0.x + $0.width + 6 && $0.x < x + width + 6 }) else { continue }
      taken.append(Label(
        text: name,
        x: x,
        width: width,
        color: move.isHighlight ? .white : Color(red: 0.647, green: 0.627, blue: 0.612)
      ))
    }
    return taken
  }

  /// The highest number, stuck to the top of its bar.
  @ViewBuilder
  private var sticker: some View {
    if let highlight = facts.highlight {
      let value = NewsNumber.text(highlight.value)
      let width = NewsType.numberWidth(value, size: 24) + NewsType.numberWidth(highlight.unit, size: 14) + 26
      let bar = 12 + CGFloat(peakBar) * 6.5 + 2
      let flips = bar + width > 350
      let stick = t.progress(from: 4.9, for: 0.32, NewsCurve.pop)
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(value).newsNumber(24)
        Text(highlight.unit).newsNumber(14)
      }
      .fixedSize()
      .frame(width: width, height: 29)
      .background(
        Color.newsPink,
        in: UnevenRoundedRectangle(
          topLeadingRadius: 14,
          bottomLeadingRadius: flips ? 14 : 0,
          bottomTrailingRadius: flips ? 0 : 14,
          topTrailingRadius: 14,
          style: .continuous
        )
      )
      .scaleEffect(stick, anchor: flips ? .bottomTrailing : .bottomLeading)
      .offset(x: flips ? bar - width : bar, y: max(96, 167 - (waveBars.map(\.height).max() ?? 71)))
    }
  }
}
