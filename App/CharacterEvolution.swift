import Foundation
import ImageIO

/// How far the character has grown. The raw value is saved and sent to the Watch, so don't renumber.
enum EvolutionStage: Int, CaseIterable, Identifiable {
  case chicken, ham, beef, freak

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .chicken: return "CHICKEN"
    case .ham: return "HAM"
    case .beef: return "BEEF"
    case .freak: return "FREAK"
    }
  }

  /// Lifetime workouts that earn this stage.
  var workoutsNeeded: Int {
    switch self {
    case .chicken: return 0
    case .ham: return 10
    case .beef: return 50
    case .freak: return 100
    }
  }

  /// Under the stage name when the character gets there.
  var evolvedLine: String {
    switch self {
    case .chicken: return "Everybody starts somewhere."
    case .ham: return "First visible muscle. Already unbearable."
    case .beef: return "The neck is gone. Nobody misses it."
    case .freak: return "Doors are a problem now."
    }
  }

  var next: EvolutionStage? { EvolutionStage(rawValue: rawValue + 1) }

  static func earned(by workouts: Int) -> EvolutionStage {
    allCases.last { workouts >= $0.workoutsNeeded } ?? .chicken
  }

  // MARK: Saved stage

  static var current: EvolutionStage {
#if DEBUG
    if let forced = debugOverride { return forced }
#endif
    return saved(AppPreferenceKey.evolutionStage)
  }

  private static func saved(_ key: String) -> EvolutionStage {
    EvolutionStage(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .chicken
  }

  /// Only goes up. Deleting a workout never takes an earned stage back.
  static func record(lifetimeWorkouts: Int) {
    let earned = earned(by: lifetimeWorkouts)
    guard earned.rawValue > UserDefaults.standard.integer(forKey: AppPreferenceKey.evolutionStage) else { return }
    UserDefaults.standard.set(earned.rawValue, forKey: AppPreferenceKey.evolutionStage)
  }

  // MARK: Evolution scene

  struct Change {
    var from: EvolutionStage
    var to: EvolutionStage
  }

  /// The scene still to be played. A stage without art keeps waiting, so its scene
  /// plays on the first launch after the drawing ships.
  static var unseen: Change? {
    let from = saved(AppPreferenceKey.evolutionSeen)
    let to = saved(AppPreferenceKey.evolutionStage).drawn
    return to.rawValue > from.rawValue ? Change(from: from, to: to) : nil
  }

  static func markSeen(_ stage: EvolutionStage) {
    UserDefaults.standard.set(stage.rawValue, forKey: AppPreferenceKey.evolutionSeen)
  }

#if DEBUG
  /// Stage picked in Settings > Developer, to look at new art without lifting for it.
  static var debugOverride: EvolutionStage? {
    guard let raw = UserDefaults.standard.object(forKey: AppPreferenceKey.debugEvolutionStage) as? Int else { return nil }
    return EvolutionStage(rawValue: raw)
  }
#endif

  // MARK: Art

  /// Where this stage's drawing for a pose lives. A stage with no Home drawing yet uses
  /// the one before it, and a missing pose uses that stage's Home.
  var homeAsset: String {
    drawn == .chicken ? "CharacterHome" : "\(drawn.filePrefix)Home"
  }

  var restingAsset: String {
    drawn == .chicken ? "CharacterResting1" : drawn.asset("Resting") ?? homeAsset
  }

  /// Log-set poses, taking turns. `HamLift.gif` is enough; `HamLift2.gif` and `HamLift3.gif` join if they exist.
  var liftAssets: [String] {
    guard drawn != .chicken else { return ["CharacterRest", "CharacterRest2", "CharacterRest3"] }
    let lifts = ["Lift", "Lift2", "Lift3"].compactMap(drawn.asset)
    return lifts.isEmpty ? [homeAsset] : lifts
  }

  var isDrawn: Bool { self == .chicken || asset("Home") != nil }

  /// This stage, or the closest one below it that has art.
  var drawn: EvolutionStage {
    Self.allCases.last { $0.rawValue <= rawValue && $0.isDrawn } ?? .chicken
  }

  /// "Ham", as in `HamHome.gif`.
  private var filePrefix: String { title.capitalized }

  private func asset(_ pose: String) -> String? {
    let name = filePrefix + pose
    return EvolutionArt.contains(name) ? name : nil
  }
}

/// GIFs in `CharacterArt/Evolution`. The folder is bundled whole, so a new file needs no project change.
enum EvolutionArt {
  private struct File {
    var url: URL
    /// Canvas width over height.
    var aspect: CGFloat
  }

  static func contains(_ name: String) -> Bool { files[name.lowercased()] != nil }
  static func url(named name: String) -> URL? { files[name.lowercased()]?.url }
  static func aspect(named name: String) -> CGFloat? { files[name.lowercased()]?.aspect }

  /// Keyed in lowercase, so "hamHome.GIF" is found too.
  private static let files: [String: File] = {
    let urls = ["gif", "GIF"].flatMap {
      Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: "Evolution") ?? []
    }
    var found: [String: File] = [:]
    for url in urls {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = info[kCGImagePropertyPixelWidth] as? CGFloat,
            let height = info[kCGImagePropertyPixelHeight] as? CGFloat,
            height > 0
      else { continue }
      found[url.deletingPathExtension().lastPathComponent.lowercased()] = File(url: url, aspect: width / height)
    }
    return found
  }()
}
