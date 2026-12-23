import SwiftUI

// Developer-only playground for the in-workout character stage.
//
// The shipping workout uses Butaumzinho. This file stays DEBUG so the other
// stage experiments can still be picked without changing the default screen.

#if DEBUG
enum WorkoutStageLayout: String, CaseIterable, Identifiable {
  case current
  case cinema
  case sticker
  case medallion
  case orbit
  case blueprint
  case coverStory
  case streetFight
  case mad
  case foilCard
  case foraFora
  case butaumzinhoManeiro
  case chapadoles

  var id: String { rawValue }

  var usesInlineExerciseActions: Bool { self == .butaumzinhoManeiro }
  var usesForaForaCards: Bool { self == .foraFora || usesInlineExerciseActions }

  var title: String {
    switch self {
    case .current: return "Current"
    case .cinema: return "Cinema"
    case .sticker: return "Sticker"
    case .medallion: return "Medallion"
    case .orbit: return "Orbit"
    case .blueprint: return "Blueprint"
    case .coverStory: return "Cover Story"
    case .streetFight: return "Street Fight"
    case .mad: return "MAD"
    case .foilCard: return "Foil Card"
    case .foraFora: return "Fora a Fora"
    case .butaumzinhoManeiro: return "BUTAUMZINHO MANEIRO"
    case .chapadoles: return "Chapadoles"
    }
  }

  var blurb: String {
    switch self {
    case .current: return "The previous shipping screen, with the dock and rest sheet."
    case .cinema: return "Scene bleeds edge to edge, character big and centred under a soft spot."
    case .sticker: return "Character pops out of the rounded card, tilted, with a drop shadow."
    case .medallion: return "Round portrait over a blurred scene, HP wrapping it as an arc."
    case .orbit: return "A living energy field traces around the character in a layered orbit."
    case .blueprint: return "A precise training instrument, drawn over a quiet technical grid."
    case .coverStory: return "An editorial training cover with oversized type and a hero portrait."
    case .streetFight: return "A versus screen: two health bars, a round clock and a super meter."
    case .mad: return "Cheap newsprint, halftone dots and goo running off the panel."
    case .foilCard: return "A trading card on a dark table, tilting while the foil sweeps across it."
    case .foraFora: return "The scene runs edge to edge and the character steps out of the frame."
    case .butaumzinhoManeiro: return "The shipping workout: rounded scene, Log Set and rest inside each exercise card."
    case .chapadoles: return "Flat colour panel inside a white rule. The head breaks out the top, the legs are cut at the bottom."
    }
  }

  /// Layouts that need a taller stage than the shipping one. The session header
  /// reserves this space, so the exercise list is pushed down instead of covered.
  /// `nil` keeps the shipping height.
  func labStageHeight(width: CGFloat, viewport: CGFloat) -> CGFloat? {
    switch self {
    case .mad: return min(width * 1.00, viewport * 0.50)
    case .foilCard: return min(width * 1.10, viewport * 0.50)
    case .foraFora:
      return Self.foraForaBand(width: width, viewport: viewport) + Self.foraForaOvershoot(width: width)
    case .butaumzinhoManeiro:
      let band = Self.butaumzinhoBand(width: width, viewport: viewport)
      return band + Self.butaumzinhoOvershoot(bandHeight: band)
    case .chapadoles:
      return Self.chapadolesHeadroom(width: width)
        + Self.chapadolesRule(width: width) * 2
        + Self.chapadolesGap(width: width) * 2
        + Self.chapadolesScene(width: width, viewport: viewport)
    default: return nil
    }
  }

  /// The scene runs under the side padding the shipping stage keeps.
  var labBleedsHorizontally: Bool { usesForaForaCards || self == .chapadoles }

  /// Altura do palco que precisa ser opaca, para a lista não aparecer atrás do
  /// header. `nil` deixa a decisão com o header. O Fora a Fora libera a faixa
  /// onde as pernas saem do quadro: ali só o personagem cobre a lista.
  func labOpaqueHeight(width: CGFloat, height: CGFloat) -> CGFloat? {
    switch self {
    case .foraFora:
      return max(0, height - Self.foraForaOvershoot(width: width))
    case .butaumzinhoManeiro:
      return Self.butaumzinhoBandHeight(stageHeight: height)
    case .chapadoles:
      return height
    default:
      return nil
    }
  }

  /// 200pt de cena, como na spec. O teto evita engolir a tela em viewports baixos.
  static func foraForaBand(width: CGFloat, viewport: CGFloat) -> CGFloat {
    min(200, viewport * 0.30)
  }

  /// Faixa entre a base da cena e o bloco do exercício: o pé desenhado desce 20pt.
  static func foraForaOvershoot(width: CGFloat) -> CGFloat { 24 }

  static func butaumzinhoBand(width: CGFloat, viewport: CGFloat) -> CGFloat {
    WorkoutButaumzinhoChrome.band(viewport: viewport)
  }

  static func butaumzinhoOvershoot(bandHeight: CGFloat) -> CGFloat {
    WorkoutButaumzinhoChrome.overshoot(bandHeight: bandHeight)
  }

  static func butaumzinhoBandHeight(stageHeight: CGFloat) -> CGFloat {
    WorkoutButaumzinhoChrome.bandHeight(stageHeight: stageHeight)
  }

  static func foraForaCharacterFrame(bandHeight: CGFloat) -> CGFloat {
    WorkoutButaumzinhoChrome.characterFrame(bandHeight: bandHeight)
  }

  static func foraForaCharacterDrop(bandHeight: CGFloat) -> CGFloat {
    WorkoutButaumzinhoChrome.characterDrop(bandHeight: bandHeight)
  }

  /// Space the head takes above the panel, and the flat outline around it.
  static func chapadolesHeadroom(width: CGFloat) -> CGFloat { width * 0.125 }
  static func chapadolesScene(width: CGFloat, viewport: CGFloat) -> CGFloat {
    min(width * 0.46, viewport * 0.26)
  }
  static func chapadolesRule(width: CGFloat) -> CGFloat { max(1.5, width * 0.005) }
  static func chapadolesGap(width: CGFloat) -> CGFloat { width * 0.020 }

  static let storageKey = "debug.workoutStageLayout"

  /// What the session screen should render. Falls back to the shipping layout
  /// when the pick is missing or unknown.
  static var selected: WorkoutStageLayout {
    guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return .butaumzinhoManeiro }
    return WorkoutStageLayout(rawValue: raw) ?? .butaumzinhoManeiro
  }

  static func clearSelection() {
    UserDefaults.standard.removeObject(forKey: storageKey)
  }
}

