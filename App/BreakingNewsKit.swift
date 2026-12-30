import SwiftUI
import UIKit

// MARK: - State

enum NewsCardKind: Int, CaseIterable, Identifiable, Codable {
  case market, music, tv

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .market: return "Market"
    case .music: return "Music"
    case .tv: return "TV"
    }
  }

  /// How long the opening lasts before the card settles.
  var opening: Double {
    switch self {
    case .market: return 4.9
    case .music: return 5.2
    case .tv: return 5.6
    }
  }
}

struct NewsSong: Equatable {
  var title: String
  var artist: String
  var artwork: UIImage?

  /// What plays when nobody picked a song.
  static func none(name: String) -> NewsSong {
    NewsSong(title: "Heavy Breathing", artist: "\(name), live at the gym")
  }
}

/// Everything the three cards show. A value, so a video is made from a copy of it.
struct NewsState {
  var facts: NewsFacts
  var name: String
  var figure: NewsBody = .beast
  var marketLine = 0
  var musicLine = 0
  var story: NewsStory.Kind = .seen
  var song: NewsSong?
  /// Your cut-out head, 220 × 240 points.
  var face: UIImage?

  // When each thing last changed, so the card can react to it.
  var marketLineAt = Date.distantPast
  var figureAt = Date.distantPast
  var musicLineAt = Date.distantPast
  var storyAt = Date.distantPast
  var songAt = Date.distantPast
  var photoAt = Date.distantPast
  var lastSong: NewsSong?

  var shownSong: NewsSong { song ?? .none(name: name) }
  var stories: [NewsStory] { NewsStory.list(for: facts, name: name) }
  var currentStory: NewsStory {
    let stories = stories
    return stories.first { $0.id == story } ?? stories[0]
  }

  mutating func forgetChanges() {
    marketLineAt = .distantPast
    figureAt = .distantPast
    musicLineAt = .distantPast
    storyAt = .distantPast
    songAt = .distantPast
    photoAt = .distantPast
    lastSong = nil
  }
}

/// A moment of a card. The whole drawing comes from it, on screen and in the video.
struct NewsClock {
  var now: Date
  var start: Date

  var t: Double { now.timeIntervalSince(start) }

  func since(_ date: Date) -> Double { now.timeIntervalSince(date) }

  /// Which of `count` drawings is up, each one for `seconds`.
  func frame(_ count: Int, every seconds: Double) -> Int {
    guard t.isFinite, t > 0 else { return 0 }
    return Int(t / seconds) % count
  }

  /// 0 to 1, over and over.
  func loop(_ seconds: Double) -> Double {
    guard t.isFinite, t > 0 else { return 0 }
    return (t / seconds).truncatingRemainder(dividingBy: 1)
  }
}

// MARK: - Motion

enum NewsCurve {
  static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> UnitCurve {
    .bezier(startControlPoint: UnitPoint(x: x1, y: y1), endControlPoint: UnitPoint(x: x2, y: y2))
  }

  static let pop = bezier(0.2, 1.7, 0.4, 1)
  static let land = bezier(0.2, 1.15, 0.3, 1)
  static let whip = bezier(0.75, 0, 0.15, 1)
}

extension Double {
  /// How far along something is that starts at `start` and takes `length` seconds.
  func progress(from start: Double, for length: Double, _ curve: UnitCurve = .linear) -> Double {
    if self <= start { return 0 }
    if self >= start + length { return 1 }
    return curve.value(at: (self - start) / length)
  }

  /// Numbers count up fast and then ease in.
  func countUp(from start: Double, for length: Double) -> Double {
    1 - pow(1 - progress(from: start, for: length), 3)
  }

  func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * self }
}

/// Values at a few moments, with straight lines in between.
func newsKeyframes(_ p: Double, _ frames: [(at: Double, values: [Double])]) -> [Double] {
  guard let first = frames.first, let last = frames.last else { return [] }
  if p <= first.at { return first.values }
  if p >= last.at { return last.values }
  let next = frames.firstIndex { $0.at >= p } ?? 1
  let (a, b) = (frames[next - 1], frames[next])
  let q = (p - a.at) / (b.at - a.at)
  return zip(a.values, b.values).map { q.mix($0, $1) }
}

// MARK: - Letters

/// Tabloid letters: SF, black and condensed. Numbers are always SF Rounded.
enum NewsType {
  /// Rounded numbers are wider and taller, so they go a little smaller next to the letters.
  private static let digitScale = 0.92

  static func text(_ string: String, size: CGFloat) -> Text {
    var result = AttributedString()
    for run in runs(string) {
      var piece = AttributedString(run.text)
      piece.font = run.isNumber
        ? .system(size: size * digitScale, weight: .black, design: .rounded)
        : .system(size: size, weight: .black).width(.condensed)
      result.append(piece)
    }
    return Text(result)
  }

