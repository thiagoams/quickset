import SwiftUI
import UIKit

// The number is the crown. Tap reps, weight or rest and it grows in its place into a small
// drum, then drag up for more and down for less. A tap anywhere else puts it away.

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

  /// In the same row a tap goes straight from one number to the other. In another one it only
  /// closes, so a stray finger never changes the wrong set.
  func sharesRow(with other: BensoletaNumber) -> Bool {
    if case let .planned(line, _) = self, case let .planned(otherLine, _) = other { return line == otherLine }
    return set != nil && set == other.set
  }
}

enum RoutineField: CaseIterable {
  case sets, reps, weight, rest
}

/// What the drum needs to turn one number.
struct BensoletaDialSource {
  let number: BensoletaNumber
  let name: String
  var unit = ""
  let step: Double
  /// Each step lands on a weight there is, also when it starts between two of them.
  var isWeight = false
  /// Only the weight can also be typed. The others are a short drag away.
  var canType = false
  let range: ClosedRange<Double>
  let value: () -> Double
  /// The value moves by itself while the drum is open, like a countdown.
  var isLive = false
  let text: (Double) -> String
  let write: (Double) -> Void

  func clamped(_ value: Double) -> Double {
    min(max(value, range.lowerBound), range.upperBound)
  }

  /// The number `steps` away from `value`.
  func moved(_ value: Double, by steps: Double) -> Double {
    clamped(isWeight ? WeightStep.value(from: value, by: steps, step: step) : value + steps * step)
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

  /// Where the row of the open number is on the screen, for the routine editor to scroll to.
  @ObservationIgnored var rowFrame = CGRect.zero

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

  /// A tap on a number while any may be open. The open weight goes on to the keyboard.
  func tap(_ next: BensoletaDialSource) {
    guard let current = open else { return open(next) }
    if next.number == current {
      guard !isTyping else { return }
      if next.canType { isTyping = true } else { close() }
    } else if next.number.sharesRow(with: current) {
      open(next)
    } else {
      close()
    }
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
    base = source.clamped(value)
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
      : source.moved(base, by: place)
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
    /// Where the main button is.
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
  func dialNumber(_ source: BensoletaDialSource, isTyping: Bool = false) -> some View {
    anchorPreference(key: BensoletaDialAnchors.self, value: .bounds) {
      .init(numbers: [source.number: ($0, source)])
    }
    .accessibilityElement(children: isTyping ? .contain : .ignore)
    .accessibilityAddTraits(isTyping ? [] : .isButton)
    .accessibilityLabel(source.name)
    .accessibilityValue("\(source.text(source.value())) \(source.unit)")
    .accessibilityAdjustableAction { way in
      source.write(source.moved(source.value(), by: way == .increment ? 1 : -1))
    }
  }

  /// Dragging anywhere in here turns the open number, so the finger never has to cover it.
  func dialWindow() -> some View {
    // Adds to what the numbers inside have set, instead of taking its place.
    transformAnchorPreference(key: BensoletaDialAnchors.self, value: .bounds) { $0.window = $1 }
  }

  /// The countdown and the offer for the next sets go right above this.
  func dialBar() -> some View {
    transformAnchorPreference(key: BensoletaDialAnchors.self, value: .bounds) { $0.bar = $1 }
  }
}

/// The same number for the sets still to do.
struct BensoletaSpread {
  let text: String
  let action: () -> Void
}

/// What an open number needs around it in the workout: the area that turns and closes it, the
/// offer for the next sets and the drum of the countdown, which has no row to grow in.
struct BensoletaDialOverlay: View {
  static let space = "bensoleta"

  var dial: BensoletaDial
  var anchors: BensoletaDialAnchors.Value
  var spread: BensoletaSpread?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var isHeld = false
  @State private var keyboardTop = CGFloat.infinity

  var body: some View {
    GeometryReader { screen in
      if let source = dial.source, let bar = anchors.bar.map({ screen[$0] }) {
        let window = anchors.window.map { screen[$0] } ?? .zero
        // The offer stays above the keyboard.
        let lift = min(0, keyboardTop - bar.minY)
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
            .offset(x: window.minX, y: window.maxY - 76 + lift)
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
        let hit = screen.flatMap { screen in
          anchors.numbers.values.first { screen[$0.bounds].contains(drag.location) }
        }
        if let hit { dial.tap(hit.source) } else { dial.close() }
      }
  }
}

/// The open number, typed right where it is. In UIKit because the checkmark belongs to the field
/// there and always comes up with the keyboard. SwiftUI leaves that to the screen around it.
private struct BensoletaTypeField: UIViewRepresentable {
  final class Field: UITextField {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window != nil { becomeFirstResponder() }
    }
  }

  @MainActor
  final class Coordinator: NSObject, UITextFieldDelegate {
    let dial: BensoletaDial
    let number: BensoletaNumber

    init(dial: BensoletaDial, number: BensoletaNumber) {
      self.dial = dial
      self.number = number
    }

    /// Saved with each key. Once the number is closed, a key hit while the keyboard slides away is not meant.
    @objc func changed(_ field: UITextField) {
      guard dial.open == number, dial.isTyping,
            let value = Double((field.text ?? "").replacingOccurrences(of: ",", with: ".")) else { return }
      dial.type(value)
    }

    @objc func done() { dial.close() }

    func textFieldDidEndEditing(_ field: UITextField) {
      // Put away by scrolling: back to the drum.
      if dial.open == number { dial.isTyping = false }
    }
  }

  var dial: BensoletaDial
  let source: BensoletaDialSource

  func makeCoordinator() -> Coordinator { Coordinator(dial: dial, number: source.number) }

  func makeUIView(context: Context) -> Field {
    let field = Field()
    let heavy = UIFont.systemFont(ofSize: 28, weight: .heavy)
    field.font = heavy.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 28) } ?? heavy
    field.textColor = UIColor(BensoletaStyle.turning)
    field.tintColor = .white
    field.textAlignment = .center
    field.keyboardType = .decimalPad
    field.keyboardAppearance = .dark
    field.attributedPlaceholder = NSAttributedString(
      string: source.text(dial.value(at: 0) ?? source.value()),
      attributes: [.foregroundColor: UIColor(BensoletaStyle.turning).withAlphaComponent(0.45)]
    )
    field.accessibilityLabel = "Type the number"
    field.delegate = context.coordinator
    field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)

