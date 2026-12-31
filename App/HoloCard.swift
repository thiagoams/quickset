import CoreImage.CIFilterBuiltins
import CoreText
import SwiftUI
import UIKit

/// The character's holographic card: foil far behind, the scene in front of it, then the
/// character and the name standing out of the frame. Each stage has its own foil and scene.
/// Animatable, so a turn that eases between two angles shows the right face on every frame.
struct HoloCard: View, Animatable {
  static let aspect: CGFloat = 157.0 / 211.0
  private static let tuning = FreakPackTuning.defaults
  /// Degrees at full tilt.
  private static let lean = CGSize(width: 28, height: 14)

  var title: String
  var stage: EvolutionStage
  var art: String
  var stats: [FreakPackStat] = []
  /// Phone tilt plus wobble, each axis -1...1.
  var light: CGPoint
  /// Turn around Y, in degrees.
  var angle: Double = 0
  var time: TimeInterval = 0

  @State private var loaded: HoloArt?

  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  /// What the layers need to know about this frame.
  private struct Pose {
    var width: CGFloat
    var light: CGPoint
    /// Sines of the lean, sideways and up.
    var lean: CGPoint
    var time: Double

    /// How far the lean slides something `depth` card widths in front of the card.
    func shift(_ depth: CGFloat) -> CGSize {
      CGSize(width: depth * lean.x * width, height: depth * lean.y * width)
    }
  }

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let turn = angle * .pi / 180
      let isBack = cos(turn) < 0
      let leanX = Double(light.x) * Self.lean.width
      let leanY = Double(light.y) * Self.lean.height
      let pose = Pose(
        width: width,
        light: CGPoint(x: light.x + sin(turn) * 1.4, y: light.y),
        lean: CGPoint(x: sin(turn + leanX * .pi / 180), y: sin(leanY * .pi / 180)),
        // Shaders count in 32 bits, where a date has no room left for fractions.
        time: time.truncatingRemainder(dividingBy: 600)
      )

      ZStack {
        RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
          .fill(.black)
          .padding(width * 0.02)
          .blur(radius: width * 0.07)
          .offset(y: width * 0.07)
          .opacity(0.7)
        if isBack {
          back(pose)
            .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0), perspective: 0)
        } else {
          front(pose)
        }
      }
      .frame(width: width, height: width / Self.aspect)
      .animation(nil, value: isBack)
      .rotation3DEffect(.degrees(leanX + angle), axis: (x: 0, y: 1, z: 0), perspective: Self.tuning.perspective)
      .rotation3DEffect(.degrees(-leanY), axis: (x: 1, y: 0, z: 0), perspective: Self.tuning.perspective)
    }
    .aspectRatio(Self.aspect, contentMode: .fit)
    .task(id: art) {
      if HoloArt.cached(art) == nil { loaded = await HoloArt.load(art) }
    }
  }

  // MARK: Front

  private func front(_ pose: Pose) -> some View {
    let width = pose.width
    let size = CGSize(width: width, height: width / Self.aspect)
    let drawing = HoloArt.cached(art) ?? loaded
    let foil = pose.shift(-0.2)
    let far = pose.shift(-0.07)
    let near = pose.shift(0.08)

    return ZStack {
      ZStack {
        Rectangle()
          .fill(.white)
          .frame(width: size.width, height: size.height)
          .colorEffect(ShaderLibrary.default.holoFoil(
            .float2(size),
            .float2(pose.light),
            .float2(foil.width / width, foil.height / width),
            .float(pose.time),
            .float(Double(stage.rawValue))
          ))
        if let scene = HoloArt.scene(for: stage) {
          let sceneSize = CGSize(width: width * 1.19, height: width * 1.428)
          Image(uiImage: scene)
            .resizable()
            .frame(width: sceneSize.width, height: sceneSize.height)
            .colorEffect(ShaderLibrary.default.holoScene(.float2(sceneSize), .float2(pose.light)))
            .offset(far)
        }
        if let drawing {
          character(drawing.shadow, drawing, width)
            .offset(x: far.width + width * 0.035, y: far.height + width * 0.05)
            .opacity(0.42)
        }
      }
      .frame(width: size.width, height: size.height)
      .clipShape(RoundedRectangle(cornerRadius: width * 0.03).inset(by: width * 0.045))

      Rectangle()
        .fill(.white)
        .frame(width: size.width, height: size.height)
        .colorEffect(ShaderLibrary.default.holoFrame(
          .float2(size),
          .float2(pose.light),
          .float(Double(stage.rawValue))
        ))

      if let drawing {
        character(drawing.frame(at: time), drawing, width)
          .offset(near)
      }

      Image(uiImage: HoloPlate.image(title: title, stage: stage.title))
        .resizable()
        .frame(width: size.width * HoloPlate.overhang, height: size.height * HoloPlate.overhang)
        .offset(pose.shift(0.15))
    }
  }

  /// Every pose stands on the same line, whatever the shape of its canvas.
  private func character(_ image: CGImage, _ drawing: HoloArt, _ width: CGFloat) -> some View {
    let height = width * 1.318
    return Image(decorative: image, scale: 1)
      .resizable()
      .frame(width: height * drawing.aspect, height: height)
      .offset(y: width * -0.09)
  }

  // MARK: Back

  /// Measured on a 288-point card.
  private func back(_ pose: Pose) -> some View {
    let size = CGSize(width: pose.width, height: pose.width / Self.aspect)
    let unit = pose.width / 288
    return ZStack {
      Rectangle()
        .fill(.white)
        .frame(width: size.width, height: size.height)
        .colorEffect(ShaderLibrary.default.holoBack(
          .float2(size),
          .float2(pose.light),
          .float(pose.time),
          .float(Double(stage.rawValue))
        ))
      VStack(alignment: .leading, spacing: 0) {
        Text("Freak Pack, \(HoloPlate.number)")
          .font(.system(size: 18 * unit, weight: .bold, design: .rounded))
        Text(title)
          .font(.system(size: 36 * unit, weight: .black))
          .foregroundStyle(Color.stageYellow)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
        Spacer(minLength: 0)
        ForEach(stats) { stat in
          Rectangle()
            .fill(.white.opacity(0.35))
            .frame(height: unit)
          HStack {
            Text(stat.name).fontWeight(.semibold)
            Spacer(minLength: 12 * unit)
            Text(stat.value).fontWeight(.black)
          }
          .font(.system(size: 20 * unit, design: .rounded))
          .lineLimit(1)
          .padding(.vertical, 11 * unit)
        }
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 32 * unit)
      .padding(.vertical, 30 * unit)
    }
  }
}