struct WorkoutStageLab: View {
  var layout: WorkoutStageLayout
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  var body: some View {
    switch layout {
    case .current:
      WorkoutStageLabCurrent(model: model, width: width, height: height)
    case .cinema:
      WorkoutStageLabCinema(model: model, width: width, height: height)
    case .sticker:
      WorkoutStageLabSticker(model: model, width: width, height: height)
    case .medallion:
      WorkoutStageLabMedallion(model: model, width: width, height: height)
    case .orbit:
      WorkoutStageLabOrbit(model: model, width: width, height: height)
    case .blueprint:
      WorkoutStageLabBlueprint(model: model, width: width, height: height)
    case .coverStory:
      WorkoutStageLabCoverStory(model: model, width: width, height: height)
    case .streetFight:
      WorkoutStageLabStreetFight(model: model, width: width, height: height)
    case .mad:
      WorkoutStageLabMad(model: model, width: width, height: height)
    case .foilCard:
      WorkoutStageLabFoilCard(model: model, width: width, height: height)
    case .foraFora, .butaumzinhoManeiro:
      WorkoutButaumzinhoStage(
        model: model,
        width: width,
        height: height,
        roundedScene: layout == .butaumzinhoManeiro
      )
    case .chapadoles:
      WorkoutStageLabChapadoles(model: model, width: width, height: height)
    }
  }
}

// MARK: - Current (reference, so the picker can show it too)

private struct WorkoutStageLabCurrent: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  var body: some View {
    ZStack {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 42))
        .allowsHitTesting(false)

      SessionCharacterStage(
        characterAsset: model.character,
        restStartedAt: model.restStartedAt,
        restTimerActive: model.restTimerActive,
        restPose: model.restPose,
        speechToken: model.speechToken,
        speechText: model.speechText,
        hp: model.hp,
        height: height,
        compactHP: true,
        characterScale: 0.7,
        characterDrop: -16
      )
    }
    .frame(width: width, height: height)
  }
}

// MARK: - Cinema — full bleed, spotlight, character centre stage

private struct WorkoutStageLabCinema: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var artHeight: CGFloat { height * 0.92 }

  var body: some View {
    ZStack(alignment: .bottom) {
      // Scene fills the whole width, only the bottom corners stay round.
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .clipShape(.rect(bottomLeadingRadius: 28, bottomTrailingRadius: 28))
        .overlay {
          // Soft spot: darker corners, light in the middle.
          RadialGradient(
            colors: [.white.opacity(0.16), .clear, .black.opacity(0.55)],
            center: .init(x: 0.5, y: 0.42),
            startRadius: height * 0.05,
            endRadius: height * 0.78
          )
          .blendMode(.softLight)
          .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
          LinearGradient(
            colors: [.clear, FocusedWorkoutChrome.sessionBackground.opacity(0.9)],
            startPoint: .top,
            endPoint: .bottom
          )
          .frame(height: height * 0.34)
          .allowsHitTesting(false)
        }

      if let character = model.character {
        ZStack(alignment: .bottom) {
          // Warm pool of light under the feet.
          Ellipse()
            .fill(Color.brandYellow.opacity(0.30))
            .frame(width: width * 0.44, height: height * 0.10)
            .blur(radius: 22)
            .offset(y: 6)

          CharacterGIFArt(name: character, fit: true)
            .frame(width: artHeight * 0.74, height: artHeight)
            .shadow(color: .black.opacity(0.45), radius: 18, y: 10)

          CharacterSpeechOverlay(
            token: model.speechToken,
            text: model.speechText,
            compact: false,
            holdDuration: 2.4,
            restPoseActive: false,
            popAnchor: .bottomLeading,
            style: .comic
          )
          .frame(width: width * 0.62, height: artHeight, alignment: .topTrailing)
          .offset(x: width * 0.16, y: -artHeight * 0.18)
          .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
      }

      SessionHPBar(progress: model.hp, barHeight: min(96, height * 0.42), barWidth: 14)
        .padding(.leading, 14)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
    }
    .frame(width: width, height: height)
  }
}

// MARK: - Sticker — character breaks out of the card

private struct WorkoutStageLabSticker: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var cardHeight: CGFloat { height * 0.80 }
  private var artHeight: CGFloat { height * 1.02 }

  var body: some View {
    ZStack(alignment: .bottom) {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: cardHeight)
        .clipShape(.rect(cornerRadius: 30))
        .overlay {
          RoundedRectangle(cornerRadius: 30)
            .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .rotationEffect(.degrees(-1.4), anchor: .bottom)
        .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
        .padding(.bottom, height - cardHeight)

      if let character = model.character {
        VStack(spacing: 8) {
          ZStack(alignment: .topTrailing) {
            CharacterGIFArt(name: character, fit: true)
              .frame(width: artHeight * 0.70, height: artHeight)
              .shadow(color: .black.opacity(0.55), radius: 14, y: 8)

            CharacterSpeechOverlay(
              token: model.speechToken,
              text: model.speechText,
              compact: false,
              holdDuration: 2.4,
              restPoseActive: model.restTimerActive,
              popAnchor: .bottomLeading,
              style: .comic
            )
            .frame(width: width * 0.58, height: artHeight * 0.5, alignment: .topLeading)
            .offset(x: width * 0.20, y: 4)
            .allowsHitTesting(false)
          }
          .rotationEffect(.degrees(2.2), anchor: .bottom)
        }
        .frame(maxWidth: .infinity)
        .offset(y: -height * 0.02)
        .compositingGroup()
      }

      SessionHPBar(progress: model.hp, barHeight: min(84, height * 0.34), barWidth: 12)
        .padding(.leading, 14)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
    }
    .frame(width: width, height: height)
  }
}

// MARK: - Medallion — round portrait, blurred scene, HP as an arc

