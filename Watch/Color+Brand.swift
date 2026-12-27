//
//  Color+Brand.swift
//  QuickSet Watch
//
//  Created by Thiago A.M.S. on 15/05/2026.
//

import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Tap-BPM zone cycling. Toggle from the button lab; tap BPM / rest in a session.
enum HeartRateZoneDebug {
  static let cyclingStorageKey = "debug.heartRateZoneCycling"

  static var cyclingEnabled: Bool {
    get { UserDefaults.standard.bool(forKey: cyclingStorageKey) }
    set { UserDefaults.standard.set(newValue, forKey: cyclingStorageKey) }
  }
}

enum HeartRateZone: Int, CaseIterable, Identifiable {
  case one = 1
  case two
  case three
  case four
  case five

  var id: Int { rawValue }

  static func estimated(from bpm: Double, maxHR: Double = 190) -> HeartRateZone {
    let pct = bpm / max(maxHR, 1)
    switch pct {
    case ..<0.6: return .one
    case ..<0.7: return .two
    case ..<0.8: return .three
    case ..<0.9: return .four
    default: return .five
    }
  }
}

/// Fitness-style time-in-zone summary for a History workout detail.
struct HeartRateZoneBreakdown: Equatable {
  struct Row: Equatable, Identifiable {
    var zone: HeartRateZone
    var duration: TimeInterval
    /// Inclusive lower BPM bound; nil = open (Zone 1).
    var lowerBPM: Int?
    /// Inclusive upper BPM bound; nil = open (Zone 5).
    var upperBPM: Int?

    var id: Int { zone.rawValue }

    var rangeLabel: String {
      switch (lowerBPM, upperBPM) {
      case (nil, let upper?):
        return "under \(upper + 1)"
      case (let lower?, nil):
        return "over \(lower - 1)"
      case (let lower?, let upper?):
        return "\(lower)–\(upper)"
      default:
        return "—"
      }
    }

    var durationLabel: String {
      let total = max(0, Int(duration.rounded()))
      let m = total / 60
      let s = total % 60
      return String(format: "%02d:%02d", m, s)
    }
  }

  struct Sample: Equatable {
    var date: Date
    var bpm: Double
  }

  var averageBPM: Double
  var rows: [Row]
  /// Every reading in the workout, oldest first.
  var samples: [Sample]
  /// Where zones 1 through 4 end, in BPM. Zone 5 has no top.
  var limits: [Double]

  func zone(for bpm: Double) -> HeartRateZone {
    HeartRateZone(rawValue: limits.prefix(while: { bpm >= $0 }).count + 1) ?? .five
  }

  var maxDuration: TimeInterval {
    rows.map(\.duration).max() ?? 0
  }
}

extension Color {
    static let brand = Color(red: 40/255, green: 81/255, blue: 247/255)
    static let routineGreen = Color(red: 0/255, green: 215/255, blue: 136/255)   // #00D788
    static let brandYellow = Color(red: 245/255, green: 197/255, blue: 24/255)   // #F5C518
    static let characterPurple = Color(red: 122/255, green: 60/255, blue: 255/255)
    static let characterOrange = Color(red: 255/255, green: 122/255, blue: 20/255)
}

extension ShapeStyle where Self == Color {
    static var brand: Color { Color.brand }
    static var routineGreen: Color { Color.routineGreen }
    static var brandYellow: Color { Color.brandYellow }
    static var characterPurple: Color { Color.characterPurple }
    static var characterOrange: Color { Color.characterOrange }
}

/// Default rest kicker, plus shuffled Easter eggs every 2–3 rests.
/// Shared with the Live Activity so Lock Screen copy matches the session sheet.
enum RestTimerCopy {
  static let plain = "RESTING"
  static let eggs = [
    "TEXT YOUR PARENTS FOR",
    "MISS BEING ASLEEP FOR",
    "BREATHE LIKE CRAZY FOR",
    "DO NOTHING FOR",
    "IGNORE YOUR PHONE FOR",
    "PRETEND TO STRETCH FOR",
    "REGRET LEG DAY FOR",
    "PRETEND YOU'RE FINE FOR",
    "NEGOTIATE WITH YOUR LUNGS FOR",
    "BE A COUCH POTATO FOR",
    "RECONSIDER EVERYTHING FOR",
    "TEXT YOUR PARENTS FOR",
    "LIE TO YOURSELF FOR",
    "THINK ABOUT DINNER OPTIONS FOR",
    "PRETEND THAT DIDN’T HURT FOR",
  ]

  static func egg(avoiding last: String?) -> String {
    let pool = eggs.filter { $0 != last }
    return (pool.isEmpty ? eggs : pool).randomElement() ?? plain
  }
}

