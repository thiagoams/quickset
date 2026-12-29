import SwiftUI

/// A hand-drawn balloon, just big enough for its line. The tail ends at the character.
///
/// It is blown out of the tip of the tail: up first, thin, then it fills with air and the
/// words pop in one by one. A new line stretches it to the new size like a soap bubble,
/// and it goes back in the way it came.
struct CharacterSpeechBalloon: View {
  var line: String
  /// Goes up with each line, so saying the same one twice still shows.
  var turn = 0
  /// False sends the balloon back to where it came from.
  var isOut: Bool
  var tail = SpeechBalloonTail.below
  var tailLength: CGFloat
  /// Lines wrap at this width. A very long one gets a bit more, so it doesn't turn into a tower.
  var textWidth: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// How much of the balloon is out, from 0 to 1.
  @State private var height: CGFloat = 0
  @State private var width: CGFloat = 0
  /// The size it is drawn at. It chases the size the line needs.
  @State private var bodyWidth: CGFloat = 0
  @State private var bodyHeight: CGFloat = 0
  /// Goes from 1 to 0 while the skin settles.
  @State private var ripple: Double = 0
  @State private var spoken: TimeInterval = 0
  @State private var isTextOut = false

  private struct Cue: Equatable {
    var line: String
    var turn: Int
    var isOut: Bool
  }

  private var words: [Substring] { line.split(separator: " ") }

  /// Each word knows its place, so it can wait for its turn.
  private var text: Text {
    words.enumerated().reduce(Text(verbatim: "")) { text, word in
      let next = Text(verbatim: String(word.element)).customAttribute(SpokenWord(index: word.offset))
      return word.offset == 0 ? next : Text("\(text) \(next)")
    }
  }

  var body: some View {
    BalloonLayout(textWidth: textWidth) {
      text
        .font(.system(size: 14, weight: .black, design: .rounded))
        .foregroundStyle(.black)
        .multilineTextAlignment(.center)
        // One long word gets smaller. It never breaks in the middle.
        .lineLimit(words.count == 1 ? 1 : 5)
        .minimumScaleFactor(words.count == 1 ? 0.7 : 1)
        .textRenderer(SpokenText(elapsed: spoken))
        // Never quite zero, so the words are ready by the time they are said.
        .opacity(isTextOut ? 1 : 0.004)
    }
    .onGeometryChange(for: CGSize.self, of: \.size) { stretch(to: $0) }
    .background { balloon }
    .opacity(reduceMotion && !isOut ? 0 : 1)
    .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: isOut)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(line)
    .accessibilityAddTraits(.isStaticText)
    .onAppear { if isOut { blowOut() } }
    .onChange(of: Cue(line: line, turn: turn, isOut: isOut)) { old, new in
      if !new.isOut {
        goBackIn()
      } else if !old.isOut {
        blowOut()
      } else {
        sayNext()
      }
    }
  }

  private var balloon: some View {
    // Redrawn a few times a second, like the character's own lines.
    TimelineView(.animation(minimumInterval: 0.17, paused: reduceMotion || !isOut)) { context in
      DrawnBalloon(
        bodyWidth: bodyWidth,
        bodyHeight: bodyHeight,
        ripple: ripple,
        tail: tail,
        tailLength: tailLength,
        take: reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate / 0.17) % 3
      )
      .fill(.white)
    }
    .padding(.bottom, -tailLength)
    .scaleEffect(x: width, y: height, anchor: tip)
    .rotationEffect(.degrees((1 - width) * 9), anchor: tip)
  }

  private var tip: UnitPoint { UnitPoint(x: tail.spot, y: 1) }

  /// Sideways first, then up, both past the mark and back.
  private func stretch(to size: CGSize) {
    guard isOut, !reduceMotion, bodyWidth > 0 else {
      bodyWidth = size.width
      bodyHeight = size.height
      return
    }
    withAnimation(.spring(response: 0.38, dampingFraction: 0.46)) { bodyWidth = size.width }
    withAnimation(.spring(response: 0.44, dampingFraction: 0.42).delay(0.05)) { bodyHeight = size.height }
  }

  private func wobble() {
    ripple = 1
    withAnimation(.linear(duration: 0.8)) { ripple = 0 }
  }

  private func blowOut() {
    guard !reduceMotion else { return showStill() }
    withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) { height = 1 }
    withAnimation(.spring(response: 0.36, dampingFraction: 0.58).delay(0.06)) { width = 1 }
    wobble()
    speak(after: 0.17)
  }

  private func sayNext() {
    guard !reduceMotion else { return showStill() }
    withAnimation(.easeOut(duration: 0.08)) {
      height = 0.9
      width = 0.96
    } completion: {
      guard isOut else { return }
      withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
        height = 1
        width = 1
      }
    }
    wobble()
    speak(after: 0.1)
  }

  /// A last gulp of air, then all of it out.
  private func goBackIn() {
    guard !reduceMotion else { return }
    withAnimation(.easeOut(duration: 0.08)) { isTextOut = false }
    withAnimation(.timingCurve(0.6, -0.35, 0.75, 0.2, duration: 0.24)) {
      height = 0
      width = 0
    }
  }

  private func speak(after delay: TimeInterval) {
    spoken = 0
    isTextOut = true
    let duration = SpokenText.duration(words: words.count)
    withAnimation(.linear(duration: duration).delay(delay)) { spoken = duration }
  }

  private func showStill() {
    height = 1
    width = 1
    isTextOut = true
    spoken = SpokenText.duration(words: words.count)
  }
}