private struct WorkoutStageLabMedallion: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var medallion: CGFloat { min(width * 0.56, height * 0.82) }

  var body: some View {
    ZStack {
      // Blurred scene as a wash behind everything.
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .blur(radius: 26, opaque: true)
        .overlay(FocusedWorkoutChrome.sessionBackground.opacity(0.55))
        .clipShape(.rect(cornerRadius: 34))
        .allowsHitTesting(false)

      VStack(spacing: 0) {
        ZStack {
          // HP arc around the portrait.
          Circle()
            .stroke(.white.opacity(0.14), lineWidth: 6)
            .frame(width: medallion + 14, height: medallion + 14)

          Circle()
            .trim(from: 0, to: max(0.001, min(1, model.hp)))
            .stroke(
              Color.brandYellow,
              style: StrokeStyle(lineWidth: 6, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
            .frame(width: medallion + 14, height: medallion + 14)
            .shadow(color: Color.brandYellow.opacity(0.6), radius: 8)
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: model.hp)

          Circle()
            .fill(Color.black.opacity(0.35))
            .frame(width: medallion, height: medallion)

          if let character = model.character {
            CharacterGIFArt(name: character, fit: true)
              .frame(width: medallion * 0.92, height: medallion * 0.92)
              .clipShape(Circle())
          }

          CharacterSpeechOverlay(
            token: model.speechToken,
            text: model.speechText,
            compact: true,
            holdDuration: 2.2,
            restPoseActive: model.restTimerActive,
            popAnchor: .bottomLeading,
            style: .comic
          )
          .frame(width: medallion * 1.15, height: medallion * 0.6, alignment: .topLeading)
          .offset(x: medallion * 0.22, y: -medallion * 0.34)
          .allowsHitTesting(false)
        }
        .frame(height: medallion + 22)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(.bottom, 6)
    }
    .frame(width: width, height: height)
  }
}

// MARK: - Orbit — energy field around the character

private struct WorkoutStageLabOrbit: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var hpPercent: Int { Int((hpFraction * 100).rounded()) }
  private var orbitWidth: CGFloat { width * 0.72 }
  private var orbitHeight: CGFloat { height * 0.72 }
  private let accent = Color(red: 0.55, green: 0.91, blue: 0.79)

  var body: some View {
    ZStack {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .overlay {
          LinearGradient(
            colors: [Color(red: 0.04, green: 0.08, blue: 0.16).opacity(0.52), .black.opacity(0.7)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
        }
        .clipShape(.rect(cornerRadius: 32))
        .allowsHitTesting(false)

      RadialGradient(
        colors: [Color(red: 0.28, green: 0.68, blue: 0.67).opacity(0.27), .clear],
        center: .init(x: 0.52, y: 0.52),
        startRadius: 4,
        endRadius: width * 0.62
      )

      Ellipse()
        .stroke(.white.opacity(0.16), lineWidth: 1)
        .frame(width: orbitWidth, height: orbitHeight)
        .rotationEffect(.degrees(-19))

      Ellipse()
        .trim(from: 0.04, to: max(0.05, hpFraction))
        .stroke(
          AngularGradient(colors: [accent.opacity(0.25), accent, Color.brandYellow], center: .center),
          style: StrokeStyle(lineWidth: 3, lineCap: .round)
        )
        .frame(width: orbitWidth, height: orbitHeight)
        .rotationEffect(.degrees(-19))
        .shadow(color: accent.opacity(0.55), radius: 8)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: model.hp)

      Circle()
        .fill(Color.brandYellow)
        .frame(width: 7, height: 7)
        .shadow(color: Color.brandYellow.opacity(0.8), radius: 7)
        .offset(x: orbitWidth * 0.32, y: -orbitHeight * 0.22)

      if let character = model.character {
        CharacterGIFArt(name: character, fit: true)
          .frame(width: height * 0.69, height: height * 0.91)
          .shadow(color: .black.opacity(0.48), radius: 18, y: 10)
          .offset(y: height * 0.03)
      }

      CharacterSpeechOverlay(
        token: model.speechToken,
        text: model.speechText,
        compact: true,
        holdDuration: 2.2,
        restPoseActive: model.restTimerActive,
        popAnchor: .bottomLeading,
        style: .comic
      )
      .frame(width: width * 0.48, height: height * 0.55, alignment: .topTrailing)
      .offset(x: width * 0.22, y: -height * 0.18)
      .allowsHitTesting(false)

      VStack {
        HStack(spacing: 6) {
          Circle().fill(accent).frame(width: 5, height: 5)
          Text("RECOVERY FIELD")
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(.white.opacity(0.78))
          Spacer()
        }
        Spacer()
        HStack(spacing: 8) {
          Text("HP")
            .font(.system(size: 9, weight: .heavy, design: .monospaced))
            .foregroundStyle(.white.opacity(0.62))
          GeometryReader { proxy in
            ZStack(alignment: .leading) {
              Capsule().fill(.white.opacity(0.16))
              Capsule().fill(accent).frame(width: proxy.size.width * hpFraction)
            }
          }
          .frame(width: width * 0.28, height: 3)
          Text("\(hpPercent)%")
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 13)
      .allowsHitTesting(false)
    }
    .frame(width: width, height: height)
    .clipShape(.rect(cornerRadius: 32))
  }
}

// MARK: - Blueprint — technical training instrument

private struct WorkoutStageLabBlueprint: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var hpPercent: Int { Int((hpFraction * 100).rounded()) }
  private let accent = Color(red: 0.62, green: 0.91, blue: 0.81)

  var body: some View {
    ZStack(alignment: .leading) {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .saturation(0.25)
        .brightness(-0.12)
        .overlay(Color(red: 0.025, green: 0.07, blue: 0.12).opacity(0.72))
        .clipShape(.rect(cornerRadius: 30))
        .allowsHitTesting(false)

      Canvas { context, size in
        var grid = Path()
        for x in stride(from: CGFloat.zero, through: size.width, by: 18) {
          grid.move(to: CGPoint(x: x, y: 0))
          grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        for y in stride(from: CGFloat.zero, through: size.height, by: 18) {
          grid.move(to: CGPoint(x: 0, y: y))
          grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(.white.opacity(0.065)), lineWidth: 0.5)
      }
      .clipShape(.rect(cornerRadius: 30))
      .allowsHitTesting(false)

      if let character = model.character {
        CharacterGIFArt(name: character, fit: true)
          .frame(width: height * 0.68, height: height * 0.9)
          .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
          .padding(.trailing, width * 0.04)
          .offset(y: height * 0.035)
      }

      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Rectangle().fill(accent).frame(width: 12, height: 2)
          Text("LIVE / 01")
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .tracking(1)
            .foregroundStyle(accent)
        }
        Spacer(minLength: 5)
        Text("FIELD\nREPORT")
          .font(.system(size: max(18, height * 0.145), weight: .black, design: .rounded))
          .tracking(-0.8)
          .lineSpacing(-3)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
        Rectangle()
          .fill(accent.opacity(0.8))
          .frame(width: 24, height: 2)
          .padding(.top, 7)
          .padding(.bottom, 7)
        Text("VITALITY")
          .font(.system(size: 8, weight: .bold, design: .monospaced))
          .tracking(1.1)
          .foregroundStyle(.white.opacity(0.56))
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(hpPercent)")
            .font(.system(size: max(18, height * 0.14), weight: .semibold, design: .rounded))
            .monospacedDigit()
          Text("%")
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(accent)
        }
        .foregroundStyle(.white)
        GeometryReader { proxy in
          ZStack(alignment: .leading) {
            Rectangle().fill(.white.opacity(0.15))
            Rectangle().fill(accent).frame(width: proxy.size.width * hpFraction)
          }
        }
        .frame(height: 3)
        .padding(.top, 2)
        Spacer(minLength: 0)
      }
      .padding(.leading, 16)
      .padding(.vertical, 14)
      .frame(width: width * 0.47, height: height, alignment: .leading)
      .allowsHitTesting(false)

      CharacterSpeechOverlay(
        token: model.speechToken,
        text: model.speechText,
        compact: true,
        holdDuration: 2.2,
        restPoseActive: model.restTimerActive,
        popAnchor: .bottomLeading,
        style: .comic
      )
      .frame(width: width * 0.42, height: height * 0.48, alignment: .topTrailing)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      .padding(.top, 5)
      .padding(.trailing, 8)
      .allowsHitTesting(false)

      RoundedRectangle(cornerRadius: 30, style: .continuous)
        .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        .allowsHitTesting(false)
    }
    .frame(width: width, height: height)
    .clipShape(.rect(cornerRadius: 30))
  }
}

