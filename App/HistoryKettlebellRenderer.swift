import MetalKit
import SwiftUI
import UIKit

/// Same layout as `KettlebellUniforms` in HistoryKettlebells.metal.
private struct KettlebellUniforms {
  var pixels: SIMD2<Float>
  var slope: SIMD2<Float>
  var view: SIMD4<Float>
  var lean: SIMD4<Float>
  var roomMap: SIMD4<Float>
  var absorb: SIMD4<Float>
  var unitsPerPixel: Float
  var inkWidth: Float
  var level: Float
  var foam: Float
  var wet: Float
  var time: Float
  var energy: Float
  var mark: Float
  var side: Float
  var glow: Float
  var stink: Float
  var unused: Float = 0
}

/// Same layout as `SockUniforms` in HistoryKettlebells.metal.
private struct SockUniforms {
  var box: SIMD4<Float>
  var turn: SIMD2<Float>
  var toClip: SIMD2<Float>
  var lean: SIMD2<Float>
  var depth: Float
  var unused: Float = 0
}

@MainActor
final class KettlebellRenderer {
  /// One kettlebell and where it goes. Sizes are in points.
  struct Scene {
    var simulation: KettlebellSimulation
    var frame: CGRect
    /// The room picture behind the glass, in the same space as `frame`.
    var room: CGRect
    /// Points per kettlebell unit.
    var unit: CGFloat
    /// Height of the frame's middle, in kettlebell units.
    var centerY: Float
    var inkWidth: CGFloat
  }

  nonisolated static let pixelFormat = MTLPixelFormat.bgra8Unorm
  /// What honey-colored sweat takes out of red, green and blue.
  private static let absorb = SIMD4<Float>(0.07, 0.38, 2.2, 0)

  private let kit: KettlebellKit
  /// The sock pile is drawn flat first, then seen through the glass.
  private var pile: MTLTexture?

  init(kit: KettlebellKit) { self.kit = kit }

  /// The camera looks down a little and moves with the tilt, like a head would.
  static func camera(_ tilt: SIMD2<Float>) -> (pitch: Float, yaw: Float) {
    (-0.25 - tilt.y * 0.24, -tilt.x * 0.34)
  }