private struct SpokenWord: TextAttribute {
  var index: Int
}

/// Words pop in one after the other. They keep their places, so nothing reflows.
private struct SpokenText: TextRenderer {
  var elapsed: TimeInterval

  var animatableData: Double {
    get { elapsed }
    set { elapsed = newValue }
  }

  private static let gap: TimeInterval = 0.05
  private static let pop: TimeInterval = 0.2

  static func duration(words: Int) -> TimeInterval {
    gap * Double(max(0, words - 1)) + pop
  }

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    for line in layout {
      for run in line {
        let start = Self.gap * Double(run[SpokenWord.self]?.index ?? 0)
        let progress = min(1, max(0, (elapsed - start) / Self.pop))
        guard progress > 0 || elapsed == 0 else { continue }
        // Goes a little past full size on the way in.
        let left = progress - 1
        let scale = 0.4 + 0.6 * (1 + 2.7 * left * left * left + 1.7 * left * left)
        let box = run.typographicBounds.rect
        var word = context
        if progress == 0 { word.opacity = 0.01 }
        word.translateBy(x: box.midX, y: box.midY)
        word.scaleBy(x: scale, y: scale)
        word.translateBy(x: -box.midX, y: -box.midY)
        word.draw(run)
      }
    }
  }
}

/// Hugs the line: as few rows as fit the width, then as narrow as those rows allow.
private struct BalloonLayout: Layout {
  var textWidth: CGFloat

  /// Room for the round ends.
  private static let sides: CGFloat = 20
  private static let ends: CGFloat = 12
  private static let tallText: CGFloat = 56
  /// Any less and the tail is wider than what it hangs from.
  private static let shortestText: CGFloat = 62

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let text = textSize(subviews)
    return CGSize(width: text.width + Self.sides * 2, height: text.height + Self.ends * 2)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(
      at: CGPoint(x: bounds.midX, y: bounds.midY),
      anchor: .center,
      proposal: ProposedViewSize(width: bounds.width - Self.sides * 2, height: bounds.height)
    )
  }

  private func textSize(_ subviews: Subviews) -> CGSize {
    guard let text = subviews.first else { return .zero }
    func size(_ width: CGFloat) -> CGSize {
      text.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
    var best = size(textWidth)
    guard best.height > text.sizeThatFits(.unspecified).height + 0.5 else {
      return CGSize(width: max(Self.shortestText, ceil(best.width)), height: best.height)
    }
    if best.height > Self.tallText { best = size(textWidth * 1.25) }

    // Even rows: "Smells too good / in here. Fix it." and not one long row over a short one.
    var narrow = best.width / 2, wide = best.width
    while wide - narrow > 2 {
      let middle = (narrow + wide) / 2
      let candidate = size(middle)
      if candidate.height <= best.height + 0.5, candidate.width <= middle + 0.5 { wide = middle } else { narrow = middle }
    }
    return CGSize(width: max(Self.shortestText, ceil(wide)), height: best.height)
  }
}

/// Where the balloon hangs from the character. The tail keeps its thickness whatever the body does.
enum SpeechBalloonTail {
  /// Over the head, tail straight down.
  case below
  /// Beside the head, tail curling down to the mouth on its left.
  case side

  /// Where the tip is, across the body.
  var spot: CGFloat {
    switch self {
    case .below: 0.24
    case .side: -0.03
    }
  }

  /// Points from the tip, then down the tail from 0 to 1. From the tip up to the body.
  fileprivate var left: [(x: CGFloat, y: CGFloat)] {
    switch self {
    case .below: [(0, 1), (2.5, 0.5), (6, 0)]
    case .side: [(0, 1), (20, 0.76), (33, -0.1)]
    }
  }

