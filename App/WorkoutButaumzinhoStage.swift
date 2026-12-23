import SwiftUI

/// Shipping workout stage: rounded scene, character stepping out of the frame.
/// Tweak these in the Xcode canvas preview at the bottom of this file.
enum WorkoutButaumzinhoChrome {
  /// Background image height. Lower this to shrink the scene.
  static let sceneHeight: CGFloat = 200
  static let sceneRadius: CGFloat = 32
  /// Side padding of the background. Raise this to pull the scene in from the edges.
  static let sceneInset: CGFloat = 24
  /// Extra space above the background, under the stats row.
  static let sceneTopPadding: CGFloat = 12
  /// 1 keeps the current character size. 0.9 makes the character 10% smaller.
  static let characterScale: CGFloat = 1

  /// Home GIF: canvas 800, opaque drawing 744, 56 px pad at the bottom.
  static let homeCanvas: CGFloat = 800
  static let homeDrawn: CGFloat = 744
  static let homeBottomPad: CGFloat = 56

  static func band(viewport: CGFloat) -> CGFloat {
    min(sceneHeight, viewport * 0.30 * sceneHeight / 200)
  }

  /// The drawn foot still drops below the scene; the reserved strip grows with it.
  static func overshoot(bandHeight: CGFloat) -> CGFloat {
    24 * bandHeight / 200
  }

  static func stageHeight(viewport: CGFloat) -> CGFloat {
    let band = band(viewport: viewport)
    return sceneTopPadding + band + overshoot(bandHeight: band)
  }

  static func bandHeight(stageHeight: CGFloat) -> CGFloat {
    let usable = max(0, stageHeight - sceneTopPadding)
    return max(0, usable / (1 + 24 / 200))
  }

  /// GIF frame tall enough for the standing drawing to match the scene height.
  static func characterFrame(bandHeight: CGFloat) -> CGFloat {
    let drawn = bandHeight * homeDrawn / homeCanvas
    guard drawn > 0 else { return bandHeight }
    return bandHeight * bandHeight / drawn
  }

  /// Drop the frame until the drawn foot sits below the scene, scaled from the 20 pt spec.
  static func characterDrop(bandHeight: CGFloat) -> CGFloat {
    let frame = characterFrame(bandHeight: bandHeight)
    return 20 * (bandHeight / 200) + frame * homeBottomPad / homeCanvas
  }
}

/// Inputs the stage needs, shared with the developer layout lab.
struct WorkoutStageLabModel {
  var scene: String
  var character: String?
  var restStartedAt: Date?
  var restTimerActive: Bool
  var restPose: String
  var speechToken: Int
  var speechText: String
  var hp: CGFloat
  /// Set once the session is running; the versus screen counts up from here.
  var startedAt: Date? = nil
}

/// Scene and character for the default workout, and for Fora a Fora in the lab.
struct WorkoutButaumzinhoStage: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat
    
  /// Fora a Fora keeps the edge-to-edge scene. The shipping stage rounds it.
  var roundedScene = true

  private var sceneInset: CGFloat { roundedScene ? WorkoutButaumzinhoChrome.sceneInset : 0 }
  private var sceneWidth: CGFloat { max(0, width - sceneInset * 2) }
  private var sceneRadius: CGFloat { roundedScene ? WorkoutButaumzinhoChrome.sceneRadius : 0 }
  private var bandHeight: CGFloat {
    roundedScene
      ? WorkoutButaumzinhoChrome.bandHeight(stageHeight: height)
      : max(0, height - 24)
  }

  var body: some View {
    ZStack(alignment: .top) {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: sceneWidth, height: bandHeight)
        .clipShape(.rect(cornerRadius: sceneRadius))
        .allowsHitTesting(false)

      SessionCharacterStage(
        characterAsset: model.character,
        restStartedAt: model.restStartedAt,
        restTimerActive: model.restTimerActive,
        restPose: model.restPose,
        speechToken: model.speechToken,
        speechText: model.speechText,
        hp: model.hp,
        height: bandHeight,
        compactHP: true,
        showsHPBar: false,
        characterScale: (bandHeight > 0
          ? WorkoutButaumzinhoChrome.characterFrame(bandHeight: bandHeight) / bandHeight
          : 1) * WorkoutButaumzinhoChrome.characterScale,
        characterDrop: WorkoutButaumzinhoChrome.characterDrop(bandHeight: bandHeight),
        matchesAssetAspect: true
      )
        
      .frame(width: width, height: bandHeight)
    }
    // Extra strip stays under the scene, where the foot leaves the frame.
    .padding(.top, roundedScene ? WorkoutButaumzinhoChrome.sceneTopPadding : 0)
    .frame(width: width, height: height, alignment: .top)
  }
}

#Preview("Personagem + cenário") {
  let width: CGFloat = 402
  let height = WorkoutButaumzinhoChrome.stageHeight(viewport: 874)
  WorkoutButaumzinhoStage(
    model: WorkoutStageLabModel(
      scene: CharacterArt.stageBackground,
      character: CharacterArt.home,
      restStartedAt: nil,
      restTimerActive: false,
      restPose: CharacterArt.rest,
      speechToken: 0,
      speechText: CharacterSpeechLine.start,
      hp: 0.62
    ),
    width: width,
    height: height
  )
  .frame(width: width, height: height)
  .padding(.vertical, 24)
  .frame(maxWidth: .infinity, maxHeight: .infinity)
  .background(FocusedWorkoutChrome.sessionBackground)
  .preferredColorScheme(.dark)
}