// MARK: - Cover Story — editorial workout portrait

private struct WorkoutStageLabCoverStory: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var hpPercent: Int { Int((hpFraction * 100).rounded()) }

  var body: some View {
    ZStack {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .saturation(0.78)
        .overlay {
          LinearGradient(
            stops: [
              .init(color: Color(red: 0.06, green: 0.07, blue: 0.08).opacity(0.96), location: 0),
              .init(color: Color(red: 0.06, green: 0.07, blue: 0.08).opacity(0.62), location: 0.58),
              .init(color: .black.opacity(0.18), location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
          )
        }
        .clipShape(.rect(cornerRadius: 28))
        .allowsHitTesting(false)

      if let character = model.character {
        CharacterGIFArt(name: character, fit: true)
          .frame(width: height * 0.72, height: height * 0.91)
          .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
          .padding(.trailing, width * 0.035)
          .offset(y: height * 0.035)
      }

      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 7) {
          Text("QUICKSET")
            .font(.system(size: 9, weight: .black, design: .rounded))
            .tracking(1.3)
          Rectangle()
            .fill(.white.opacity(0.4))
            .frame(width: 18, height: 1)
          Text("TRAINING / 01")
            .font(.system(size: 8, weight: .semibold, design: .monospaced))
            .tracking(0.6)
            .foregroundStyle(.white.opacity(0.68))
        }
        .foregroundStyle(.white)

        Spacer(minLength: 3)

        Text("SHOW\nUP.")
          .font(.system(size: max(25, height * 0.235), weight: .black, design: .rounded))
          .tracking(-1.8)
          .lineSpacing(-5)
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)
          .shadow(color: .black.opacity(0.2), radius: 8, y: 3)

        Spacer(minLength: 3)

        HStack(spacing: 8) {
          Text("HP")
            .font(.system(size: 8, weight: .black, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(Color.brandYellow)
          GeometryReader { proxy in
            ZStack(alignment: .leading) {
              Capsule().fill(.white.opacity(0.22))
              Capsule().fill(Color.brandYellow).frame(width: proxy.size.width * hpFraction)
            }
          }
          .frame(width: width * 0.27, height: 3)
          Text("\(hpPercent)")
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(.white)
        }
      }
      .padding(.leading, 15)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .allowsHitTesting(false)

      CharacterSpeechOverlay(
        token: model.speechToken,
        text: model.speechText,
        compact: true,
        holdDuration: 2.2,
        restPoseActive: model.restTimerActive,
        popAnchor: .bottomLeading,
        style: .comic
      )
      .frame(width: width * 0.43, height: height * 0.46, alignment: .topTrailing)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      .padding(.top, 8)
      .padding(.trailing, 4)
      .allowsHitTesting(false)

      Rectangle()
        .fill(Color.brandYellow)
        .frame(width: 3, height: height * 0.42)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 7)
        .allowsHitTesting(false)
    }
    .frame(width: width, height: height)
    .clipShape(.rect(cornerRadius: 28))
  }
}

// MARK: - Street Fight — arcade versus screen

