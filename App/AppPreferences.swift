import Foundation
import SwiftUI

enum MeasurementSystem: String, CaseIterable, Identifiable {
  case metric
  case imperial

  var id: String { rawValue }

  var title: String {
    switch self {
    case .metric: return "Metric"
    case .imperial: return "Imperial"
    }
  }

  var subtitle: String {
    switch self {
    case .metric: return "Kilograms (kg)"
    case .imperial: return "Pounds (lb)"
    }
  }

  var weightLabel: String {
    switch self {
    case .metric: return "KGS"
    case .imperial: return "LBS"
    }
  }
}

/// User preferences persisted in UserDefaults / `@AppStorage`.
enum AppPreferenceKey {
  static let measurementSystem = "qs.measurementSystem"
  static let soundEnabled = "qs.soundEnabled"
  static let hapticsEnabled = "qs.hapticsEnabled"
  static let restNotificationsEnabled = "qs.restNotificationsEnabled"
  static let onboardingCompleted = "qs.onboardingCompleted"
  static let characterName = "qs.characterName"
  static let characterCatchphrase = "qs.characterCatchphrase"
  static let characterCategory = "qs.characterCategory"
}

enum CharacterDefaults {
  static let name = "BENSINHO"
  static let catchphrase = "VOCÊ QUER ISSO AQUI?"
  static let category = "FIGHTER"
  /// Monthly sets that fill the History bar / unlock the next stage.
  static let monthlySetGoal = 375
}

enum WeightFormatting {
  private static let kgToLb = 2.2046226218

  static func displayValue(kg: Double, system: MeasurementSystem) -> Double {
    switch system {
    case .metric: return kg
    case .imperial: return kg * kgToLb
    }
  }

  static func kgValue(display: Double, system: MeasurementSystem) -> Double {
    switch system {
    case .metric: return display
    case .imperial: return display / kgToLb
    }
  }

  static func displayText(kg: Double, system: MeasurementSystem) -> String {
    let value = displayValue(kg: kg, system: system)
    return value.truncatingRemainder(dividingBy: 1) == 0
      ? String(Int(value.rounded()))
      : String(format: "%.1f", value)
  }

  static func step(system: MeasurementSystem) -> Double {
    switch system {
    case .metric: return 2.5
    case .imperial: return 5
    }
  }
}
