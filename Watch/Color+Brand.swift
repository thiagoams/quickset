//
//  Color+Brand.swift
//  QuickSet Watch
//
//  Created by Thiago A.M.S. on 15/05/2026.
//

import Foundation
import SwiftUI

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