private struct WorkoutStageLabStreetFight: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var hpPercent: Int { Int((hpFraction * 100).rounded()) }
  /// The session loses exactly what the user gains, so the two bars always
  /// split the screen the way a versus bar does.
  private var sessionFraction: CGFloat { max(0, 1 - hpFraction) }

  private let shell = Color(red: 0.04, green: 0.05, blue: 0.13)
  private let barYellow = Color(red: 0.99, green: 0.82, blue: 0.18)
  private let barRed = Color(red: 0.88, green: 0.17, blue: 0.14)
  private let cyan = Color(red: 0.42, green: 0.88, blue: 0.98)

  var body: some View {
    ZStack {
      backdrop
      if let character = model.character {
        fighter(character)
      }
      hud
      speech
    }
    .frame(width: width, height: height)
    .clipShape(.rect(cornerRadius: 22))
  }

  private var backdrop: some View {
    Image(decorative: model.scene)
      .resizable()
      .scaledToFill()
      .frame(width: width, height: height)
      .saturation(0.42)
      .contrast(1.12)
      .brightness(-0.10)
      .overlay {
        LinearGradient(
          stops: [
            .init(color: shell.opacity(0.94), location: 0),
            .init(color: shell.opacity(0.28), location: 0.34),
            .init(color: .clear, location: 0.56),
            .init(color: shell.opacity(0.92), location: 1)
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      }
      .overlay { scanlines }
      .allowsHitTesting(false)
  }

  /// Two pixels of arcade CRT over the whole stage.
  private var scanlines: some View {
    Canvas { context, size in
      var path = Path()
      for y in stride(from: CGFloat.zero, through: size.height, by: 3) {
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
      }
      context.stroke(path, with: .color(.black.opacity(0.14)), lineWidth: 1)
    }
    .blendMode(.multiply)
    .allowsHitTesting(false)
  }

  private func fighter(_ character: String) -> some View {
    ZStack(alignment: .bottom) {
      Ellipse()
        .fill(cyan.opacity(0.20))
        .frame(width: width * 0.46, height: height * 0.07)
        .blur(radius: 16)
        .offset(y: 4)

      CharacterGIFArt(name: character, fit: true)
        .frame(width: height * 0.62, height: height * 0.82)
        .shadow(color: .black.opacity(0.65), radius: 14, y: 8)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    .padding(.bottom, height * 0.03)
  }

  private var hud: some View {
    VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 5) {
        healthSide(title: "YOU", fraction: hpFraction, tint: barYellow, mirrored: false)
        roundPlate
        healthSide(title: "SESSION", fraction: sessionFraction, tint: barRed, mirrored: true)
      }
      Spacer(minLength: 0)
      superMeter
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 9)
    .allowsHitTesting(false)
  }

  private func healthSide(title: String, fraction: CGFloat, tint: Color, mirrored: Bool) -> some View {
    let skew = max(3, height * 0.026)
    let shape = SkewedBar(skew: skew, mirrored: mirrored)
    return VStack(alignment: mirrored ? .trailing : .leading, spacing: 2) {
      Text(title)
        .font(.system(size: max(5, height * 0.031), weight: .black, design: .rounded))
        .tracking(0.8)
        .foregroundStyle(.white)
      GeometryReader { proxy in
        ZStack {
          shape.fill(Color.black.opacity(0.78))
          shape
            .fill(
              LinearGradient(
                colors: [tint.opacity(0.82), tint, .white.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
              )
            )
            .mask(alignment: mirrored ? .trailing : .leading) {
              Rectangle().frame(width: proxy.size.width * max(0, min(1, fraction)))
            }
          shape.stroke(Color.white.opacity(0.5), lineWidth: 1)
        }
      }
      .frame(height: max(6, height * 0.052))
    }
    .frame(maxWidth: .infinity)
  }

  private var roundPlate: some View {
    VStack(spacing: 0) {
      Text("ROUND 1")
        .font(.system(size: max(4, height * 0.026), weight: .black, design: .rounded))
        .tracking(0.6)
        .foregroundStyle(barYellow)
      timerLabel
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 3)
    .background(shell, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 5, style: .continuous)
        .strokeBorder(barYellow.opacity(0.65), lineWidth: 1)
    }
  }

  private var timerLabel: some View {
    Group {
      if let start = model.startedAt {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text(Self.clock(from: start, to: context.date))
        }
      } else {
        Text("0:00")
      }
    }
    .font(.system(size: max(7, height * 0.056), weight: .black, design: .rounded))
    .monospacedDigit()
    .foregroundStyle(.white)
  }

  private var superMeter: some View {
    HStack(spacing: 6) {
      Text("SUPER")
        .font(.system(size: max(4, height * 0.027), weight: .black, design: .rounded))
        .tracking(0.9)
        .foregroundStyle(cyan)
      HStack(spacing: 2) {
        ForEach(0..<14, id: \.self) { index in
          Rectangle()
            .fill(CGFloat(index) / 13 < hpFraction ? cyan : Color.white.opacity(0.16))
            .frame(maxWidth: .infinity)
            .frame(height: max(3, height * 0.022))
        }
      }
      Text("\(hpPercent)%")
        .font(.system(size: max(5, height * 0.031), weight: .black, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
    }
  }

  private var speech: some View {
    CharacterSpeechOverlay(
      token: model.speechToken,
      text: model.speechText,
      compact: true,
      holdDuration: 2.2,
      restPoseActive: model.restTimerActive,
      popAnchor: .bottomLeading,
      style: .comic
    )
    .frame(width: width * 0.44, height: height * 0.46, alignment: .topTrailing)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    .padding(.top, height * 0.16)
    .padding(.trailing, 6)
    .allowsHitTesting(false)
  }

  static func clock(from start: Date, to now: Date) -> String {
    let total = max(0, Int(now.timeIntervalSince(start)))
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}

/// Parallelogram health bar. The right-hand bar leans the other way.
private struct SkewedBar: Shape {
  var skew: CGFloat
  var mirrored = false

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let s = min(skew, rect.width * 0.4)
    if mirrored {
      path.move(to: CGPoint(x: rect.minX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY))
    } else {
      path.move(to: CGPoint(x: rect.minX + s, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX - s, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    }
    path.closeSubpath()
    return path
  }
}

// MARK: - MAD — cheap newsprint, gross-out issue

private struct WorkoutStageLabMad: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var hpPercent: Int { Int((hpFraction * 100).rounded()) }

  private let paper = Color(red: 0.91, green: 0.87, blue: 0.73)
  private let ink = Color(red: 0.11, green: 0.10, blue: 0.08)
  private let goo = Color(red: 0.58, green: 0.74, blue: 0.16)
  private let stain = Color(red: 0.55, green: 0.44, blue: 0.24)
  private let madRed = Color(red: 0.78, green: 0.13, blue: 0.09)

  var body: some View {
    ZStack {
      paperBase

      VStack(spacing: 0) {
        masthead
        panelStack
          .padding(.horizontal, 9)
          .padding(.top, 3)
        stankMeter
          .padding(.horizontal, 11)
          .padding(.top, 6)
          .padding(.bottom, 8)
      }

      flies
      speech
    }
    .frame(width: width, height: height)
    .clipShape(.rect(cornerRadius: 10, style: .continuous))
  }

  private var dripHeight: CGFloat { max(8, height * 0.052) }

  /// The goo hangs off the panel's bottom edge but keeps its own strip, so it
  /// pushes the stank meter down instead of painting over it.
  private var panelStack: some View {
    VStack(spacing: -dripHeight * 0.42) {
      panel
      gooDrip
    }
  }

  private var paperBase: some View {
    ZStack {
      paper
      halftone
      stains
      Rectangle()
        .fill(
          LinearGradient(
            colors: [ink.opacity(0.16), .clear, ink.opacity(0.22)],
            startPoint: .top,
            endPoint: .bottom
          )
        )
    }
    .allowsHitTesting(false)
  }

  /// One filled path of dots, so a preview grid of eight cards stays cheap.
  private var halftone: some View {
    Canvas { context, size in
      let step: CGFloat = 4.5
      var dots = Path()
      var row = 0
      var y: CGFloat = 0
      while y < size.height {
        var x: CGFloat = row.isMultiple(of: 2) ? 0 : step / 2
        while x < size.width {
          dots.addEllipse(in: CGRect(x: x, y: y, width: step * 0.40, height: step * 0.40))
          x += step
        }
        y += step
        row += 1
      }
      context.fill(dots, with: .color(ink.opacity(0.10)))
    }
    .blendMode(.multiply)
    .allowsHitTesting(false)
  }

  private var stains: some View {
    ZStack {
      Ellipse()
        .fill(stain.opacity(0.22))
        .frame(width: width * 0.46, height: height * 0.36)
        .blur(radius: 26)
        .offset(x: -width * 0.30, y: height * 0.26)
      Ellipse()
        .fill(goo.opacity(0.18))
        .frame(width: width * 0.38, height: height * 0.28)
        .blur(radius: 22)
        .offset(x: width * 0.33, y: -height * 0.18)
      Ellipse()
        .fill(ink.opacity(0.12))
        .frame(width: width * 0.26, height: height * 0.20)
        .blur(radius: 18)
        .offset(x: width * 0.34, y: height * 0.32)
    }
    .allowsHitTesting(false)
  }

  private var masthead: some View {
    HStack(alignment: .firstTextBaseline, spacing: 7) {
      Text("MAD")
        .font(.system(size: max(15, height * 0.135), weight: .black, design: .serif))
        .italic()
        .foregroundStyle(ink)
        .shadow(color: madRed.opacity(0.9), radius: 0, x: 2, y: 2)
        .rotationEffect(.degrees(-3), anchor: .bottomLeading)

      VStack(alignment: .leading, spacing: 0) {
        Text("THE LIFT ISSUE")
          .font(.system(size: max(5, height * 0.030), weight: .black, design: .rounded))
          .tracking(0.9)
        Text("still cheap, still gross")
          .font(.system(size: max(4, height * 0.024), weight: .semibold, design: .serif))
          .italic()
      }
      .foregroundStyle(ink.opacity(0.72))

      Spacer(minLength: 0)

      Text("No. 7")
        .font(.system(size: max(5, height * 0.028), weight: .black, design: .serif))
        .foregroundStyle(madRed)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .overlay { Rectangle().strokeBorder(madRed, lineWidth: 1.2) }
    }
    .padding(.horizontal, 10)
    .padding(.top, 6)
  }

  /// `Color.clear` owns the size and the scene rides in an overlay, so
  /// `scaledToFill` cannot inflate the panel past the space it was given.
  private var panel: some View {
    Color.clear
      .overlay {
        Image(decorative: model.scene)
          .resizable()
          .scaledToFill()
          .saturation(0.30)
          .contrast(1.15)
          .overlay { paper.opacity(0.20) }
      }
      .overlay(alignment: .bottom) {
        if let character = model.character {
          CharacterGIFArt(name: character, fit: true)
            .frame(width: height * 0.52, height: height * 0.62)
            .padding(.bottom, 1)
        }
      }
      .overlay(alignment: .bottom) {
        LinearGradient(colors: [.clear, ink.opacity(0.30)], startPoint: .top, endPoint: .bottom)
      }
      .clipShape(.rect(cornerRadius: 3))
      .overlay { Rectangle().strokeBorder(ink, lineWidth: max(2, height * 0.012)) }
      .overlay { crease }
      .rotationEffect(.degrees(0.7))
  }

  /// The fold-in crease every MAD centre spread has.
  private var crease: some View {
    LinearGradient(
      colors: [ink.opacity(0.20), .white.opacity(0.24), ink.opacity(0.22)],
      startPoint: .leading,
      endPoint: .trailing
    )
    .frame(width: max(5, width * 0.030))
    .blendMode(.softLight)
    .allowsHitTesting(false)
  }

  private var gooDrip: some View {
    ZStack(alignment: .top) {
      GooDripShape()
        .fill(goo)
      GooDripShape()
        .stroke(ink.opacity(0.55), lineWidth: 1.1)

      HStack(spacing: width * 0.10) {
        droplet(size: max(3, dripHeight * 0.26), y: dripHeight * 0.42)
        droplet(size: max(2, dripHeight * 0.18), y: dripHeight * 0.30)
        droplet(size: max(3, dripHeight * 0.22), y: dripHeight * 0.50)
      }
      .padding(.top, dripHeight * 0.30)
    }
    .frame(height: dripHeight)
    .allowsHitTesting(false)
  }

  private func droplet(size: CGFloat, y: CGFloat) -> some View {
    Circle()
      .fill(goo)
      .frame(width: size, height: size * 1.25)
      .offset(y: y)
  }

  private var flies: some View {
    ZStack {
      Path { path in
        path.move(to: CGPoint(x: width * 0.10, y: height * 0.16))
        path.addCurve(
          to: CGPoint(x: width * 0.30, y: height * 0.24),
          control1: CGPoint(x: width * 0.18, y: height * 0.30),
          control2: CGPoint(x: width * 0.24, y: height * 0.10)
        )
      }
      .stroke(ink.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

      fly(scale: 1).offset(x: width * 0.20, y: -height * 0.28)
      fly(scale: 0.82).offset(x: -width * 0.28, y: height * 0.04)
    }
    .allowsHitTesting(false)
  }

  private func fly(scale: CGFloat) -> some View {
    ZStack {
      Capsule()
        .fill(.white.opacity(0.72))
        .frame(width: 9, height: 4)
        .rotationEffect(.degrees(-26))
        .offset(x: -3, y: -4)
      Capsule()
        .fill(.white.opacity(0.72))
        .frame(width: 9, height: 4)
        .rotationEffect(.degrees(26))
        .offset(x: 3, y: -4)
      Ellipse().fill(ink).frame(width: 6, height: 5)
      Ellipse().fill(ink).frame(width: 6, height: 8).offset(y: 5)
    }
    .scaleEffect(scale * min(1.15, max(0.55, height / 250)))
    .rotationEffect(.degrees(22))
  }

  private var stankMeter: some View {
    HStack(spacing: 6) {
      Text("STANK")
        .font(.system(size: max(5, height * 0.029), weight: .black, design: .serif))
        .foregroundStyle(ink)

      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Rectangle().fill(ink.opacity(0.16))
          Rectangle().fill(goo).frame(width: proxy.size.width * hpFraction)
          Rectangle().strokeBorder(ink, lineWidth: max(1.2, height * 0.008))
        }
      }
      .frame(height: max(6, height * 0.046))

      Text("\(hpPercent)% EW")
        .font(.system(size: max(5, height * 0.028), weight: .black, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(madRed)
    }
  }

  private var speech: some View {
    CharacterSpeechOverlay(
      token: model.speechToken,
      text: model.speechText,
      compact: true,
      holdDuration: 2.2,
      restPoseActive: model.restTimerActive,
      popAnchor: .bottomLeading,
      style: .comic
    )
    .frame(width: width * 0.40, height: height * 0.34, alignment: .topTrailing)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(.top, height * 0.17)
    .padding(.leading, 14)
    .allowsHitTesting(false)
  }
}

/// Goo hanging off the bottom edge of the panel.
private struct GooDripShape: Shape {
  private let depths: [CGFloat] = [1.0, 0.42, 0.78, 0.30, 0.92]

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let step = rect.width / 9
    let shoulder = rect.minY + rect.height * 0.18

    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: shoulder))

    var x = rect.maxX
    var index = 0
    while x > rect.minX {
      let next = max(rect.minX, x - step)
      let depth = rect.height * depths[index % depths.count]
      path.addQuadCurve(
        to: CGPoint(x: next, y: shoulder),
        control: CGPoint(x: (x + next) / 2, y: rect.minY + depth)
      )
      x = next
      index += 1
    }

    path.closeSubpath()
    return path
  }
}