  static func width(_ string: String, size: CGFloat) -> CGFloat {
    runs(string).reduce(0) { width, run in
      let font = run.isNumber
        ? rounded(size: size * digitScale, weight: .black)
        : UIFont.systemFont(ofSize: size, weight: .black, width: .condensed)
      return width + (run.text as NSString).size(withAttributes: [.font: font]).width
    }
  }

  static func numberWidth(_ string: String, size: CGFloat) -> CGFloat {
    // `newsNumber` draws digits that are all equally wide.
    let descriptor = rounded(size: size, weight: .black).fontDescriptor.addingAttributes([
      .featureSettings: [[
        UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
        UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
      ]],
    ])
    return (string as NSString).size(withAttributes: [.font: UIFont(descriptor: descriptor, size: size)]).width
  }

  /// The cards are redrawn on every frame, and the same few texts are measured each time.
  private static var naturalWidths: [String: CGFloat] = [:]
  private static var blocks: [String: Block] = [:]

  /// The biggest size that puts `string` on one line of `width`.
  static func size(_ string: String, width: CGFloat, max: CGFloat) -> CGFloat {
    let natural = naturalWidths[string] ?? self.width(string, size: 100) / 100
    naturalWidths[string] = natural
    return natural > 0 ? Swift.min(max, width / natural) : max
  }

  struct Block: Equatable {
    var rows: [String]
    var size: CGFloat
    var lineHeight: CGFloat
  }

  /// Any text in any box: tries one line, two, three and so on, each as even as it can be,
  /// and keeps the one with the biggest letters.
  static func fit(
    _ string: String,
    width: CGFloat,
    height: CGFloat,
    max: CGFloat,
    leading: CGFloat = 0.88
  ) -> Block {
    let key = "\(string)|\(width)|\(height)|\(max)|\(leading)"
    if let ready = blocks[key] { return ready }
    let words = string.split(separator: " ").map(String.init)
    guard !words.isEmpty else { return Block(rows: [], size: max, lineHeight: max * leading) }
    let widths = words.map { self.width($0, size: 100) / 100 }
    let space = self.width("A A", size: 100) / 100 - self.width("AA", size: 100) / 100
    var best: Block?
    for count in 1...Swift.min(words.count, 5) {
      let rows = evenRows(widths, space: space, count: count)
      let widest = rows.map { $0.width }.max() ?? 1
      let size = Swift.min(max, width / widest, height / (CGFloat(count) * leading))
      if size > (best?.size ?? 0) + 0.5 {
        best = Block(
          rows: rows.map { words[$0.range].joined(separator: " ") },
          size: size,
          lineHeight: size * leading
        )
      }
    }
    let block = best ?? Block(rows: [string], size: max, lineHeight: max * leading)
    blocks[key] = block
    return block
  }

  private static func evenRows(
    _ widths: [CGFloat],
    space: CGFloat,
    count: Int
  ) -> [(range: Range<Int>, width: CGFloat)] {
    func width(_ range: Range<Int>) -> CGFloat {
      widths[range].reduce(0, +) + space * CGFloat(range.count - 1)
    }
    func split(from start: Int, into count: Int) -> [Range<Int>] {
      if count == 1 { return [start..<widths.count] }
      var best: [Range<Int>] = []
      var bestWidth = CGFloat.infinity
      for end in (start + 1)...(widths.count - count + 1) {
        let first = start..<end
        let rest = split(from: end, into: count - 1)
        let widest = ([first] + rest).map(width).max() ?? 0
        if widest < bestWidth {
          bestWidth = widest
          best = [first] + rest
        }
      }
      return best
    }
    return split(from: 0, into: count).map { ($0, width($0)) }
  }

  private static func rounded(size: CGFloat, weight: UIFont.Weight) -> UIFont {
    let font = UIFont.systemFont(ofSize: size, weight: weight)
    return font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? font
  }

  private static func runs(_ string: String) -> [(text: String, isNumber: Bool)] {
    let characters = Array(string)
    var runs: [(text: String, isNumber: Bool)] = []
    for (index, character) in characters.enumerated() {
      let joins = ",.:%".contains(character) && index > 0 && characters[index - 1].isNumber
        && (character == "%" || (index + 1 < characters.count && characters[index + 1].isNumber))
      let isNumber = character.isNumber || joins
      if let last = runs.indices.last, runs[last].isNumber == isNumber {
        runs[last].text.append(character)
      } else {
        runs.append((String(character), isNumber))
      }
    }
    return runs
  }
}

