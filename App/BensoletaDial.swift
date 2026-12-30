import SwiftUI
import UIKit

// The number is the crown. Tap reps, weight or rest and it grows in its place into a small
// drum, then drag up for more and down for less. Done, at the bottom, puts it away.

/// A number that can be opened and turned, in the workout or in the routine editor.
enum BensoletaNumber: Hashable {
  case reps(BensoletaSet.ID)
  case weight(BensoletaSet.ID)
  case rest(BensoletaSet.ID)
  /// The rest that is running.
  case countdown
  /// A number of the routine editor, by line of sets.
  case planned(line: UUID, RoutineField)

  /// The set of the workout it belongs to.
  var set: BensoletaSet.ID? {
    switch self {
    case let .reps(id), let .weight(id), let .rest(id): return id
    case .countdown, .planned: return nil
    }
  }
}

enum RoutineField: CaseIterable {
  case sets, reps, weight, rest
}

/// What the drum needs to turn one number.
struct BensoletaDialSource {
  /// What the keyboard can write in it.
  enum Typing {
    case none, whole, decimal
  }

  let number: BensoletaNumber
  let name: String
  var unit = ""
  let step: Double
  let range: ClosedRange<Double>
  let value: () -> Double
  /// The value moves by itself while the drum is open, like a countdown.
  var isLive = false
  var typing = Typing.none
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
  nonisolated static let slack = 5.0

  private(set) var source: BensoletaDialSource?
  private var position = 0.0
  private var notch = 0.0
  /// The number as it was when it opened. Each step counts from here.
  private var base = 0.0
  private var opening = 0.0
  /// The number is being typed instead of turned.
  var isTyping = false

  /// When the finger last let go after turning. That lift is not a tap.
  @ObservationIgnored private var turnedAt = Date.distantPast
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

  /// The number on screen, once it is not the one it opened with.
  var changed: Double? {
    guard let source, !source.isLive else { return nil }
    let now = current(source)
    return now == opening ? nil : now
  }

  var justTurned: Bool { Date.now.timeIntervalSince(turnedAt) < 0.15 }

  func open(_ next: BensoletaDialSource) {
    stop()
    position = 0
    notch = 0
    base = next.value()
    opening = base
    isTyping = false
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
    isTyping = false
    source = nil
  }