// MARK: - Foil Card — holographic trading card

private struct WorkoutStageLabFoilCard: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// -1...1 nos dois eixos. Zero é o cartão parado sobre a mesa.
  @State private var tilt = CGSize.zero

  private var hpFraction: CGFloat { min(1, max(0, model.hp)) }
  private var power: Int { Int((hpFraction * 7).rounded()) }

  private let shell = Color(red: 0.05, green: 0.06, blue: 0.07)
  private let gold = Color(red: 0.85, green: 0.70, blue: 0.35)
  private let mythic = Color(red: 0.62, green: 0.20, blue: 0.08)

  private var cardHeight: CGFloat { height * 0.86 }
  private var cardWidth: CGFloat { cardHeight * 63 / 88 }

  /// As quatro faixas da carta somam exatamente a altura interna, para sobrar
  /// nenhuma tarja morta embaixo.
  private var sectionHeights: (title: CGFloat, art: CGFloat, type: CGFloat, text: CGFloat) {
    let inner = max(0, cardHeight - cardWidth * 0.132 - cardHeight * 0.021)
    return (
      title: inner * 0.075,
      art: inner * 0.455,
      type: inner * 0.055,
      text: inner * 0.415
    )
  }

  var body: some View {
    ZStack {
      table
      card
        .rotation3DEffect(
          .degrees(Double(tilt.height) * -6),
          axis: (x: 1, y: 0, z: 0),
          perspective: 0.40
        )
        .rotation3DEffect(
          .degrees(Double(tilt.width) * 7),
          axis: (x: 0, y: 1, z: 0),
          perspective: 0.40
        )
        .shadow(color: .black.opacity(0.55), radius: 11, y: 7)
        .simultaneousGesture(tipDrag)
    }
    .frame(width: width, height: height)
  }

  /// O cartão só se mexe quando você mexe nele: arrastar inclina e o foil
  /// acompanha a inclinação. Parado, ele fica parado como carta sobre a mesa.
  /// `simultaneousGesture` porque o palco vive dentro de um ScrollView.
  private var tipDrag: some Gesture {
    DragGesture(minimumDistance: 2)
      .onChanged { value in
        guard !reduceMotion else { return }
        tilt = CGSize(
          width: max(-1, min(1, value.translation.width / max(cardWidth, 1) * 2.2)),
          height: max(-1, min(1, value.translation.height / max(cardHeight, 1) * 2.2))
        )
      }
      .onEnded { _ in
        withAnimation(.spring(response: 0.55, dampingFraction: 0.74)) {
          tilt = .zero
        }
      }
  }

  private var table: some View {
    ZStack {
      Image(decorative: model.scene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .blur(radius: 26)
        .saturation(0.65)
        .opacity(0.46)
      LinearGradient(colors: [shell.opacity(0.85), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
      RadialGradient(
        colors: [gold.opacity(0.16), .clear],
        center: .init(x: 0.5, y: 0.48),
        startRadius: 4,
        endRadius: width * 0.52
      )
    }
    .frame(width: width, height: height)
    .allowsHitTesting(false)
  }

  private var card: some View {
    let w = cardWidth
    let h = cardHeight
    let slots = sectionHeights
    return ZStack {
      RoundedRectangle(cornerRadius: w * 0.055, style: .continuous)
        .fill(shell)
      RoundedRectangle(cornerRadius: w * 0.052, style: .continuous)
        .fill(LinearGradient(colors: [mythic, .black], startPoint: .top, endPoint: .bottom))
        .padding(w * 0.024)

      VStack(spacing: h * 0.007) {
        titleBar.frame(height: slots.title)
        artWindow.frame(height: slots.art)
        typeLine.frame(height: slots.type)
        textBox.frame(height: slots.text)
      }
      .padding(.horizontal, w * 0.055)
      .padding(.top, w * 0.062)
      .padding(.bottom, w * 0.070)
      .frame(width: w, height: h, alignment: .top)

      foil
      border
    }
    .frame(width: w, height: h)
    .clipShape(RoundedRectangle(cornerRadius: w * 0.055, style: .continuous))
  }

  private var titleBar: some View {
    let w = cardWidth
    let h = cardHeight
    return HStack(spacing: 3) {
      Text("QUICKSET, THE LIFTER")
        .font(.system(size: max(3.4, w * 0.074), weight: .semibold, design: .serif))
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .foregroundStyle(.white)
      Spacer(minLength: 2)
      ForEach(0..<2, id: \.self) { _ in
        Circle()
          .fill(.white.opacity(0.95))
          .frame(width: w * 0.058, height: w * 0.058)
          .overlay {
            Image(systemName: "drop.fill")
              .font(.system(size: max(2.6, w * 0.040)))
              .foregroundStyle(Color(red: 0.18, green: 0.52, blue: 0.86))
          }
      }
    }
    .padding(.horizontal, w * 0.022)
  }

  private var artWindow: some View {
    let w = cardWidth
    let h = cardHeight
    return Color.clear
      .overlay {
        Image(decorative: model.scene)
          .resizable()
          .scaledToFill()
      }
      .overlay(alignment: .bottom) {
        if let character = model.character {
          CharacterGIFArt(name: character, fit: true)
            .frame(width: w * 0.80, height: h * 0.36)
            .offset(y: h * 0.022)
        }
      }
      .overlay(alignment: .bottom) {
        LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
      }
      .clipShape(RoundedRectangle(cornerRadius: w * 0.020, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: w * 0.020, style: .continuous)
          .strokeBorder(.black.opacity(0.55), lineWidth: max(1, w * 0.011))
      }
  }

  private var typeLine: some View {
    let w = cardWidth
    let h = cardHeight
    return HStack(spacing: 3) {
      Text("Legendary Creature — Human Lifter")
        .font(.system(size: max(3, w * 0.060), weight: .regular, design: .serif))
        .lineLimit(1)
        .minimumScaleFactor(0.4)
      Spacer(minLength: 2)
      RoundedRectangle(cornerRadius: 1)
        .fill(gold.opacity(0.95))
        .frame(width: w * 0.048, height: w * 0.048)
    }
    .foregroundStyle(.black.opacity(0.85))
    .padding(.horizontal, w * 0.026)
    .frame(height: h * 0.052)
    .background(gold.opacity(0.55))
  }

  private var textBox: some View {
    let w = cardWidth
    return ZStack(alignment: .bottomTrailing) {
      Color(red: 0.95, green: 0.93, blue: 0.86)

      VStack(alignment: .leading, spacing: w * 0.012) {
        Text("Trample")
        Text("Whenever you complete a set, put a +1/+1 counter on Quickset and take a breath.")
        Text("As long as you are resting, Quickset gets +2/+2.")
      }
      .font(.system(size: max(2.8, w * 0.054), weight: .regular, design: .serif))
      .foregroundStyle(.black.opacity(0.85))
      .lineLimit(2)
      .minimumScaleFactor(0.4)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(w * 0.032)

      HStack(spacing: 1) {
        Text("\(power)")
        Text("/")
        Text("7")
      }
      .font(.system(size: max(5, w * 0.098), weight: .semibold, design: .serif))
      .foregroundStyle(.white)
      .padding(.horizontal, w * 0.030)
      .padding(.vertical, w * 0.006)
      .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: w * 0.020))
      .padding(w * 0.030)
    }
    .frame(maxHeight: .infinity)
  }

  /// O iridescente. Parado ele fica encostado no canto, quase apagado; a luz
  /// atravessa o cartão conforme a inclinação.
  private var foil: some View {
    let w = cardWidth
    let h = cardHeight
    return ZStack {
      LinearGradient(
        stops: [
          .init(color: .clear, location: 0),
          .init(color: Color(red: 0.42, green: 0.86, blue: 0.92).opacity(0.30), location: 0.32),
          .init(color: Color(red: 0.92, green: 0.42, blue: 0.82).opacity(0.26), location: 0.50),
          .init(color: Color(red: 0.98, green: 0.86, blue: 0.46).opacity(0.30), location: 0.68),
          .init(color: .clear, location: 1)
        ],
        startPoint: .leading,
        endPoint: .trailing
      )
      .frame(width: w * 0.68, height: h * 1.5)
      .rotationEffect(.degrees(20))
      .offset(x: (tilt.width * 0.44 - 0.18) * w, y: (tilt.height * 0.16 - 0.08) * h)
      .blur(radius: w * 0.055)
      .blendMode(.overlay)

      RadialGradient(
        colors: [.white.opacity(0.20), .clear],
        center: .center,
        startRadius: 0,
        endRadius: w * 0.48
      )
      .frame(width: w * 0.86, height: h * 0.86)
      .offset(x: tilt.width * 0.32 * w, y: tilt.height * 0.20 * h)
      .blendMode(.softLight)
    }
    .allowsHitTesting(false)
  }

  private var border: some View {
    RoundedRectangle(cornerRadius: cardWidth * 0.055, style: .continuous)
      .strokeBorder(
        LinearGradient(
          colors: [gold, gold.opacity(0.22), gold],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        ),
        lineWidth: max(1, cardWidth * 0.012)
      )
      .allowsHitTesting(false)
  }
}