/// The card's light on the wall behind it.
struct HoloWall: View {
  var stage: EvolutionStage
  var light: CGPoint
  var cardWidth: CGFloat
  /// Distance from the top to the middle of the card.
  var cardMiddle: CGFloat

  var body: some View {
    GeometryReader { geo in
      Rectangle()
        .fill(.white)
        .colorEffect(ShaderLibrary.default.holoWall(
          .float2(geo.size),
          .float2(geo.size.width / 2, cardMiddle),
          .float(cardWidth),
          .float2(light),
          .float(Double(stage.rawValue))
        ))
    }
  }
}

// MARK: - Drawings

/// The character's GIF with a white sticker edge around it, and its shadow.
struct HoloArt: @unchecked Sendable {
  fileprivate var frames: [CGImage]
  fileprivate var ends: [TimeInterval]
  var shadow: CGImage
  /// Width over height, with the room for the edge.
  var aspect: CGFloat

  func frame(at time: TimeInterval) -> CGImage {
    guard let length = ends.last, length > 0, frames.count > 1 else { return frames[0] }
    let moment = time.truncatingRemainder(dividingBy: length)
    return frames[ends.firstIndex { moment < $0 } ?? 0]
  }

  @MainActor private static var cache: [String: HoloArt] = [:]
  @MainActor private static var scenes: [EvolutionStage: UIImage] = [:]

  @MainActor static func cached(_ name: String) -> HoloArt? { cache[name] }

  @MainActor static func load(_ name: String) async -> HoloArt? {
    let made = await Task.detached(priority: .userInitiated) { make(name) }.value
    if let made { cache[name] = made }
    return made
  }

  /// A drawing named CardSceneChicken, CardSceneHam, CardSceneBeef or CardSceneFreak wins.
  /// Until there is one, a workout scene stands in. Green skies (#00FFB9) become foil.
  @MainActor static func scene(for stage: EvolutionStage) -> UIImage? {
    if let ready = scenes[stage] { return ready }
    let standIn = switch stage {
    case .chicken, .freak: CharacterArt.stageBackground
    case .ham: "WorkoutSceneAmsterdam"
    case .beef: "WorkoutSceneThailand"
    }
    guard let full = UIImage(named: "CardScene\(stage.title.capitalized)") ?? UIImage(named: standIn) else { return nil }
    // Small enough not to shimmer.
    let small = full.preparingThumbnail(of: CGSize(width: 800, height: 800 * full.size.height / full.size.width)) ?? full
    scenes[stage] = small
    return small
  }

