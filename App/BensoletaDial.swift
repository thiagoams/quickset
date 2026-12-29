import SwiftUI
import UIKit

// The number is the crown. Tap reps, weight or rest and it grows into a small drum, then
// drag up for more and down for less. Same idea as turning the crown on the Watch.

/// A number of the workout that can be opened and turned.
enum BensoletaNumber: Hashable {
  case reps(BensoletaSet.ID)
  case weight(BensoletaSet.ID)
  case rest(BensoletaSet.ID)
  /// The rest that is running.
  case countdown
}

/// What the drum needs to turn one number.
struct BensoletaDialSource {
  let number: BensoletaNumber
  let name: String
  var unit = ""
  let step: Double
  let range: ClosedRange<Double>
  let value: () -> Double
  /// The value moves by itself while the drum is open, like a countdown.
  var isLive = false
  let text: (Double) -> String
  let write: (Double) -> Void

  func clamped(_ value: Double) -> Double {
    min(max(value, range.lowerBound), range.upperBound)
  }
}

@MainActor @Observable
final class BensoletaDial {
  /// How far the finger goes for one step, in points.
  private static let travel = 30.0
  /// Movement under this is a tap.
  static let slack = 5.0

  private(set) var source: BensoletaDialSource?
  private var position = 0.0
  private var notch = 0.0
  /// The number as it was when it opened. Each step counts from here.
  private var base = 0.0

  @ObservationIgnored private var grab: (from: Double, slack: Double?)?
  @ObservationIgnored private var isPastEnd = false
  @ObservationIgnored private var ticker: FrameTicker?
  /// One step, the end of the range, a number opening.
  @ObservationIgnored private let click = UIImpactFeedbackGenerator(style: .soft)
  @ObservationIgnored private let knock = UIImpactFeedbackGenerator(style: .rigid)
  @ObservationIgnored private let press = UIImpactFeedbackGenerator(style: .light)

  var open: BensoletaNumber? { source?.number }
  /// How far the drum is from the value it shows, in steps.
  var turned: Double { position - notch }

  func open(_ next: BensoletaDialSource) {
    stop()
    position = 0
    notch = 0
    base = next.value()
    grab = nil
    isPastEnd = false
    source = next
    play(press)
    click.prepare()
  }

  func close() {
    guard source != nil else { return }
    stop()
    grab = nil
    source = nil
  }

  /// The value `steps` away from the one in the middle. Nil past the ends.
  func value(at steps: Int) -> Double? {
    guard let source else { return nil }
    guard steps != 0 else { return current(source) }
    let place = notch + Double(steps)
    guard ends(source).contains(place) else { return nil }
    return value(source, at: place)
  }

  private func current(_ source: BensoletaDialSource) -> Double {
    source.isLive ? source.value() : value(source, at: notch)
  }

  private func value(_ source: BensoletaDialSource, at place: Double) -> Double {
    source.isLive
      ? source.clamped(source.value() + (place - notch) * source.step)
      : source.clamped(base + place * source.step)
  }

  /// The first and last step there is. The last one may be shorter: 42 kg still gets to 0.
  private func ends(_ source: BensoletaDialSource) -> ClosedRange<Double> {
    let middle = source.isLive ? source.value() : base
    let start = source.isLive ? notch : 0
    let down = ((middle - source.range.lowerBound) / source.step - 0.001).rounded(.up)
    let up = ((source.range.upperBound - middle) / source.step - 0.001).rounded(.up)
    return (start - max(0, down))...(start + max(0, up))
  }

  // MARK: Finger

  /// `up` is how far the finger went up since it touched, in points.
  func drag(up: Double) {
    guard let source else { return }
    if grab == nil {
      stop()
      grab = (position, nil)
      click.prepare()
    }
    guard var held = grab else { return }
    if held.slack == nil {
      guard abs(up) >= Self.slack else { return }
      held.slack = up > 0 ? Self.slack : -Self.slack
      grab = held
    }
    let next = held.from + (up - (held.slack ?? 0)) / Self.travel
    let ends = ends(source)
    let edge = min(max(next, ends.lowerBound), ends.upperBound)
    // At the ends it gives a little and stops, with one firm knock.
    turn(to: edge + min(max((next - edge) * 0.2, -0.45), 0.45))
    if next != edge, !isPastEnd { play(knock) }
    isPastEnd = next != edge
  }