  func draw(
    _ scenes: [Scene],
    tilt: SIMD2<Float>,
    clock: Float,
    pointScale: CGFloat,
    into descriptor: MTLRenderPassDescriptor,
    drawable: MTLDrawable
  ) {
    guard let commands = kit.queue.makeCommandBuffer() else { return }
    for scene in scenes where scene.simulation.holdsSocks {
      drawPile(scene, tilt: tilt, pointScale: pointScale, commands: commands)
    }
    if let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) {
      for scene in scenes {
        drawGlass(scene, tilt: tilt, clock: clock, pointScale: pointScale, encoder: encoder)
      }
      encoder.endEncoding()
    }
    commands.present(drawable)
    commands.commit()
  }

  private func drawGlass(
    _ scene: Scene, tilt: SIMD2<Float>, clock: Float, pointScale: CGFloat, encoder: MTLRenderCommandEncoder
  ) {
    let simulation = scene.simulation
    if simulation.holdsSocks, pile == nil { return }
    let pixels = Self.pixels(scene, pointScale)
    let camera = Self.camera(tilt)
    let room = scene.room
    var uniforms = KettlebellUniforms(
      pixels: pixels,
      slope: simulation.slope,
      view: SIMD4(0, scene.centerY, camera.pitch, camera.yaw),
      lean: SIMD4(tilt.x, tilt.y, cos(tilt.x * 0.9), sin(tilt.x * 0.9)),
      roomMap: SIMD4(
        Float((scene.frame.midX - room.minX) / room.width),
        Float((scene.frame.midY - room.minY) / room.height) + scene.centerY * Float(scene.unit / room.height),
        Float(scene.unit / room.width),
        Float(scene.unit / room.height)
      ),
      absorb: Self.absorb,
      unitsPerPixel: Float(1 / (scene.unit * pointScale)),
      inkWidth: Float(scene.inkWidth / scene.unit),
      level: simulation.level.value,
      foam: simulation.foam,
      wet: simulation.wet,
      time: clock,
      energy: simulation.energy,
      mark: simulation.mark.value ?? -9,
      side: simulation.side,
      glow: simulation.glow,
      stink: simulation.stink
    )
    let bubbles = simulation.bubbles.map { SIMD4($0.position, $0.radius) }

    encoder.setRenderPipelineState(simulation.holdsSocks ? kit.socksPipeline : kit.sweatPipeline)
    encoder.setViewport(MTLViewport(
      originX: (scene.frame.minX * pointScale).rounded(),
      originY: (scene.frame.minY * pointScale).rounded(),
      width: Double(pixels.x),
      height: Double(pixels.y),
      znear: 0,
      zfar: 1
    ))
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<KettlebellUniforms>.stride, index: 0)
    encoder.setFragmentBytes(bubbles, length: MemoryLayout<SIMD4<Float>>.stride * bubbles.count, index: 1)
    encoder.setFragmentTexture(kit.room, index: 0)
    if simulation.holdsSocks { encoder.setFragmentTexture(pile, index: 1) }
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
  }

  private func drawPile(_ scene: Scene, tilt: SIMD2<Float>, pointScale: CGFloat, commands: MTLCommandBuffer) {
    let pixels = Self.pixels(scene, pointScale)
    let width = Int(pixels.x), height = Int(pixels.y)
    if pile?.width != width || pile?.height != height {
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false
      )
      descriptor.usage = [.renderTarget, .shaderRead]
      descriptor.storageMode = .private
      pile = kit.device.makeTexture(descriptor: descriptor)
    }

    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = pile
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
    encoder.setRenderPipelineState(kit.sockPipeline)

    let unitsPerPixel = Float(1 / (scene.unit * pointScale))
    let size = scene.simulation.sockSize
    let joints = KettlebellSimulation.joints
    let restAngle = Self.angle(from: joints[2], to: joints[0])
    let restMiddle = (joints[0] + joints[1] + joints[2]) / 3 * size

    for sock in scene.simulation.socks.sorted(by: { $0.depth < $1.depth }) {
      guard let picture = kit.socks[sock.filth] else { continue }
      let angle = Self.angle(from: sock.points[2].at, to: sock.points[0].at) - restAngle
      let turn = SIMD2(cos(angle), sin(angle))
      let middle = (sock.points[0].at + sock.points[1].at + sock.points[2].at) / 3
      let offset = SIMD2(
        restMiddle.x * turn.x - restMiddle.y * turn.y,
        restMiddle.x * turn.y + restMiddle.y * turn.x
      )
      // Front socks slide a little more than the ones behind.
      let parallax = tilt.x * (sock.depth - 0.5) * 0.12
      let half = size * 0.5 * (0.94 + sock.depth * 0.14)
      var uniforms = SockUniforms(
        box: SIMD4(
          middle.x - offset.x + parallax,
          middle.y - offset.y - scene.centerY,
          half * picture.aspect,
          half
        ),
        turn: turn,
        toClip: 2 / (pixels * unitsPerPixel),
        lean: tilt,
        depth: sock.depth
      )
      encoder.setVertexBytes(&uniforms, length: MemoryLayout<SockUniforms>.stride, index: 0)
      encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SockUniforms>.stride, index: 0)
      encoder.setFragmentTexture(picture.art, index: 0)
      encoder.setFragmentTexture(picture.relief, index: 1)
      encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
    encoder.endEncoding()
  }

  private static func pixels(_ scene: Scene, _ pointScale: CGFloat) -> SIMD2<Float> {
    SIMD2(
      Float(max(1, (scene.frame.width * pointScale).rounded())),
      Float(max(1, (scene.frame.height * pointScale).rounded()))
    )
  }

  private static func angle(from a: SIMD2<Float>, to b: SIMD2<Float>) -> Float { atan2(b.y - a.y, b.x - a.x) }
}

// MARK: - Pipelines and pictures

/// Everything that is slow to make. Built once, away from the main thread, then shared.
final class KettlebellKit: @unchecked Sendable {
  struct SockPicture {
    var art: MTLTexture
    /// Which way each spot of the drawing faces.
    var relief: MTLTexture
    /// Width over height, so a redrawn sock keeps its proportions.
    var aspect: Float
  }

  static let shared = Task.detached(priority: .userInitiated) { KettlebellKit() }

  let device: MTLDevice
  let queue: MTLCommandQueue
  let sweatPipeline: MTLRenderPipelineState
  let socksPipeline: MTLRenderPipelineState
  let sockPipeline: MTLRenderPipelineState
  let room: MTLTexture
  let socks: [SockFilth: SockPicture]

  private init?() {
    guard let device = MTLCreateSystemDefaultDevice(),
      let queue = device.makeCommandQueue(),
      let library = device.makeDefaultLibrary(),
      let sweat = Self.glassPipeline(holdsSocks: false, device, library),
      let socks = Self.glassPipeline(holdsSocks: true, device, library),
      let sock = Self.sockPipeline(device, library),
      let roomImage = Bitmap(named: "HistoryRoom", maxHeight: 1024),
      let room = roomImage.texture(device, queue)
    else { return nil }

    self.device = device
    self.queue = queue
    sweatPipeline = sweat
    socksPipeline = socks
    sockPipeline = sock
    self.room = room

    var pictures: [SockFilth: SockPicture] = [:]
    for filth in SockFilth.allCases {
      guard let art = Bitmap(named: filth.imageName, maxHeight: 400)?.texture(device, queue),
        let small = Bitmap(named: filth.imageName, maxHeight: 160),
        let relief = small.stuffed().texture(device, queue)
      else { continue }
      pictures[filth] = SockPicture(art: art, relief: relief, aspect: Float(small.width) / Float(small.height))
    }
    self.socks = pictures
  }

