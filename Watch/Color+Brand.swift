//
//  Color+Brand.swift
//  QuickSet Watch
//
//  Created by Thiago A.M.S. on 15/05/2026.
//

import Foundation
import SwiftUI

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
        return "<\(upper)BPM"
      case (let lower?, nil):
        return "\(lower)+BPM"
      case (let lower?, let upper?):
        return "\(lower)–\(upper)BPM"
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

  var averageBPM: Double
  var rows: [Row]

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

extension HeartRateZone {
  var shortLabel: String { "Z\(rawValue)" }
  var title: String { "Zone \(rawValue)" }
  var restColor: Color {
    switch self {
    case .one: return Color(red: 0.20, green: 0.65, blue: 0.96)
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
    case .one: return (0.20, 0.65, 0.96)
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
    /// SF Pro Rounded — default Bold for numeric UI (reps, kg, sets, timers, BPM…).
    static func qsNumber(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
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
            .scrollEdgeEffectStyle(.soft, for: .top)
            .contentMargins(.top, 32, for: .scrollContent)
        #else
        content
            .navigationBarTitleDisplayMode(.large)
            .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }
}