    // This keyboard has no return key. The checkmark is the system's own way out.
    let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
    bar.items = [
      UIBarButtonItem(systemItem: .flexibleSpace),
      UIBarButtonItem(barButtonSystemItem: .done, target: context.coordinator, action: #selector(Coordinator.done))
    ]
    bar.tintColor = .white
    bar.sizeToFit()
    field.inputAccessoryView = bar
    return field
  }

  func updateUIView(_ field: Field, context: Context) {}

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
    let size = uiView.intrinsicContentSize
    return CGSize(width: proposal.width ?? size.width, height: size.height)
  }
}

/// The number with the values before and after it, and its name under them.
struct BensoletaWheel: View {
  private static let row = 38.0
  static let top: CGFloat = 30

  var dial: BensoletaDial
  let source: BensoletaDialSource
  var caption: String
  var size: CGFloat = 32
  /// Room for the keyboard over the numbers. The others in the row keep it empty, to stay level.
  var hasTop = false

  var body: some View {
    if dial.isTyping, dial.open == source.number {
      VStack(spacing: 2) {
        BensoletaTypeField(dial: dial, source: source)
        Text(caption)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Color(white: 0.9))
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      drum
    }
  }

  private var drum: some View {
    let turned = dial.turned
    return VStack(spacing: 0) {
      if hasTop {
        Image(systemName: "keyboard")
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(.white)
          .opacity(source.canType ? 1 : 0)
          .frame(height: Self.top, alignment: .bottom)
      }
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