extension HeartRateZone {
  var shortLabel: String { "Z\(rawValue)" }
  var title: String { "Zone \(rawValue)" }
  var restColor: Color {
    switch self {
    case .one: return .brand
    case .two: return Color(red: 0.20, green: 0.84, blue: 0.78)
    case .three: return Color(red: 0.68, green: 0.96, blue: 0.05)
    case .four: return Color(red: 1.00, green: 0.46, blue: 0.08)
    case .five: return Color(red: 0.98, green: 0.04, blue: 0.36)
    }
  }

  var usesDarkForeground: Bool {
    switch self {
    case .one, .five: return false
    case .two, .three, .four: return true
    }
  }

  var badgeColor: Color { restColor }
  var badgeForeground: Color { usesDarkForeground ? .black : .white }

  /// Ink on a white fill (Log Set, GO LIFT). Lime/teal fail on white.
  var onWhiteFill: Color { .black }

  /// Number on a white completed-set square: zone color when it reads on white,
  /// otherwise black (turquoise / lime).
  var markOnWhite: Color {
    Self.contrastOnWhite(restRGB) >= 2.5 ? restColor : .black
  }

  private var restRGB: (Double, Double, Double) {
    switch self {
    case .one: return (40 / 255, 81 / 255, 247 / 255)
    case .two: return (0.20, 0.84, 0.78)
    case .three: return (0.68, 0.96, 0.05)
    case .four: return (1.00, 0.46, 0.08)
    case .five: return (0.98, 0.04, 0.36)
    }
  }

  private static func contrastOnWhite(_ rgb: (Double, Double, Double)) -> Double {
    let L = relativeLuminance(rgb.0, rgb.1, rgb.2)
    return 1.05 / (L + 0.05)
  }

  private static func relativeLuminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
    func linear(_ c: Double) -> Double {
      c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
  }
}

extension Font {
    /// SF Pro Rounded at a fixed point size. Use for glyphs inside a fixed box
    /// (set squares, week marks). App copy should use `qsFont` / `qsNumberFont`.
    static func qsNumber(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

#if os(iOS)
    /// Same point size at default Dynamic Type; scales with the user's setting.
    static func qsScaled(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo style: TextStyle? = nil
    ) -> Font {
        let textStyle = style ?? .qsRelative(for: size)
        let base = UIFont.systemFont(ofSize: size, weight: weight.qsUIFontWeight)
        let designed: UIFont
        if let descriptor = base.fontDescriptor.withDesign(design.qsUIFontDesign) {
            designed = UIFont(descriptor: descriptor, size: size)
        } else {
            designed = base
        }
        return Font(UIFontMetrics(forTextStyle: textStyle.qsUIKitStyle).scaledFont(for: designed))
    }
#endif
}

extension Font.TextStyle {
    static func qsRelative(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case 34...: return .largeTitle
        case 28..<34: return .title
        case 22..<28: return .title2
        case 20..<22: return .title3
        case 16..<20: return .headline
        case 14..<16: return .subheadline
        case 12..<14: return .footnote
        case 10..<12: return .caption
        default: return .caption2
        }
    }
}

private struct QSScaledFontModifier: ViewModifier {
    var weight: Font.Weight
    var design: Font.Design
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo: Font.TextStyle) {
        self.weight = weight
        self.design = design
        _size = ScaledMetric(wrappedValue: size, relativeTo: relativeTo)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    /// Same point size at default Dynamic Type; grows and hugs with the user's setting.
    func qsFont(
        _ size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo style: Font.TextStyle? = nil
    ) -> some View {
        modifier(
            QSScaledFontModifier(
                size: size,
                weight: weight,
                design: design,
                relativeTo: style ?? .qsRelative(for: size)
            )
        )
    }

    func qsNumberFont(
        _ size: CGFloat,
        weight: Font.Weight = .bold,
        relativeTo style: Font.TextStyle? = nil
    ) -> some View {
        qsFont(size, weight: weight, design: .rounded, relativeTo: style)
    }
}

#if os(iOS)
private extension Font.Weight {
    var qsUIFontWeight: UIFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}

private extension Font.Design {
    var qsUIFontDesign: UIFontDescriptor.SystemDesign {
        switch self {
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        default: return .default
        }
    }
}

private extension Font.TextStyle {
    var qsUIKitStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .body: return .body
        case .callout: return .callout
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        default: return .body
        }
    }
}
#endif

/// 3D set square from the iPhone session — shared with Watch.
struct SessionSetMark: View {
  enum Phase {
    case upcoming, active, done
  }

  var phase: Phase
  var number: Int
  var size: CGFloat = 48
  var fill: Color = Color(red: 0, green: 1, blue: 161 / 255)
  /// Keeps the number readable in a small square.
  var minimumGlyphSize: CGFloat = 0