  nonisolated private static func make(_ name: String) -> HoloArt? {
    guard let url = EvolutionArt.url(named: name) ?? Bundle.main.url(forResource: name, withExtension: "gif"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let context = CIContext()
    var frames: [CGImage] = []
    var ends: [TimeInterval] = []
    var shadow: CGImage?
    var clock = 0.0

    for index in 0..<CGImageSourceGetCount(source) {
      guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
      let input = CIImage(cgImage: image)
      let height = input.extent.height
      let canvas = input.extent.insetBy(dx: -height * 0.0375, dy: -height * 0.0375)

      let white = CIFilter.colorMatrix()
      white.inputImage = input
      let alpha = CIVector(x: 0, y: 0, z: 0, w: 1)
      white.rVector = alpha
      white.gVector = alpha
      white.bVector = alpha
      let grow = CIFilter.morphologyMaximum()
      grow.inputImage = white.outputImage?.composited(over: CIImage(color: .clear).cropped(to: canvas))
      grow.radius = Float(height * 0.013)
      guard let edge = grow.outputImage?.applyingGaussianBlur(sigma: height * 0.001).cropped(to: canvas),
            let frame = context.createCGImage(input.composited(over: edge), from: canvas) else { continue }

      if shadow == nil {
        let black = edge.applyingFilter("CIColorMatrix", parameters: [
          "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
          "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
          "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
        shadow = context.createCGImage(black.applyingGaussianBlur(sigma: height * 0.014).cropped(to: canvas), from: canvas)
      }
      let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
      let gif = info?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
      let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
      clock += delay > 0.02 ? delay : 0.1
      frames.append(frame)
      ends.append(clock)
    }
    guard let first = frames.first, let shadow else { return nil }
    return HoloArt(frames: frames, ends: ends, shadow: shadow, aspect: CGFloat(first.width) / CGFloat(first.height))
  }
}

/// The name across the bottom of the card, its stage and its number. Drawn once per name.
@MainActor
enum HoloPlate {
  static let number = "No. 001"
  /// The name sticks out of the card, so the picture is this much bigger than it.
  static let overhang: CGFloat = 1.24

  private static var last: (key: String, image: UIImage)?

  static func image(title: String, stage: String) -> UIImage {
    let key = title + "\n" + stage
    if let last, last.key == key { return last.image }
    let image = draw(title: title, stage: stage)
    last = (key, image)
    return image
  }

  private static func draw(title: String, stage: String) -> UIImage {
    let size = CGSize(width: 1024, height: 1024 / HoloCard.aspect)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
      let context = renderer.cgContext
      let card = size.width / overhang
      let left = (size.width - card) / 2
      let bottom = size.height / 2 + card / HoloCard.aspect / 2
      context.setLineJoin(.round)

      var points = card * 0.24
      let natural = width(of: line(title, .systemFont(ofSize: points, weight: .black)))
      if natural > card { points *= card / natural }
      let name = line(title, .systemFont(ofSize: points, weight: .black))
      let half = width(of: name) / 2
      context.saveGState()
      context.translateBy(x: size.width / 2, y: bottom - card * 0.13)
      context.rotate(by: -0.045)
      context.setStrokeColor(UIColor.black.cgColor)
      context.setLineWidth(points * 0.3)
      paint(name, at: CGPoint(x: -half, y: 0), .stroke, context)
      paint(name, at: CGPoint(x: -half + points * 0.03, y: points * 0.06), .stroke, context)
      context.setFillColor(UIColor(Color.stageYellow).cgColor)
      paint(name, at: CGPoint(x: -half, y: 0), .fill, context)
      context.restoreGState()

      chip(stage, x: left + card * 0.085, isTrailing: false, fill: .white, ink: .black)
      chip(number, x: left + card * 0.915, isTrailing: true, fill: .black, ink: .white)

      func chip(_ text: String, x: CGFloat, isTrailing: Bool, fill: UIColor, ink: UIColor) {
        let heavy = UIFont.systemFont(ofSize: card * 0.062, weight: .heavy)
        let font = heavy.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? heavy
        let words = line(text, font)
        let box = CGSize(width: width(of: words) + card * 0.07, height: card * 0.098)
        let place = CGRect(origin: CGPoint(x: isTrailing ? x - box.width : x, y: bottom - card * 0.1), size: box)
        let capsule = UIBezierPath(roundedRect: place, cornerRadius: box.height / 2)
        capsule.lineWidth = card * 0.013
        fill.setFill()
        capsule.fill()
        UIColor.black.setStroke()
        capsule.stroke()
        context.setFillColor(ink.cgColor)
        paint(words, at: CGPoint(x: place.minX + card * 0.035, y: place.minY + box.height * 0.72), .fill, context)
      }
    }
  }

  nonisolated private static func line(_ text: String, _ font: UIFont) -> CTLine {
    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
      .font: font,
      NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
    ]))
  }

  nonisolated private static func width(of line: CTLine) -> CGFloat {
    CTLineGetTypographicBounds(line, nil, nil, nil)
  }

  nonisolated private static func paint(_ line: CTLine, at point: CGPoint, _ mode: CGTextDrawingMode, _ context: CGContext) {
    context.setTextDrawingMode(mode)
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = point
    CTLineDraw(line, context)
  }
}