// MARK: - Chapadoles — painel chapado com régua branca, cabeça fora do quadro

/// Cor chapada, sem sombra nem gradiente: a cena é uma faixa reta, com uma
/// régua branca em cima e embaixo. O personagem continua sendo o
/// `SessionCharacterStage` de produção — Log Set troca o GIF, o tap durante o
/// descanso volta a pose — mas a cabeça sai por cima da faixa e as pernas são
/// cortadas na base dela.
private struct WorkoutStageLabChapadoles: View {
  var model: WorkoutStageLabModel
  var width: CGFloat
  var height: CGFloat

  private var headroom: CGFloat { WorkoutStageLayout.chapadolesHeadroom(width: width) }
  private var rule: CGFloat { WorkoutStageLayout.chapadolesRule(width: width) }
  private var gap: CGFloat { WorkoutStageLayout.chapadolesGap(width: width) }
  private var sceneHeight: CGFloat {
    max(0, height - headroom - rule * 2 - gap * 2)
  }

  /// Onde a cena termina. É também onde as pernas são cortadas.
  private var sceneBottom: CGFloat { headroom + rule + gap + sceneHeight }

  /// Quanto o desenho do personagem passa da base, para as pernas cortarem.
  private var overshoot: CGFloat { sceneBottom * characterScale }

