import Foundation
import SwiftUI

/// Public workout screen. BENSOLETA is the default for anyone who has not picked one.
enum WorkoutSessionStyle: String, CaseIterable, Identifiable {
  case cards
  case classic
  case bensoleta

  var id: String { rawValue }

  var title: String {
    switch self {
    case .cards: return "Cards"
    case .classic: return "Classic"
    case .bensoleta: return "BENSOLETA"
    }
  }

  var subtitle: String {
    switch self {
    case .cards: return "Rounded scene, with Log Set inside each exercise."
    case .classic: return "Larger character, swipe sideways between exercises."
    case .bensoleta: return "Full scene on top, one exercise at a time, set by set."
    }
  }
}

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
  /// Line the home character says right after onboarding. Empty once it's been resolved.
  static let onboardingSpeech = "qs.onboardingSpeech"
  /// Routine count when that line was set. The setup line clears only after a new routine is added.
  static let onboardingSpeechRoutineCount = "qs.onboardingSpeechRoutineCount"
  static let characterEnabled = "qs.characterEnabled"
  static let characterName = "qs.characterName"
  static let characterCatchphrase = "qs.characterCatchphrase"
  static let characterCategory = "qs.characterCategory"
  /// Latest iPhone history count for the current calendar week, mirrored to Watch.
  static let weeklySessionCount = "qs.weeklySessionCount"
  /// 0 = automatic (routine sets × 12 sessions). Any other value is a manual override.
  static let characterMonthlySetGoal = "qs.characterMonthlySetGoal"
  /// Highest `EvolutionStage` earned so far.
  static let evolutionStage = "qs.evolutionStage"
  /// Highest `EvolutionStage` whose evolution scene was watched.
  static let evolutionSeen = "qs.evolutionSeen"
  /// DEBUG only. Shows this stage instead of the earned one. Missing means off.
  static let debugEvolutionStage = "qs.debug.evolutionStage"
  /// iCloud backup/sync for routines, history, and character. Default on.
  static let iCloudSyncEnabled = "qs.iCloudSyncEnabled"
  /// User tapped Continue on the Health sheet, so the system prompt was shown.
  static let healthPrepromptAnswered = "qs.healthPrepromptAnswered"
  /// User closed the first Home Health sheet without connecting.
  static let healthHomePromptDismissed = "qs.healthHomePromptDismissed"
  /// Log Set starts a rest that ends when the heart is back in zone 1. Off keeps the countdown.
  static let intelligentRestEnabled = "qs.intelligentRestEnabled"
  /// Cards (Butaumzinho) or Classic (pager). Missing value means Cards.
  static let workoutSessionStyle = "qs.workoutSessionStyle"
  /// A number was changed by hand on this device, so the hint about it is over.
  static let numberHintLearned = "qs.numberHintLearned"
  /// Workouts that showed that hint.
  static let numberHintWorkouts = "qs.numberHintWorkouts"
}

enum CharacterDefaults {
  static let name = "BENSINHO"
  static let catchphrase = "VOCÊ QUER ISSO AQUI?"
  static let category = "FIGHTER"
  static let expectedSessionsPerMonth = 12
  /// Fallback when there is no routine yet.
  static let monthlySetGoal = 375

  static func suggestedMonthlySetGoal(setsPerSession: Int) -> Int {
    let sets = max(0, setsPerSession)
    guard sets > 0 else { return monthlySetGoal }
    return sets * expectedSessionsPerMonth
  }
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

  /// One step in the lifter's unit, in kg.
  static var savedStepKg: Double {
    let raw = UserDefaults.standard.string(forKey: AppPreferenceKey.measurementSystem) ?? ""
    let system = MeasurementSystem(rawValue: raw) ?? .metric
    return kgValue(display: step(system: system), system: system)
  }
}