  private static func glassPipeline(
    holdsSocks: Bool, _ device: MTLDevice, _ library: MTLLibrary
  ) -> MTLRenderPipelineState? {
    let constants = MTLFunctionConstantValues()
    var holdsSocks = holdsSocks
    constants.setConstantValue(&holdsSocks, type: .bool, index: 0)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "kettlebellVertex")
    descriptor.fragmentFunction = try? library.makeFunction(name: "kettlebellFragment", constantValues: constants)
    descriptor.colorAttachments[0].pixelFormat = KettlebellRenderer.pixelFormat
    return try? device.makeRenderPipelineState(descriptor: descriptor)
  }

  private static func sockPipeline(_ device: MTLDevice, _ library: MTLLibrary) -> MTLRenderPipelineState? {
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "kettlebellSockVertex")
    descriptor.fragmentFunction = library.makeFunction(name: "kettlebellSockFragment")
    let color = descriptor.colorAttachments[0]
    color?.pixelFormat = KettlebellRenderer.pixelFormat
    color?.isBlendingEnabled = true
    color?.sourceRGBBlendFactor = .one
    color?.sourceAlphaBlendFactor = .one
    color?.destinationRGBBlendFactor = .oneMinusSourceAlpha
    color?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    return try? device.makeRenderPipelineState(descriptor: descriptor)
  }
}

/// Premultiplied RGBA, top row first.
private struct Bitmap {
  var width: Int
  var height: Int
  var bytes: [UInt8]

  init?(named name: String, maxHeight: Int) {
    guard let image = UIImage(named: name)?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    let height = min(maxHeight, image.height)
    let width = max(1, Int((Double(height) * Double(image.width) / Double(image.height)).rounded()))
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { buffer in
      guard let context = CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      context.interpolationQuality = .high
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard isDrawn else { return nil }
    self.width = width
    self.height = height
    self.bytes = bytes
  }

  func texture(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true
    )
    guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
    texture.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4
    )
    guard let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    commands.commit()
    return texture
  }

  /// Puffs the flat drawing up: the middle rises, the edges fall away, and ink becomes a crease.
  /// Returns the directions as colors.
  func stuffed() -> Bitmap {
    let alpha = (0..<width * height).map { Float(bytes[$0 * 4 + 3]) / 255 }
    let near = blurred(blurred(alpha, 4), 4)
    let middle = blurred(blurred(alpha, 11), 11)
    let far = blurred(blurred(alpha, 20), 20)
    var heights = alpha.indices.map { i -> Float in
      let puff = max(0, near[i] * 0.35 + middle[i] * 0.5 + far[i] * 0.45 - 0.32).squareRoot() * alpha[i] * 34
      let light = (Float(bytes[i * 4]) + Float(bytes[i * 4 + 1]) + Float(bytes[i * 4 + 2])) / 765
      return puff - (alpha[i] - light) * 2.2
    }
    heights = blurred(heights, 1)

    var relief = self
    for y in 0..<height {
      for x in 0..<width {
        let across = (heights[y * width + min(width - 1, x + 1)] - heights[y * width + max(0, x - 1)]) / 2
        let down = (heights[min(height - 1, y + 1) * width + x] - heights[max(0, y - 1) * width + x]) / 2
        let n = simd_normalize(SIMD3(-across, down, 1)) * 127.5 + 127.5
        let i = (y * width + x) * 4
        relief.bytes[i] = UInt8(n.x)
        relief.bytes[i + 1] = UInt8(n.y)
        relief.bytes[i + 2] = UInt8(n.z)
        relief.bytes[i + 3] = 255
      }
    }
    return relief
  }

  /// Box blur. Outside the picture counts as empty.
  private func blurred(_ source: [Float], _ radius: Int) -> [Float] {
    let across = slide(source, radius, count: width, step: 1, lines: height, lineStep: width)
    return slide(across, radius, count: height, step: width, lines: width, lineStep: 1)
  }

  private func slide(_ source: [Float], _ radius: Int, count: Int, step: Int, lines: Int, lineStep: Int) -> [Float] {
    var result = source
    for line in 0..<lines {
      let start = line * lineStep
      var sum: Float = 0
      for i in 0..<min(radius, count) { sum += source[start + i * step] }
      for i in 0..<count {
        if i + radius < count { sum += source[start + (i + radius) * step] }
        if i - radius - 1 >= 0 { sum -= source[start + (i - radius - 1) * step] }
        result[start + i * step] = sum / Float(2 * radius + 1)
      }
    }
    return result
  }
}