  /// Lets go. False when the finger never moved, which makes it a tap.
  @discardableResult
  func release(speedUp: Double = 0) -> Bool {
    guard let held = grab, let source else { return true }
    grab = nil
    guard held.slack != nil else { return false }
    let speed = speedUp / Self.travel
    // Only a real flick runs on, and never more than 3 steps: nobody wants 20 kg extra by accident.
    let extra = abs(speed) < 9 ? 0 : min(max(speed * 0.08, -3), 3)
    let ends = ends(source)
    let goal = min(max((position + extra).rounded(), ends.lowerBound), ends.upperBound)
    land(on: goal, speed: min(max(speed, -12), 12))
    return true
  }

  // MARK: Movement

  /// Each whole step changes the workout right away, with one click.
  private func turn(to next: Double) {
    guard let source else { return }
    let ends = ends(source)
    let place = min(max(next.rounded(), ends.lowerBound), ends.upperBound)
    position = next
    guard place != notch else { return }
    let value = value(source, at: place)
    notch = place
    source.write(value)
    play(click)
  }

  private func play(_ impact: UIImpactFeedbackGenerator) {
    guard UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true else { return }
    impact.impactOccurred()
    impact.prepare()
  }

  private func land(on goal: Double, speed: Double) {
    stop()
    guard !UIAccessibility.isReduceMotionEnabled else { return turn(to: goal) }
    var at = position
    var speed = speed
    ticker = FrameTicker { [weak self] elapsed in
      guard let self else { return }
      var left = min(elapsed, 0.05)
      while left > 0 {
        let slice = min(left, 0.004)
        speed += (-180 * (at - goal) - 26 * speed) * slice
        at += speed * slice
        left -= slice
      }
      if abs(at - goal) < 0.01, abs(speed) < 0.1 {
        stop()
        turn(to: goal)
      } else {
        turn(to: at)
      }
    }
  }

  private func stop() {
    ticker?.stop()
    ticker = nil
  }
}

/// Calls back once per screen frame until stopped.
@MainActor
private final class FrameTicker: NSObject {
  private var link: CADisplayLink?
  private let onFrame: (Double) -> Void

  init(onFrame: @escaping (Double) -> Void) {
    self.onFrame = onFrame
    super.init()
    let link = CADisplayLink(target: self, selector: #selector(frame))
    link.add(to: .main, forMode: .common)
    self.link = link
  }

  func stop() {
    link?.invalidate()
    link = nil
  }

  @objc private func frame(_ link: CADisplayLink) {
    onFrame(link.targetTimestamp - link.timestamp)
  }
}

// MARK: - On screen

/// Where the numbers are, so the drum can grow out of them, and the area that turns it.
struct BensoletaDialAnchors: PreferenceKey {
  struct Value {
    var numbers: [BensoletaNumber: (bounds: Anchor<CGRect>, source: BensoletaDialSource)] = [:]
    var window: Anchor<CGRect>?
  }

  static var defaultValue: Value { Value() }

  static func reduce(value: inout Value, nextValue: () -> Value) {
    let next = nextValue()
    value.numbers.merge(next.numbers) { $1 }
    value.window = next.window ?? value.window
  }
}

extension View {
  /// Marks the number the drum grows out of. VoiceOver changes it with a swipe, no drum needed.
  func dialNumber(_ source: BensoletaDialSource) -> some View {
    anchorPreference(key: BensoletaDialAnchors.self, value: .bounds) {
      .init(numbers: [source.number: ($0, source)])
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(source.name)
    .accessibilityValue("\(source.text(source.value())) \(source.unit)")
    .accessibilityAdjustableAction { way in
      source.write(source.clamped(source.value() + (way == .increment ? source.step : -source.step)))
    }
  }

  /// Dragging anywhere in here turns the open number, so the finger never has to cover it.
  func dialWindow() -> some View {
    // Adds to what the numbers inside have set, instead of taking its place.
    transformAnchorPreference(key: BensoletaDialAnchors.self, value: .bounds) { $0.window = $1 }
  }
}

struct BensoletaDialOverlay: View {
  static let space = "bensoleta"

