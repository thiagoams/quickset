import Foundation
#if canImport(DeveloperToolsSupport)
import DeveloperToolsSupport
#endif

#if SWIFT_PACKAGE
private let resourceBundle = Foundation.Bundle.module
#else
private class ResourceBundleClass {}
private let resourceBundle = Foundation.Bundle(for: ResourceBundleClass.self)
#endif

// MARK: - Color Symbols -

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension DeveloperToolsSupport.ColorResource {

    /// The "AccentColor" asset catalog color resource.
    static let accent = DeveloperToolsSupport.ColorResource(name: "AccentColor", bundle: resourceBundle)

    /// The "BrandBlue" asset catalog color resource.
    static let brandBlue = DeveloperToolsSupport.ColorResource(name: "BrandBlue", bundle: resourceBundle)

    /// The "LaunchBackground" asset catalog color resource.
    static let launchBackground = DeveloperToolsSupport.ColorResource(name: "LaunchBackground", bundle: resourceBundle)

}

// MARK: - Image Symbols -

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension DeveloperToolsSupport.ImageResource {

    /// The "BestForWatch" asset catalog image resource.
    static let bestForWatch = DeveloperToolsSupport.ImageResource(name: "BestForWatch", bundle: resourceBundle)

    /// The "CassetteTape" asset catalog image resource.
    static let cassetteTape = DeveloperToolsSupport.ImageResource(name: "CassetteTape", bundle: resourceBundle)

    /// The "HistoryRoom" asset catalog image resource.
    static let historyRoom = DeveloperToolsSupport.ImageResource(name: "HistoryRoom", bundle: resourceBundle)

    /// The "HistorySocks" asset catalog image resource.
    static let historySocks = DeveloperToolsSupport.ImageResource(name: "HistorySocks", bundle: resourceBundle)

    /// The "HistorySweat" asset catalog image resource.
    static let historySweat = DeveloperToolsSupport.ImageResource(name: "HistorySweat", bundle: resourceBundle)

    /// The "HomeRoutineBanner" asset catalog image resource.
    static let homeRoutineBanner = DeveloperToolsSupport.ImageResource(name: "HomeRoutineBanner", bundle: resourceBundle)

    /// The "HomeSpeechTail" asset catalog image resource.
    static let homeSpeechTail = DeveloperToolsSupport.ImageResource(name: "HomeSpeechTail", bundle: resourceBundle)

    /// The "HomeWordmark" asset catalog image resource.
    static let homeWordmark = DeveloperToolsSupport.ImageResource(name: "HomeWordmark", bundle: resourceBundle)

    /// The "MakerIllustration" asset catalog image resource.
    static let makerIllustration = DeveloperToolsSupport.ImageResource(name: "MakerIllustration", bundle: resourceBundle)

    /// The "OnboardingBench" asset catalog image resource.
    static let onboardingBench = DeveloperToolsSupport.ImageResource(name: "OnboardingBench", bundle: resourceBundle)

    /// The "SessionRingBackground" asset catalog image resource.
    static let sessionRingBackground = DeveloperToolsSupport.ImageResource(name: "SessionRingBackground", bundle: resourceBundle)

    /// The "ShareAppIcon" asset catalog image resource.
    static let shareAppIcon = DeveloperToolsSupport.ImageResource(name: "ShareAppIcon", bundle: resourceBundle)

    /// The "ShareCharacter" asset catalog image resource.
    static let shareCharacter = DeveloperToolsSupport.ImageResource(name: "ShareCharacter", bundle: resourceBundle)

    /// The "TubeSocksPair" asset catalog image resource.
    static let tubeSocksPair = DeveloperToolsSupport.ImageResource(name: "TubeSocksPair", bundle: resourceBundle)

    /// The "TubeSweatDrop" asset catalog image resource.
    static let tubeSweatDrop = DeveloperToolsSupport.ImageResource(name: "TubeSweatDrop", bundle: resourceBundle)

    /// The "WorkoutSceneAmsterdam" asset catalog image resource.
    static let workoutSceneAmsterdam = DeveloperToolsSupport.ImageResource(name: "WorkoutSceneAmsterdam", bundle: resourceBundle)

    /// The "WorkoutSceneThailand" asset catalog image resource.
    static let workoutSceneThailand = DeveloperToolsSupport.ImageResource(name: "WorkoutSceneThailand", bundle: resourceBundle)

}