  /// A number typed on the keyboard. The drum goes on from it.
  func type(_ value: Double) {
    guard let source else { return }
    stop()
    grab = nil
    position = 0
    notch = 0
    base = source.clamped(source.typing == .whole ? value.rounded() : value)
    source.write(base)
    NumberHint.shared.learn()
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

  /// `up` is how far the finger went up since it touched, in points. A gesture that has
  /// already told a drag from a tap passes no slack.
  func drag(up: Double, slack: Double = BensoletaDial.slack) {
    guard let source else { return }
    if grab == nil {
      stop()
      grab = (position, nil)
      click.prepare()
    }
    guard var held = grab else { return }
    if held.slack == nil {
      guard abs(up) >= slack else { return }
      held.slack = up > 0 ? slack : -slack
      grab = held
      isTyping = false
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
    turnedAt = .now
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
    // The countdown is dragged without opening it, so it teaches nothing about the others.
    if source.number != .countdown { NumberHint.shared.learn() }
  }

  /// A small jump that goes nowhere, to show that the drum turns.
  func hop() {
    guard source != nil, grab == nil, ticker == nil, !isTyping, !UIAccessibility.isReduceMotionEnabled else { return }
    land(on: notch, speed: 13)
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
    /// Where the bar with Done goes.
    var bar: Anchor<CGRect>?
  }

  static var defaultValue: Value { Value() }

  static func reduce(value: inout Value, nextValue: () -> Value) {
    let next = nextValue()
    value.numbers.merge(next.numbers) { $1 }
    value.window = next.window ?? value.window
    value.bar = next.bar ?? value.bar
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

  /// The bar with Done takes this place while a number is open.
  func dialBar() -> some View {
    transformAnchorPreference(key: BensoletaDialAnchors.self, value: .bounds) { $0.bar = $1 }
  }
}

/// The same number for the sets still to do.
struct BensoletaSpread {
  let text: String
  let action: () -> Void
}

/// What an open number needs around it in the workout: the area that turns it, the bar with
/// Done and the drum of the countdown, which has no row to grow in.
struct BensoletaDialOverlay: View {
  static let space = "bensoleta"

  var dial: BensoletaDial
  var anchors: BensoletaDialAnchors.Value
  var spread: BensoletaSpread?
  /// How the rest is going, for the bar.
  var restNote: () -> String?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var isHeld = false
  @State private var keyboardTop = CGFloat.infinity

  var body: some View {
    GeometryReader { screen in
      if let source = dial.source, let bar = anchors.bar.map({ screen[$0] }) {
        let window = anchors.window.map { screen[$0] } ?? .zero
        // The screen does not move for the keyboard. Only the bar and its pill do.
        let lift = min(0, keyboardTop - 8 - bar.maxY)
        ZStack(alignment: .topLeading) {
          Color.clear
            .frame(width: window.width, height: window.height)
            .contentShape(.rect)
            .gesture(turning(screen))
            .offset(x: window.minX, y: window.minY)
            .accessibilityHidden(true)
          if source.number == .countdown {
            BensoletaWheel(dial: dial, source: source, caption: "rest left")
              .frame(width: 140, height: 128)
              .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                  .fill(BensoletaStyle.openFill)
                  .shadow(color: .black.opacity(0.6), radius: 20, y: 14)
              }
              .contentShape(.rect)
              .gesture(turning(nil))
              .position(x: bar.midX, y: bar.minY - 76)
              .transition(.opacity)
          }
          if let spread {
            LinearGradient(
              colors: [BensoletaStyle.windowFill.opacity(0), BensoletaStyle.windowFill],
              startPoint: .top,
              endPoint: .init(x: 0.5, y: 0.6)
            )
            .frame(width: window.width, height: 76)
            .offset(x: window.minX, y: window.maxY - 76)
            .allowsHitTesting(false)
            .transition(.opacity)
            Button(action: spread.action) {
              Text(spread.text)
                .font(.system(.callout, design: .rounded, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(BensoletaStyle.mint)
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .background(BensoletaStyle.pillFill, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .position(x: bar.midX, y: bar.minY - 30 + lift)
            .transition(.opacity)
          }
          BensoletaDialBar(
            dial: dial,
            source: source,
            note: { source.number == .countdown ? nil : restNote() }
          )
          .frame(width: bar.width, height: bar.height)
          .offset(x: bar.minX, y: bar.minY + lift)
          .transition(.opacity)
        }
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dial.open)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: spread?.text)
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
      guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { keyboardTop = frame.minY }
    }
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

/// Type, what to do, and Done. Takes the place of the main button while a number is open.
struct BensoletaDialBar: View {
  var dial: BensoletaDial
  let source: BensoletaDialSource
  /// Something more pressing than how to turn it.
  var note: () -> String? = { nil }

  @State private var typed = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 8) {
      if dial.isTyping {
        HStack(spacing: 8) {
          TextField(
            "Type the number",
            text: $typed,
            prompt: Text(source.text(dial.value(at: 0) ?? 0)).foregroundStyle(BensoletaStyle.turning.opacity(0.45))
          )
          .keyboardType(source.typing == .decimal ? .decimalPad : .numberPad)
          .font(.system(.title3, design: .rounded, weight: .heavy))
          .foregroundStyle(BensoletaStyle.turning)
          .focused($isFocused)
          Text(source.unit)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(BensoletaStyle.secondary)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BensoletaStyle.windowFill, in: .capsule)
        .onAppear {
          typed = ""
          isFocused = true
        }
        .onChange(of: typed) { _, text in
          guard let value = Double(text.replacingOccurrences(of: ",", with: ".")) else { return }
          dial.type(value)
        }
      } else {
        if source.typing != .none {
          Button { dial.isTyping = true } label: { label("Type", fill: BensoletaStyle.typeFill, ink: .white) }
            .accessibilityLabel("Type the number")
        }
        BensoletaStyle.text(
          note() ?? "Drag up or down",
          font: .subheadline.weight(.bold),
          digits: .system(.subheadline, design: .rounded, weight: .bold)
        )
        .monospacedDigit()
        .foregroundStyle(Color(white: 0.84))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
      }
      Button { dial.close() } label: { label("Done", fill: FocusedWorkoutChrome.liftGreen, ink: .black) }
    }
    .buttonStyle(.plain)
    .padding(5)
    .frame(maxHeight: .infinity)
    .background(BensoletaStyle.barFill, in: .capsule)
    .contentShape(.capsule)
    .onChange(of: source.number) { typed = "" }
  }

  private func label(_ title: String, fill: Color, ink: Color) -> some View {
    Text(title)
      .font(.callout.weight(.heavy))
      .foregroundStyle(ink)
      .padding(.horizontal, 20)
      .frame(minHeight: 42, maxHeight: .infinity)
      .background(fill, in: .capsule)
      .contentShape(.capsule)
  }
}

/// The number with the values before and after it, and its name under them.
struct BensoletaWheel: View {
  private static let row = 38.0

  var dial: BensoletaDial
  let source: BensoletaDialSource
  var caption: String
  var size: CGFloat = 32

  var body: some View {
    let turned = dial.turned
    VStack(spacing: 0) {
      ZStack {
        ForEach(-2...2, id: \.self) { steps in
          if let value = dial.value(at: steps) {
            item(value, far: Double(steps) - turned)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .mask {
        LinearGradient(
          stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.35),
            .init(color: .black, location: 0.65), .init(color: .clear, location: 1)
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      }
      Text(caption)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color(white: 0.9))
        .lineLimit(1)
        .frame(height: 24, alignment: .top)
    }
    .clipped()
    .accessibilityHidden(true)
  }

  private func item(_ value: Double, far: Double) -> some View {
    let near = max(0, 1 - abs(far))
    return Text(source.text(value))
      .font(.system(size: size, weight: .black, design: .rounded))
      .monospacedDigit()
      .foregroundStyle(near > 0.5 ? BensoletaStyle.turning : .white)
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .padding(.horizontal, 4)
      .scaleEffect(0.62 + 0.38 * near)
      .opacity(0.7 + 0.3 * near)
      .offset(y: far * Self.row)
  }
}