  var dial: BensoletaDial
  var anchors: BensoletaDialAnchors.Value

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var isHeld = false

  var body: some View {
    GeometryReader { screen in
      if let source = dial.source, let number = anchors.numbers[source.number].map({ screen[$0.bounds] }) {
        let width = BensoletaDrum.width(of: source)
        let window = anchors.window.map { screen[$0] } ?? .zero
        ZStack(alignment: .topLeading) {
          Color.black.opacity(0.55)
            .clipShape(.rect(topLeadingRadius: BensoletaMetrics.corner, topTrailingRadius: BensoletaMetrics.corner))
            .frame(width: window.width, height: window.height)
            .contentShape(.rect)
            .gesture(turning(screen))
            .offset(x: window.minX, y: window.minY)
            .transition(.opacity)
          BensoletaDrum(source: source, values: (-3...3).map(dial.value(at:)), turned: dial.turned)
            .contentShape(.rect)
            .gesture(turning(nil))
            .position(
              x: min(max(number.midX, width / 2 + 8), screen.size.width - width / 2 - 8),
              y: min(max(number.midY, BensoletaDrum.height / 2 + 8), screen.size.height - BensoletaDrum.height / 2 - 12)
            )
            .id(source.number)
            .transition(reduceMotion ? .opacity : .scale(
              scale: 0.4,
              anchor: UnitPoint(x: number.midX / screen.size.width, y: number.midY / screen.size.height)
            ).combined(with: .opacity))
        }
      }
    }
    .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.25), value: dial.open)
    .accessibilityHidden(true)
    .onChange(of: isHeld) { _, held in
      // The system took the touch away. After a normal lift there is nothing left to let go.
      if !held { dial.release() }
    }
  }

  private func turning(_ screen: GeometryProxy?) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
      .updating($isHeld) { _, held, _ in held = true }
      .onChanged { dial.drag(up: -$0.translation.height) }
      .onEnded { drag in
        guard !dial.release(speedUp: -drag.velocity.height) else { return }
        // A tap: on another number, that one opens. Anywhere else, this one closes.
        let hit = screen.flatMap { screen in
          anchors.numbers.values.first { screen[$0.bounds].contains(drag.location) }
        }
        if let hit, hit.source.number != dial.open {
          dial.open(hit.source)
        } else {
          dial.close()
        }
      }
  }
}

/// The number, grown into a field, with the values before and after it.
private struct BensoletaDrum: View {
  static let height: CGFloat = 148
  private static let row = 43.0

  static func width(of source: BensoletaDialSource) -> CGFloat {
    if case .weight = source.number { return 146 }
    return 124
  }

  let source: BensoletaDialSource
  /// From 3 steps before to 3 after. Nil past the ends.
  let values: [Double?]
  let turned: Double

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    ZStack {
      ForEach(values.indices, id: \.self) { index in
        if let value = values[index] {
          item(value, far: Double(index - values.count / 2) - turned)
        }
      }
    }
    .transaction { $0.animation = nil }
    .frame(width: Self.width(of: source), height: Self.height)
    .background(BensoletaStyle.drumFill)
    .clipShape(shape)
    .overlay { shape.strokeBorder(BensoletaStyle.turning, lineWidth: 2.5) }
    .shadow(color: .black.opacity(0.55), radius: 20, y: 14)
  }

  private func item(_ value: Double, far: Double) -> some View {
    let near = max(0, 1 - abs(far))
    return HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text(source.text(value))
        .font(.system(size: 40, weight: .black, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(near > 0.5 ? BensoletaStyle.turning : .white)
      if near > 0.5, !source.unit.isEmpty {
        Text(source.unit)
          .font(.system(size: 14, weight: .heavy, design: .rounded))
          .foregroundStyle(.white)
          .opacity(near * 3 - 2)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .padding(.horizontal, 10)
    .scaleEffect(0.52 + 0.48 * near)
    .opacity(abs(far) > 1.8 ? 0 : 0.5 + 0.5 * near)
    .offset(y: far * Self.row)
  }
}
