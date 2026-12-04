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

}

// MARK: - Image Symbols -

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension DeveloperToolsSupport.ImageResource {

    /// The "HomeSpeechTail" asset catalog image resource.
    static let homeSpeechTail = DeveloperToolsSupport.ImageResource(name: "HomeSpeechTail", bundle: resourceBundle)

    /// The "HomeWordmark" asset catalog image resource.
    static let homeWordmark = DeveloperToolsSupport.ImageResource(name: "HomeWordmark", bundle: resourceBundle)

    /// The "SessionRingBackground" asset catalog image resource.
    static let sessionRingBackground = DeveloperToolsSupport.ImageResource(name: "SessionRingBackground", bundle: resourceBundle)

    /// The "WorkoutSceneAmsterdam" asset catalog image resource.
    static let workoutSceneAmsterdam = DeveloperToolsSupport.ImageResource(name: "WorkoutSceneAmsterdam", bundle: resourceBundle)

    /// The "WorkoutSceneThailand" asset catalog image resource.
    static let workoutSceneThailand = DeveloperToolsSupport.ImageResource(name: "WorkoutSceneThailand", bundle: resourceBundle)

}

