import SwiftUI

// Pieces shared by the workout screens. Apple's floor on the Watch is 12 pt for text and
// 28 pt for controls; anything tapped mid-set here is 44 or more.

extension Color {
  /// Bensinho's yellow: his backdrop at home, and a number the crown is changing.
  static let watchYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  static let watchMint = Color(red: 0, green: 1, blue: 161 / 255)
  /// The green of the set squares on the iPhone.
  static let setMint = Color(red: 112 / 255, green: 250 / 255, blue: 167 / 255)
  /// The yellow of a warmup on the iPhone.
  static let warmupYellow = Color(red: 250 / 255, green: 226 / 255, blue: 76 / 255)
  static let watchTile = Color(red: 31 / 255, green: 31 / 255, blue: 35 / 255)
}

/// "45" or "47.5".
func watchKg(_ kg: Double) -> String { String(format: "%g", kg) }

extension SetTarget {
  /// "10 × 45 kg"
  var watchLabel: String { "\(reps) × \(watchKg(weightKg)) kg" }
}

/// Set squares of one exercise. They only tell; undo is a button of its own, so a
/// brush of the finger cannot wipe a set.
struct WatchSetSquares: View {
  var count: Int
  var completed: Int
  var width: CGFloat
  /// Off while resting: nothing to lift yet, so the sets to come all look the same.
  var lightsNext = true
  /// They come before the sets, with a flame, and are not numbered.
  var warmups: [WarmupSet] = []

  private let spacing: CGFloat = 5

  private var size: CGFloat {
    let count = CGFloat(max(count, 1) + warmups.count)
    return min(24, max(14, (width - spacing * (count - 1)) / count))
  }

  var body: some View {
    let nextWarmup = completed < count ? warmups.first { !$0.isDone }?.id : nil
    HStack(spacing: spacing) {
      ForEach(warmups) { warmup in
        WatchSetSquare(number: nil, isDone: warmup.isDone, isNext: lightsNext && warmup.id == nextWarmup, size: size)
      }
      ForEach(0..<max(count, 1), id: \.self) { index in
        WatchSetSquare(number: index + 1, isDone: index < completed, isNext: lightsNext && nextWarmup == nil && index == completed, size: size)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      (warmups.isEmpty ? "" : "\(warmups.count(where: \.isDone)) of \(warmups.count) warmups, ")
        + "\(completed) of \(count) sets done"
    )
  }
}

/// Same as on the iPhone: green once done and for the next one, a white outline while it waits.
private struct WatchSetSquare: View {
  /// Nil for a warmup.
  var number: Int?
  var isDone: Bool
  var isNext: Bool
  var size: CGFloat

  private var isLit: Bool { isDone || isNext }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
    Group {
      if isDone {
        Image(systemName: "checkmark")
      } else if let number {
        Text("\(number)")
      } else {
        Image(systemName: "flame.fill")
      }
    }
    .font(.system(size: max(size * 0.5, size >= 20 ? 12 : 0), weight: .black, design: .rounded))
    .foregroundStyle(isLit ? .black : .white)
    .frame(width: size, height: size)
    .background(isLit ? (number == nil ? Color.warmupYellow : .setMint) : Color.watchTile, in: shape)
    .overlay { shape.strokeBorder(.white, lineWidth: max(1.5, size * 0.074)) }
    .background { shape.fill(Color(white: 0.73)).offset(y: size * 0.12) }
  }
}

/// Undo, in the corner beside the clock. Drawn at 32 pt, tapped at 44.
struct WatchUndoButton: View {
  var ink: Color
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "arrow.uturn.backward")
        .font(.system(size: 15, weight: .heavy))
        .foregroundStyle(ink)
        .frame(width: 32, height: 32)
        .background(ink.opacity(ink == .black ? 0.14 : 0.2), in: Circle())
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .watchCorner(leading: 8)
    .accessibilityLabel("Undo set")
  }
}

/// Which of the side by side pages is on screen, in a color that reads on any zone.
struct WatchPageDots: View {
  var count: Int
  var index: Int
  var ink: Color

  var body: some View {
    HStack(spacing: 4) {
      ForEach(0..<count, id: \.self) { dot in
        Circle()
          .fill(ink.opacity(dot == index ? 1 : 0.4))
          .frame(width: 5, height: 5)
      }
    }
    .padding(.bottom, 3)
    .ignoresSafeArea(.container, edges: .bottom)
    .animation(.easeInOut(duration: 0.25), value: index)
    .animation(.easeInOut(duration: 0.25), value: ink)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// "1 of 5", in the corner beside the clock.
struct WatchCornerLabel: View {
  var text: String

  var body: some View {
    Text(text)
      .font(.system(size: 14, weight: .bold))
      .monospacedDigit()
      .foregroundStyle(.white.opacity(0.65))
      .frame(height: 44)
      .watchCorner(leading: 21)
  }
}

extension View {
  /// For the content of a scroll view: follows the top of the screen and darkens it, so
  /// the clock stays readable over the cards.
  func clockShade() -> some View {
    overlay(alignment: .top) {
      LinearGradient(
        stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 1)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 52)
      .visualEffect { content, geo in
        let top = geo.frame(in: .global).minY
        return content
          .opacity(min(1, max(0, -top / 16)))
          .offset(y: max(0, -top))
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  /// Down to the page dots. The system stops well above them.
  func watchPage() -> some View {
    padding(.bottom, 9)
      .ignoresSafeArea(.container, edges: .bottom)
  }

  /// Centers a 44 pt tall view on the clock's line.
  fileprivate func watchCorner(leading: CGFloat) -> some View {
    padding(.leading, leading)
      // The clock's middle is 17 pt above the content, on every size.
      .offset(y: -39)
  }
}

/// Hands the crown over in whole steps: +1 for each notch up, -1 for each one down.
private struct CrownSteps: ViewModifier {
  var isActive: Bool
  var onStep: (Int) -> Void

  @State private var position = 0.0
  @State private var notch = 0
  @FocusState private var isFocused: Bool

  func body(content: Content) -> some View {
    content
      .focusable(isActive)
      .focused($isFocused)
      .focusEffectDisabled()
      .digitalCrownRotation(
        $position,
        from: -10_000,
        through: 10_000,
        by: 1,
        sensitivity: .low,
        isContinuous: false,
        isHapticFeedbackEnabled: true
      )
      .digitalCrownAccessory(.hidden)
      .onChange(of: position) { _, position in
        let new = Int(position.rounded())
        guard new != notch else { return }
        let steps = new - notch
        notch = new
        if isActive { onStep(steps) }
      }
      .onAppear { isFocused = isActive }
      .onChange(of: isActive) { _, active in isFocused = active }
  }
}

extension View {
  func crownSteps(isActive: Bool = true, onStep: @escaping (Int) -> Void) -> some View {
    modifier(CrownSteps(isActive: isActive, onStep: onStep))
  }

  /// Double Tap presses this button (Series 9 and later, watchOS 11).
  @ViewBuilder
  func doubleTapAction(_ isEnabled: Bool = true) -> some View {
    if #available(watchOS 11.0, *) {
      handGestureShortcut(.primaryAction, isEnabled: isEnabled)
    } else {
      self
    }
  }
}