  private let characterScale: CGFloat = 1.22
  private let ink = Color(red: 0.96, green: 0.95, blue: 0.91)

  var body: some View {
    ZStack(alignment: .top) {
      VStack(spacing: 0) {
        Color.clear.frame(height: headroom)
        Rectangle().fill(ink).frame(height: rule)
        Color.clear.frame(height: gap)

        Image(decorative: model.scene)
          .resizable()
          .scaledToFill()
          .frame(width: width, height: sceneHeight)
          .clipped()

        Color.clear.frame(height: gap)
        Rectangle().fill(ink).frame(height: rule)
      }

      SessionCharacterStage(
        characterAsset: model.character,
        restStartedAt: model.restStartedAt,
        restTimerActive: model.restTimerActive,
        restPose: model.restPose,
        speechToken: model.speechToken,
        speechText: model.speechText,
        hp: model.hp,
        height: sceneBottom,
        compactHP: true,
        showsHPBar: false,
        characterScale: characterScale,
        // A base do desenho cai exatamente na base da cena; o resto é cortado.
        characterDrop: sceneBottom * (characterScale - 1)
      )
      .frame(width: width, height: sceneBottom)
      .clipped()

    }
    .frame(width: width, height: height)
  }
}

// MARK: - Picker screen (Settings → Developer)

struct WorkoutLayoutLabView: View {
  @State private var selected = WorkoutStageLayout.selected
  @Environment(\.dismiss) private var dismiss

  private static let previewWidth: CGFloat = 168

  /// Shipping layouts keep the old 168×118 thumbnail; the ones that claim a
  /// taller stage get a taller thumbnail so the row doesn't lie about the shape.
  private static func previewSize(for layout: WorkoutStageLayout) -> CGSize {
    let full = layout.labStageHeight(width: previewWidth, viewport: 4000)
    return CGSize(width: previewWidth, height: min(190, full ?? previewWidth * 0.70))
  }

  private var model: WorkoutStageLabModel {
    WorkoutStageLabModel(
      scene: CharacterArt.stageBackground,
      character: CharacterArt.home,
      restStartedAt: nil,
      restTimerActive: false,
      restPose: CharacterArt.rest,
      speechToken: 0,
      speechText: CharacterSpeechLine.start,
      hp: 0.62
    )
  }

  var body: some View {
    List {
      Section {
        ForEach(WorkoutStageLayout.allCases) { layout in
          let size = Self.previewSize(for: layout)
          Button {
            selected = layout
            UserDefaults.standard.set(layout.rawValue, forKey: WorkoutStageLayout.storageKey)
          } label: {
            HStack(alignment: .top, spacing: 14) {
              WorkoutStageLab(
                layout: layout,
                model: model,
                width: size.width,
                height: size.height
              )
              .frame(width: size.width, height: size.height)
              .clipShape(.rect(cornerRadius: 12))
              .allowsHitTesting(false)

              VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                  Text(layout.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                  if layout == selected {
                    Image(systemName: "checkmark.circle.fill")
                      .foregroundStyle(Color.routineGreen)
                      .font(.subheadline)
                  }
                }
                Text(layout.blurb)
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      } header: {
        Text("Workout stage")
      } footer: {
        Text("Butaumzinho is the shipping workout. Pick another layout here to compare it. Debug builds only.")
      }
    }
    .navigationTitle("Workout layouts")
    .navigationBarTitleDisplayMode(.inline)
  }
}

#Preview {
  NavigationStack {
    WorkoutLayoutLabView()
  }
}
#endif