  private var inner: CGFloat { size * 44 / 56 }
  private var shadowOffset: CGFloat { size * 7 / 56 }
  private var outerRadius: CGFloat { size * 15 / 56 }
  private var innerRadius: CGFloat { size * 10 / 56 }
  private var glyphSize: CGFloat { max(size * 24 / 56, minimumGlyphSize) }

  var body: some View {
    let filled = phase != .upcoming
    return ZStack {
      RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        .fill(Color(white: 0.73))
        .frame(width: size, height: size)
        .offset(y: shadowOffset)

      RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        .fill(.white)
        .frame(width: size, height: size)

      RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
        .fill(filled ? fill : Color(white: 0.13))
        .frame(width: inner, height: inner)

      if phase == .done {
        Image(systemName: "checkmark")
          .font(.qsNumber(glyphSize, weight: .bold))
          .foregroundStyle(.black)
      } else {
        Text("\(number)")
          .font(.qsNumber(glyphSize, weight: .bold))
          .foregroundStyle(filled ? .black : .white)
      }
    }
    .frame(width: size, height: size, alignment: .top)
    .padding(.bottom, shadowOffset)
  }
}

/// Heart that beats at the given BPM. Holds still with Reduce Motion and on a
/// dimmed Always On display.
struct BeatingHeart: View {
  var bpm: Double?
  var size: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isLuminanceReduced) private var isLuminanceReduced
  @State private var isBeating = false

  /// Seconds per beat, in steps of 10 BPM so a new sample rarely restarts the loop.
  private var interval: Double? {
    guard !reduceMotion, !isLuminanceReduced, let bpm, bpm.isFinite, bpm >= 30 else { return nil }
    return 60 / (min(bpm, 220) / 10).rounded() / 10
  }

  var body: some View {
    Image(systemName: "heart.fill")
      .font(.system(size: size, weight: .black))
      .scaleEffect(isBeating ? 1.18 : 1)
      .accessibilityHidden(true)
      .task(id: interval) {
        isBeating = false
        guard let interval else { return }
        while !Task.isCancelled {
          withAnimation(.easeOut(duration: 0.12)) { isBeating = true }
          try? await Task.sleep(for: .seconds(0.12))
          withAnimation(.easeIn(duration: 0.18)) { isBeating = false }
          try? await Task.sleep(for: .seconds(interval - 0.12))
        }
      }
  }
}

struct SessionSetCircles: View {
  var count: Int
  var completed: Int
  var isResting: Bool = false
  var size: CGFloat = 48
  var showsLabel: Bool = true
  /// When false, circles pack leading (Live Activity lock screen).
  var centersHorizontally: Bool = true
  /// Live Activity / widgets: plain marks only (interactive Buttons can blank the activity).
  var interactive: Bool = true
  var onSelect: (Int) -> Void = { _ in }

  var body: some View {
    VStack(alignment: centersHorizontally ? .center : .leading, spacing: size < 36 ? 4 : 8) {
      if showsLabel {
        Text("SETS")
          .qsFont(13, weight: .bold)
          .tracking(1.4)
          .foregroundStyle(.white.opacity(0.72))
          .fixedSize(horizontal: false, vertical: true)
      }

      HStack {
        if centersHorizontally { Spacer(minLength: 0) }
        HStack(spacing: size * 12 / 56) {
          ForEach(0..<max(count, 1), id: \.self) { index in
            let mark = SessionSetMark(phase: phase(for: index), number: index + 1, size: size)
              .accessibilityLabel(accessibilityLabel(for: index))
            if interactive {
              Button {
                onSelect(index)
              } label: {
                mark
              }
              .buttonStyle(.plain)
            } else {
              mark
            }
          }
        }
        Spacer(minLength: 0)
      }
    }
  }

  private func phase(for index: Int) -> SessionSetMark.Phase {
    if index < completed {
      if isResting, index == completed - 1 { return .active }
      return .done
    }
    return .upcoming
  }

  private func accessibilityLabel(for index: Int) -> String {
    switch phase(for: index) {
    case .done: return "Set \(index + 1), completed"
    case .active: return "Set \(index + 1), current"
    case .upcoming: return "Set \(index + 1)"
    }
  }
}

extension View {
    /// Apple large title that collapses into the nav bar on scroll.
    /// White title on black chrome so `.tint(.brand)` doesn't turn it blue.
    func qsLargeTitle() -> some View {
        modifier(QSLargeTitleModifier())
    }
}

private struct QSLargeTitleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .navigationBarTitleDisplayMode(.large)
            .toolbarTitleDisplayMode(.large)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .contentMargins(.top, 32, for: .scrollContent)
        #else
        content
            .navigationBarTitleDisplayMode(.large)
            .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }
}