/// A fitted text, row by row.
struct NewsBlockText: View {
  var block: NewsType.Block
  var alignment: HorizontalAlignment = .leading

  var body: some View {
    VStack(alignment: alignment, spacing: 0) {
      ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
        NewsType.text(row, size: block.size)
          .lineLimit(1)
          .fixedSize()
          .frame(height: block.lineHeight)
      }
    }
  }
}

extension View {
  /// Puts a view at a spot of the card, measured from its top left.
  func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat? = nil, _ height: CGFloat? = nil, _ alignment: Alignment = .topLeading) -> some View {
    frame(width: width, height: height, alignment: alignment)
      .offset(x: x, y: y)
  }

  func newsNumber(_ size: CGFloat, weight: Font.Weight = .black) -> some View {
    font(.system(size: size, weight: weight, design: .rounded)).monospacedDigit()
  }
}

extension Color {
  static let newsRed = Color(red: 0.851, green: 0.176, blue: 0.078)
  static let newsYellow = Color(red: 0.957, green: 0.910, blue: 0.039)
  static let newsPink = Color(red: 0.98, green: 0.04, blue: 0.36)
  static let newsButton = Color(red: 0.173, green: 0.173, blue: 0.188)
  static let newsGreen = Color(red: 0, green: 1, blue: 0.631)
}

// MARK: - Art

/// The drawings of the cards, from the `BreakingNews` folder. Animated ones are strips with the
/// frames side by side.
final class NewsArt {
  static let shared = NewsArt()

  private var images: [String: CGImage] = [:]
  private var frames: [String: [CGImage]] = [:]
  private let lock = NSLock()

  static let everything = [
    "tv-door", "tv-walker", "tv-reporter", "music-headphones", "head-bensinho",
    "market-shelves", "market-poster", "market-scale", "market-splash", "market-logo",
    "market-coupon", "market-shutter",
  ] + NewsBody.allCases.flatMap { ["body-\($0.rawValue)", "thumb-\($0.rawValue)"] }

  /// Reads the drawings off the main thread, so the first swipe does not stutter.
  static func warmUp() async {
    await Task.detached(priority: .userInitiated) {
      for name in everything { _ = shared.image(name) }
    }.value
  }

  /// The strips take a lot of memory. Called when the screen closes.
  func drop() {
    lock.withLock {
      images = [:]
      frames = [:]
    }
  }

  func image(_ name: String) -> CGImage? {
    if let ready = lock.withLock({ images[name] }) { return ready }
    guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "BreakingNews"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
          )
    else { return nil }
    lock.withLock { images[name] = image }
    return image
  }

  func strip(_ name: String, count: Int) -> [CGImage] {
    if let ready = lock.withLock({ frames[name] }) { return ready }
    guard let image = image(name) else { return [] }
    let width = image.width / count
    let cut = (0..<count).compactMap {
      image.cropping(to: CGRect(x: $0 * width, y: 0, width: width, height: image.height))
    }
    lock.withLock { frames[name] = cut }
    return cut
  }
}

/// One drawing, or one frame of an animated one, at an exact size.
struct NewsPicture: View {
  var name: String
  var frame = 0
  var of = 1
  var width: CGFloat
  var height: CGFloat

  var body: some View {
    let image = of == 1 ? NewsArt.shared.image(name) : NewsArt.shared.strip(name, count: of).element(frame)
    Group {
      if let image {
        Image(decorative: image, scale: 1).resizable()
      } else {
        Color.clear
      }
    }
    .frame(width: width, height: height)
  }
}