  /// And back down the other side.
  fileprivate var right: [(x: CGFloat, y: CGFloat)] {
    switch self {
    case .below: [(26, 0), (14, 0.3), (6, 0.66)]
    case .side: [(43, 0), (36, 0.64), (26, 0.98), (13, 1.08)]
    }
  }

  /// The side tail starts further left, over the first bit of the body.
  fileprivate var skinStart: Int { self == .side ? 1 : 0 }
}

private struct DrawnBalloon: Shape {
  var bodyWidth: CGFloat
  var bodyHeight: CGFloat
  /// Waves running around the skin, from 1 down to 0.
  var ripple: Double
  var tail: SpeechBalloonTail
  /// The part below the body.
  var tailLength: CGFloat
  /// The same balloon drawn by a hand that shakes a little: 0, 1 or 2.
  var take = 0

  var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double> {
    get { AnimatablePair(AnimatablePair(bodyWidth, bodyHeight), ripple) }
    set {
      bodyWidth = newValue.first.first
      bodyHeight = newValue.first.second
      ripple = newValue.second
    }
  }

  /// The body, clockwise from the left of the tail to its right. Across the width, then down.
  private static let skin: [(x: CGFloat, y: CGFloat)] = [
    (0.214, 0.945), (0.147, 0.879), (0.071, 0.775),
    (0.013, 0.654), (0.000, 0.509), (0.014, 0.364), (0.070, 0.239), (0.149, 0.140),
    (0.248, 0.082), (0.346, 0.020), (0.453, 0.002), (0.561, 0.005), (0.667, 0.031),
    (0.771, 0.068), (0.863, 0.144), (0.947, 0.236), (0.990, 0.368), (0.998, 0.514),
    (0.976, 0.657), (0.931, 0.789), (0.851, 0.886), (0.757, 0.957), (0.651, 0.989),
    (0.544, 0.985), (0.470, 1.000),
  ]

  /// The tip stays where the frame has it, so the body moves and the tail doesn't.
  func path(in rect: CGRect) -> Path {
    let tip = CGPoint(x: rect.minX + tail.spot * rect.width, y: rect.maxY)
    let left = tip.x - tail.spot * bodyWidth
    let bottom = tip.y - tailLength
    let center = CGPoint(x: left + bodyWidth / 2, y: bottom - bodyHeight / 2)
    let wave = ripple * ripple * 3.5

    func hang(_ spot: (x: CGFloat, y: CGFloat)) -> CGPoint {
      CGPoint(x: tip.x + spot.x, y: bottom - 1 + spot.y * (tailLength + 1))
    }
    let skin = Self.skin.dropFirst(tail.skinStart).map { spot in
      let point = CGPoint(x: left + spot.x * bodyWidth, y: bottom - (1 - spot.y) * bodyHeight)
      let angle = atan2(spot.y - 0.5, spot.x - 0.5)
      let push = wave * sin(angle * 3 + (1 - ripple) * 14)
      let reach = max(1, hypot(point.x - center.x, point.y - center.y))
      return CGPoint(
        x: point.x + (point.x - center.x) / reach * push,
        y: point.y + (point.y - center.y) / reach * push
      )
    }
    let points = (tail.left.map(hang) + skin + tail.right.map(hang)).enumerated().map { index, point in
      // Up to a point off, except the tip, which stays on the character.
      guard index > 0 else { return point }
      let seed = Double(index * 7 + take * 13)
      return CGPoint(x: point.x + sin(seed * 1.7) * 0.8, y: point.y + cos(seed * 2.3) * 0.8)
    }
    let count = points.count

    var path = Path()
    path.move(to: points[0])
    for i in points.indices {
      let start = points[i], end = points[(i + 1) % count]
      let before = points[(i + count - 1) % count], after = points[(i + 2) % count]
      // The tip is the one place where the pen stops, so nothing curves through it.
      let leaving = i == 0 ? .zero : CGPoint(x: (end.x - before.x) / 6, y: (end.y - before.y) / 6)
      let arriving = i == count - 1 ? .zero : CGPoint(x: (after.x - start.x) / 6, y: (after.y - start.y) / 6)
      path.addCurve(
        to: end,
        control1: CGPoint(x: start.x + leaving.x, y: start.y + leaving.y),
        control2: CGPoint(x: end.x - arriving.x, y: end.y - arriving.y)
      )
    }
    path.closeSubpath()
    return path
  }
}
