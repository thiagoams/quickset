import SwiftUI

// Pieces shared by the workout screens. Apple's floor on the Watch is 12 pt for text and
// 28 pt for controls; anything tapped mid-set here is 44 or more.

extension Color {
  /// Bensinho's yellow: his backdrop at home, and a number the crown is changing.
  static let watchYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  static let watchMint = Color(red: 0, green: 1, blue: 161 / 255)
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

  private let spacing: CGFloat = 5

  private var size: CGFloat {
    let count = CGFloat(max(count, 1))
    return min(24, max(14, (width - spacing * (count - 1)) / count))
  }

  var body: some View {
    HStack(spacing: spacing) {
      ForEach(0..<max(count, 1), id: \.self) { index in
        SessionSetMark(
          phase: index < completed ? .done : .upcoming,
          number: index + 1,
          size: size,
          minimumGlyphSize: size >= 20 ? 12 : 0
        )
        .opacity(index <= completed ? 1 : 0.55)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(completed) of \(count) sets done")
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