private extension Array {
  func element(_ index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - Album cover

/// The real cover when Apple Music has one. Any other song gets one of these, always the same.
struct NewsCover: View {
  var song: NewsSong
  var size: CGFloat
  var radius: CGFloat

  var body: some View {
    Group {
      if let artwork = song.artwork {
        Image(uiImage: artwork).resizable().scaledToFill()
      } else {
        Canvas { context, canvas in
          context.scaleBy(x: canvas.width / 64, y: canvas.height / 64)
          Self.draw(Self.design(for: song.title), in: context)
        }
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
  }

  /// `hashValue` changes at every launch, so this adds up the letters.
  private static func design(for title: String) -> Int {
    title.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 5
  }

  private static func draw(_ design: Int, in context: GraphicsContext) {
    let ink = Color(red: 0.047, green: 0.043, blue: 0.043)
    func fill(_ color: Color) {
      context.fill(Path(CGRect(x: 0, y: 0, width: 64, height: 64)), with: .color(color))
    }
    func circle(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: Color) {
      context.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: .color(color))
    }
    func shape(_ color: Color, _ draw: (inout Path) -> Void) {
      var path = Path()
      draw(&path)
      context.fill(path, with: .color(color))
    }
    switch design {
    case 0: // ghost
      fill(Color(red: 0.184, green: 0.561, blue: 0.541))
      shape(ink) {
        $0.move(to: CGPoint(x: 8, y: 64))
        $0.addLine(to: CGPoint(x: 8, y: 38))
        $0.addCurve(to: CGPoint(x: 32, y: 12), control1: CGPoint(x: 8, y: 20), control2: CGPoint(x: 18, y: 12))
        $0.addCurve(to: CGPoint(x: 56, y: 38), control1: CGPoint(x: 46, y: 12), control2: CGPoint(x: 56, y: 20))
        $0.addLine(to: CGPoint(x: 56, y: 64))
      }
      circle(23, 34, 6, 6, .newsYellow)
      circle(41, 34, 6, 6, .newsYellow)
    case 1: // eclipse
      fill(Color(red: 0.137, green: 0.082, blue: 0.059))
      circle(32, 32, 24, 24, Color(red: 1, green: 0.69, blue: 0.227))
      circle(36, 34, 21, 21, ink)
    case 2: // flask
      fill(Color(red: 0.678, green: 0.961, blue: 0.051))
      shape(ink) {
        $0.move(to: CGPoint(x: 26, y: 8))
        $0.addLine(to: CGPoint(x: 38, y: 8))
        $0.addLine(to: CGPoint(x: 38, y: 22))
        $0.addLine(to: CGPoint(x: 50, y: 46))
        $0.addCurve(to: CGPoint(x: 44, y: 57), control1: CGPoint(x: 53, y: 52), control2: CGPoint(x: 50, y: 57))
        $0.addLine(to: CGPoint(x: 20, y: 57))
        $0.addCurve(to: CGPoint(x: 14, y: 46), control1: CGPoint(x: 14, y: 57), control2: CGPoint(x: 11, y: 52))
        $0.addLine(to: CGPoint(x: 26, y: 22))
      }
      shape(.white) {
        $0.move(to: CGPoint(x: 21, y: 42))
        $0.addLine(to: CGPoint(x: 43, y: 42))
        $0.addLine(to: CGPoint(x: 47, y: 50))
        $0.addCurve(to: CGPoint(x: 45, y: 53), control1: CGPoint(x: 48, y: 52), control2: CGPoint(x: 47, y: 53))
        $0.addLine(to: CGPoint(x: 19, y: 53))
        $0.addCurve(to: CGPoint(x: 17, y: 50), control1: CGPoint(x: 17, y: 53), control2: CGPoint(x: 16, y: 52))
      }
    case 3: // tiger
      fill(Color(red: 1, green: 0.459, blue: 0.078))
      let stripes: [[(CGFloat, CGFloat)]] = [
        [(0, 0), (14, 0), (20, 22), (0, 14)], [(24, 0), (40, 0), (32, 20)], [(50, 0), (64, 0), (64, 14), (44, 22)],
        [(0, 30), (16, 36), (0, 44)], [(64, 30), (64, 44), (48, 36)],
        [(0, 64), (0, 54), (18, 46), (14, 64)], [(64, 64), (64, 54), (46, 46), (50, 64)],
      ]
      for stripe in stripes {
        shape(ink) { $0.addLines(stripe.map { CGPoint(x: $0.0, y: $0.1) }) }
      }
      shape(.newsYellow) {
        $0.move(to: CGPoint(x: 14, y: 38))
        $0.addCurve(to: CGPoint(x: 50, y: 38), control1: CGPoint(x: 22, y: 26), control2: CGPoint(x: 42, y: 26))
        $0.addCurve(to: CGPoint(x: 14, y: 38), control1: CGPoint(x: 42, y: 50), control2: CGPoint(x: 22, y: 50))
      }
    default: // notes
      fill(.newsPink)
      circle(15, 46, 7, 6, .white)
      circle(39, 41, 7, 6, .white)
      shape(.white) {
        $0.addLines([
          CGPoint(x: 18, y: 46), CGPoint(x: 18, y: 18), CGPoint(x: 46, y: 12), CGPoint(x: 46, y: 41),
          CGPoint(x: 42, y: 41), CGPoint(x: 42, y: 19), CGPoint(x: 22, y: 23), CGPoint(x: 22, y: 46),
        ])
      }
    }
  }
}

/// Any of the three cards at one moment.
struct NewsCard: View {
  var kind: NewsCardKind
  var state: NewsState
  var clock: NewsClock

  var body: some View {
    switch kind {
    case .market: NewsMarketCard(state: state, clock: clock)
    case .music: NewsMusicCard(state: state, clock: clock)
    case .tv: NewsTVCard(state: state, clock: clock)
    }
  }
}
