import CoreMotion
import MetalKit
import SwiftUI
import UIKit

/// What the two glass kettlebells hold.
struct KettlebellContents: Equatable {
  /// 0 to 1.
  var sweat: Double
  /// One pair per workout, oldest first.
  var socks: [SockFilth]
  /// How many pairs fill the glass.
  var socksWhenFull: Double
  /// Where last month ended, engraved on both.
  var mark: Mark?

  struct Mark: Equatable {
    /// "NOV"
    var tag: String
    var sweat: Double
    /// 0 to 1.
    var socks: Double
  }
}

/// Sweat on the left, dirty socks on the right, both moved by the gyroscope.
/// Spans the width of the room and stands on its floor.
struct GlassKettlebells: UIViewRepresentable {
  var contents: KettlebellContents
  /// Height of the room picture behind the glass. Both end at the same floor.
  var roomHeight: CGFloat
  /// Every change shakes that kettlebell.
  var sweatShakes: Int
  var socksShakes: Int
  var isRunning: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeUIView(context: Context) -> KettlebellsView {
    KettlebellsView(sweatShakes: sweatShakes, socksShakes: socksShakes)
  }

  func updateUIView(_ view: KettlebellsView, context: Context) {
    view.roomHeight = roomHeight
    view.reduceMotion = reduceMotion
    view.show(contents)
    view.shake(sweat: sweatShakes, socks: socksShakes)
    view.isRunning = isRunning
  }

  static func dismantleUIView(_ view: KettlebellsView, coordinator: ()) {
    view.isRunning = false
  }
}

// MARK: - View

/// Draws only while something moves. Still glass costs nothing.
final class KettlebellsView: UIView, MTKViewDelegate {
  /// Size of the view on a 390 point wide screen.
  static let designSize = CGSize(width: 390, height: 184)
  /// Each kettlebell with its shadow.
  private static let boxWidth: CGFloat = 180
  /// From the edge of that screen to the middle of a kettlebell.
  private static let sideInset: CGFloat = 68
  private static let floorInset: CGFloat = 24
  private static let headroom: CGFloat = 22
  private static let inkWidth: CGFloat = 1.9
  /// Sharper than the room picture behind it, at less than half the work of a 3x screen.
  private static let pixelsPerPoint: CGFloat = 2
  /// Tilt smaller than this is a hand holding a phone, not somebody playing with it.
  private static let deadZone: Float = 0.01

  var roomHeight: CGFloat = 0 {
    didSet { if roomHeight != oldValue { wake() } }
  }
  var reduceMotion = false {
    didSet { if reduceMotion != oldValue { updateMotion(); wake() } }
  }
  var isRunning = false {
    didSet {
      guard isRunning != oldValue else { return }
      updateMotion()
      if isRunning { wake() } else { canvas.isPaused = true }
    }
  }

  private let canvas = MTKView(frame: .zero)
  private let sweatTape = KettlebellsView.makeTape()
  private let socksTape = KettlebellsView.makeTape()
  private let sweat = KettlebellSimulation(holdsSocks: false, side: 1)
  private let socks = KettlebellSimulation(holdsSocks: true, side: -1)
  private var renderer: KettlebellRenderer?

  private let motion = CMMotionManager()
  private var tilt = SIMD2<Float>.zero
  private var tiltTarget = SIMD2<Float>.zero
  /// How this person usually holds the phone. Leaning back is measured from here.
  private var usualPitch: Float?

  private var contents: KettlebellContents?
  private var sweatShakes: Int
  private var socksShakes: Int
  private var clock: Float = 0
  private var lastFrame: CFTimeInterval?
  private var stillFrames = 0

  init(sweatShakes: Int, socksShakes: Int) {
    self.sweatShakes = sweatShakes
    self.socksShakes = socksShakes
    super.init(frame: .zero)
    isUserInteractionEnabled = false

    canvas.isPaused = true
    canvas.enableSetNeedsDisplay = false
    canvas.autoResizeDrawable = false
    canvas.isOpaque = false
    canvas.backgroundColor = .clear
    canvas.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    canvas.colorPixelFormat = KettlebellRenderer.pixelFormat
    (canvas.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    canvas.delegate = self
    canvas.alpha = 0
    addSubview(canvas)
    addSubview(sweatTape)
    addSubview(socksTape)

    Task { [weak self] in
      guard let kit = await KettlebellKit.shared.value else { return }
      self?.start(with: kit)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func start(with kit: KettlebellKit) {
    canvas.device = kit.device
    renderer = KettlebellRenderer(kit: kit)
    wake()
    UIView.animate(withDuration: 0.25) { self.canvas.alpha = 1 }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard canvas.frame != bounds else { return }
    canvas.frame = bounds
    canvas.drawableSize = CGSize(
      width: (bounds.width * Self.pixelsPerPoint).rounded(),
      height: (bounds.height * Self.pixelsPerPoint).rounded()
    )
    wake()
  }

  // MARK: Contents

  func show(_ next: KettlebellContents) {
    guard next != contents else { return }
    let isFirst = contents == nil
    contents = next
    sweat.level.target = KettlebellShape.level(filledTo: Float(next.sweat))
    sweat.mark.target = next.mark.map { KettlebellShape.level(filledTo: Float($0.sweat)) }
    socks.level.target = KettlebellShape.pileTop(filledTo: Float(Double(next.socks.count) / next.socksWhenFull))
    socks.mark.target = next.mark.map { KettlebellShape.pileTop(filledTo: Float($0.socks)) }
    socks.setSocks(next.socks, whenFull: Float(next.socksWhenFull))
    for tape in [sweatTape, socksTape] {
      tape.text = next.mark?.tag
      tape.isHidden = next.mark == nil
    }
    if !isFirst { sweat.shake(1.6) }
    wake()
  }

  func shake(sweat sweatCount: Int, socks socksCount: Int) {
    if sweatCount != sweatShakes {
      sweatShakes = sweatCount
      sweat.shake(3.2)
      wake()
    }
    if socksCount != socksShakes {
      socksShakes = socksCount
      socks.shake(3.2)
      wake()
    }
  }

  // MARK: Gyroscope

  private func updateMotion() {
    guard isRunning, !reduceMotion else {
      if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
      usualPitch = nil
      tiltTarget = .zero
      return
    }
    guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
    motion.deviceMotionUpdateInterval = 1.0 / 60.0
    motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
      guard let gravity = data?.gravity else { return }
      MainActor.assumeIsolated {
        self?.lean(toward: SIMD3(Float(gravity.x), Float(gravity.y), Float(gravity.z)))
      }
    }
  }

  private func lean(toward gravity: SIMD3<Float>) {
    let upright = hypot(gravity.x, gravity.y)
    // Flat on a table there is no sideways, so the angle fades out instead of spinning.
    let across = atan2(gravity.x, -gravity.y) * min(1, max(0, (upright - 0.1) / 0.25))
    let pitch = atan2(-gravity.z, upright)
    let usual = usualPitch ?? pitch
    usualPitch = usual + (pitch - usual) * 0.004
    let next = SIMD2(min(0.75, max(-0.75, across)), min(0.35, max(-0.35, pitch - usual)))
    guard simd_reduce_max(abs(next - tiltTarget)) > Self.deadZone else { return }
    tiltTarget = next
    wake()
  }

  // MARK: Frames

  private func wake() {
    stillFrames = 0
    guard renderer != nil, isRunning, bounds.width > 0 else { return }
    if reduceMotion {
      settle()
      canvas.isPaused = true
      canvas.draw()
    } else if canvas.isPaused {
      canvas.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
      lastFrame = nil
      canvas.isPaused = false
    }
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    if !view.isPaused { advance() }
    render()
  }

  private func advance() {
    let now = CACurrentMediaTime()
    let elapsed = Float(min(1.0 / 30, max(1.0 / 250, now - (lastFrame ?? now - 1.0 / 60))))
    lastFrame = now
    step(elapsed)

    let isBusy = sweat.isBusy || socks.isBusy || simd_reduce_max(abs(tiltTarget - tilt)) > 0.002
    stillFrames = isBusy ? 0 : stillFrames + 1
    if stillFrames >= 20 { canvas.isPaused = true }
  }

  private func step(_ elapsed: Float) {
    clock += elapsed
    tilt += (tiltTarget - tilt) * min(1, elapsed * 9)
    sweat.step(elapsed, tilt: tilt, clock: clock)
    socks.step(elapsed, tilt: tilt, clock: clock)
  }

  /// Reduce Motion: everything lands where it belongs, in one picture.
  private func settle() {
    tilt = .zero
    for _ in 0..<260 { step(1.0 / 60) }
    sweat.calm()
    socks.calm()
  }

  private func render() {
    guard let renderer, let descriptor = canvas.currentRenderPassDescriptor, let drawable = canvas.currentDrawable
    else { return }
    let pointScale = canvas.drawableSize.width / max(1, bounds.width)
    let unit = (bounds.height - Self.floorInset - Self.headroom) / KettlebellShape.height
    let inset = Self.sideInset * bounds.width / Self.designSize.width
    let frames = [inset, bounds.width - inset].map {
      CGRect(x: $0 - Self.boxWidth / 2, y: 0, width: Self.boxWidth, height: bounds.height)
    }
    // Middle of the box, in kettlebell units above the kettlebell's own middle.
    let centerY = KettlebellShape.floor + Float((bounds.height / 2 - Self.floorInset) / unit)
    let room = CGRect(x: 0, y: bounds.height - roomHeight, width: bounds.width, height: roomHeight)

    let scenes = zip([sweat, socks], frames).map { simulation, frame in
      KettlebellRenderer.Scene(
        simulation: simulation,
        frame: frame,
        room: room,
        unit: unit,
        centerY: centerY,
        inkWidth: Self.inkWidth
      )
    }
    renderer.draw(scenes, tilt: tilt, clock: clock, pointScale: pointScale, into: descriptor, drawable: drawable)

    for (tape, scene) in zip([sweatTape, socksTape], scenes) {
      place(tape, on: scene)
    }
  }

  /// Sticks the month to the glass, a little to the right, where it doesn't cover what's inside.
  private func place(_ tape: UILabel, on scene: KettlebellRenderer.Scene) {
    guard let mark = scene.simulation.mark.value else { return }
    let around: Float = 0.62
    let radius = KettlebellShape.radius(at: mark, around: around)
    let camera = KettlebellRenderer.camera(tilt)
    let angle = around - camera.yaw
    let x = sin(angle) * radius
    let y = cos(camera.pitch) * mark + cos(angle) * sin(camera.pitch) * radius
    tape.transform = .identity
    tape.center = CGPoint(
      x: scene.frame.midX + CGFloat(x) * scene.unit,
      y: scene.frame.midY - CGFloat(y - scene.centerY) * scene.unit
    )
    tape.transform = CGAffineTransform(rotationAngle: CGFloat(-sin(angle) * 14 * .pi / 180))
      .scaledBy(x: CGFloat(0.35 + 0.65 * cos(angle)), y: 1)
  }

  private static func makeTape() -> UILabel {
    let tape = UILabel(frame: CGRect(x: 0, y: 0, width: 34, height: 16))
    let font = UIFont.systemFont(ofSize: 11, weight: .black)
    tape.font = font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 11) } ?? font
    tape.textAlignment = .center
    tape.adjustsFontSizeToFitWidth = true
    tape.textColor = UIColor(red: 0.17, green: 0.14, blue: 0.08, alpha: 1)
    tape.backgroundColor = UIColor(red: 0.92, green: 0.87, blue: 0.72, alpha: 1)
    tape.layer.shadowOpacity = 0.35
    tape.layer.shadowRadius = 1
    tape.layer.shadowOffset = CGSize(width: 0, height: 1)
    tape.isHidden = true
    return tape
  }
}

// MARK: - Shape

/// The same kettlebell the shader draws, for whatever has to happen inside it.
enum KettlebellShape {
  static let wall: Float = 0.145
  /// Bottom of the glass, in kettlebell units.
  static let floor: Float = -0.80
  /// From the floor to the top of the handle.
  static let height: CGFloat = 2.464

  /// The round part, without the handle. Socks stay out of the handle.
  static func body(_ p: SIMD3<Float>) -> Float {
    smoothMax(simd_length(p * SIMD3(1, 1.05, 1)) - 1, floor - p.y, 0.20)
  }

  static func shell(_ p: SIMD3<Float>) -> Float {
    let handle = hypot(roundedBox(SIMD2(p.x, p.y - 0.86), 0.60, 0.36), p.z) - 0.205
    return smoothMin(body(p), handle, 0.22)
  }

  /// Height of the surface when this share of the hollow is full. By volume, so a round glass still tells the truth.
  static func level(filledTo share: Float) -> Float {
    guard share > 0 else { return volume[0].y - 0.1 }
    for (below, above) in zip(volume, volume.dropFirst()) where above.share >= share {
      return below.y + (above.y - below.y) * (share - below.share) / max(1e-6, above.share - below.share)
    }
    return volume[volume.count - 1].y
  }

  /// Where the top of a sock pile lands. Measured by dropping 1 to 36 pairs in and letting them settle.
  static func pileTop(filledTo share: Float) -> Float { -0.36 + 1.18 * min(1, share) }

  /// Cross section of the hollow, seen from the front.
  static let frontArea: Float = {
    var area: Float = 0
    for y in stride(from: Float(-1), through: 1.3, by: 0.03) {
      for x in stride(from: Float(-1), through: 1, by: 0.03) where body(SIMD3(x, y, 0)) < -wall { area += 0.0009 }
    }
    return area
  }()

  /// Distance from the middle to the glass at this height, in the direction `around`.
  static func radius(at y: Float, around: Float) -> Float {
    var radius: Float = 0.2
    while radius < 1.2, shell(SIMD3(sin(around) * radius, y, cos(around) * radius)) < 0 { radius += 0.01 }
    return radius
  }

  private static let volume: [(share: Float, y: Float)] = {
    var rows: [(share: Float, y: Float)] = []
    var total: Float = 0
    for row in 0...60 {
      let y = -0.7 + 2.3 * Float(row) / 60
      for x in stride(from: Float(-1), through: 1, by: 0.06) {
        for z in stride(from: Float(-1), through: 1, by: 0.06) where shell(SIMD3(x, y, z)) < -wall { total += 1 }
      }
      rows.append((total, y))
    }
    return rows.map { ($0.share / total, $0.y) }
  }()

  private static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
    let h = max(k - abs(a - b), 0) / k
    return min(a, b) - h * h * k * 0.25
  }

  private static func smoothMax(_ a: Float, _ b: Float, _ k: Float) -> Float { -smoothMin(-a, -b, k) }

  private static func roundedBox(_ p: SIMD2<Float>, _ halfSize: Float, _ radius: Float) -> Float {
    let q = abs(p) - halfSize + radius
    return min(max(q.x, q.y), 0) + simd_length(simd_max(q, .zero)) - radius
  }
}

// MARK: - Simulation

/// How one kettlebell's insides move: a sloshing surface, or a pile of socks.
@MainActor
final class KettlebellSimulation {
  struct Bubble {
    var position = SIMD3<Float>.zero
    /// 0 when it isn't there.
    var radius: Float = 0
    var speed: Float = 0
  }

  /// A leg, a heel and a toe, held at fixed distances.
  struct Sock {
    var filth: SockFilth
    /// 0 at the back of the pile, 1 at the front.
    var depth: Float
    var points: [Point]
  }

  struct Point {
    var at: SIMD2<Float>
    var was: SIMD2<Float>
  }

  static let bubbleCount = 10
  /// Socks shrink as the best month grows, but only this far. Past it, the pile gets deeper instead.
  private static let smallestSock: Float = 0.55
  /// Leg, heel and toe on the drawing, in sock heights from its middle.
  static let joints: [SIMD2<Float>] = [SIMD2(0.14, 0.27), SIMD2(0.10, -0.12), SIMD2(-0.22, -0.27)]
  private static let links: [(Int, Int, Float)] = [(0, 1), (1, 2), (0, 2)].map {
    ($0.0, $0.1, simd_distance(joints[$0.0], joints[$0.1]))
  }

  let holdsSocks: Bool
  /// Which side the character stands on. 1 is right.
  let side: Float

  private(set) var slope = SIMD2<Float>.zero
  private(set) var energy: Float = 0
  private(set) var foam: Float = 0
  private(set) var wet: Float = 0.2
  private(set) var glow: Float = 0
  private(set) var stink: Float = 0
  private(set) var bubbles = [Bubble](repeating: Bubble(), count: bubbleCount)
  private(set) var socks: [Sock] = []
  /// Height of one sock, in kettlebell units.
  private(set) var sockSize: Float = 0.6
  /// How far socks slide over each other, front to back.
  private var layering: Float = 0.36
  private(set) var isBusy = false

  var level = (value: Float(-1.2), target: Float(-1.2))
  var mark: (value: Float?, target: Float?) = (nil, nil)

  private var velocity = SIMD2<Float>.zero
  private var lastTilt: Float = 0
  /// Seconds since anything pushed the socks. They get sleepy, then stop.
  private var rest: Float = 0

  init(holdsSocks: Bool, side: Float) {
    self.holdsSocks = holdsSocks
    self.side = side
  }

  /// Enough overlap to keep the pile as tall as if the socks had shrunk to fit.
  /// Measured by dropping socks in for best months from 12 to 80 workouts.
  private static func layering(squeeze: Float) -> Float { 0.36 + 3.5 * (squeeze - 1) }

  /// Keeps the pairs that are already in there and drops the others in from the top.
  func setSocks(_ list: [SockFilth], whenFull full: Float) {
    let toxic = Float(list.count { $0 == .toxic })
    stink = list.isEmpty ? 0 : 0.22 + 0.5 * min(1, toxic / 5)
    let fitting = (KettlebellShape.frontArea / max(1, full)).squareRoot() * 1.62
    sockSize = max(fitting, Self.smallestSock)
    layering = Self.layering(squeeze: sockSize / fitting)
    socks = list.enumerated().map { index, filth in
      if index < socks.count {
        var sock = socks[index]
        sock.filth = filth
        return sock
      }
      let angle = Float(index) * 2.4
      let middle = SIMD2(sin(angle) * 0.32, 0.15 + Float(index % 5) * 0.12)
      return Sock(
        filth: filth,
        // Scattered, starting at the front. A single pair would look gloomy at the back.
        depth: Float((index * 7 + 10) % 11) / 10,
        points: Self.joints.map { joint in
          let turned = SIMD2(joint.x * cos(angle) - joint.y * sin(angle), joint.x * sin(angle) + joint.y * cos(angle))
          let at = middle + turned * sockSize
          return Point(at: at, was: at)
        }
      )
    }
    rest = 0
  }

  func shake(_ strength: Float) {
    velocity += SIMD2(strength * side, strength * 0.6)
    foam = min(1, foam + 0.45)
    wet = min(1.1, wet + 0.4)
    glow = 1
    rest = 0
    for i in socks.indices {
      let push = SIMD2(0.016 * sin(Float(i) * 1.9), 0.028 + 0.012 * Float(i % 3))
      for j in socks[i].points.indices { socks[i].points[j].was = socks[i].points[j].at - push }
    }
  }

  /// Stops everything where it is.
  func calm() {
    velocity = .zero
    slope = .zero
    energy = 0
    foam = 0
    glow = 0
    for i in bubbles.indices { bubbles[i].radius = 0 }
  }

  func step(_ elapsed: Float, tilt: SIMD2<Float>, clock: Float) {
    // Underdamped: it swings past level, then settles. Leaning back sends it to the back of the glass.
    let wanted = SIMD2(tan(min(0.75, max(-0.75, tilt.x))), -tilt.y * 0.5)
    velocity += ((wanted - slope) * 34 - velocity * 2.3) * elapsed
    slope += velocity * elapsed

    let speed = min(1, simd_length(velocity) * 0.34)
    energy += (speed - energy) * min(1, elapsed * (speed > energy ? 9 : 1.6))
    foam += (min(1, speed * 1.5) - foam) * min(1, elapsed * (speed * 1.5 > foam ? 3 : 0.55))
    wet += (0.18 - wet) * elapsed * 0.25
    wet = max(wet, min(1, speed * 1.4))
    glow *= exp(-elapsed * 3.4)
    level.value += (level.target - level.value) * min(1, elapsed * 3.2)
    if let from = mark.value, let to = mark.target {
      mark.value = from + (to - from) * min(1, elapsed * 5)
    } else {
      mark.value = mark.target
    }

    if !holdsSocks { stepBubbles(elapsed, clock: clock) }
    let moved = holdsSocks ? stepSocks(elapsed, tilt: tilt.x) : 0

    let isSloshing = abs(velocity.x) + abs(velocity.y) > 0.004 || abs(wanted.x - slope.x) > 0.002 || energy > 0.004
    let isFading = glow > 0.01 || foam > 0.03 || abs(level.target - level.value) > 0.002
    let isMarkMoving = abs((mark.target ?? 0) - (mark.value ?? 0)) > 0.002
    isBusy = isSloshing || isFading || isMarkMoving || moved > 0.0006 || bubbles.contains { $0.radius > 0 }
  }

  private func stepBubbles(_ elapsed: Float, clock: Float) {
    for i in bubbles.indices {
      if bubbles[i].radius > 0 {
        bubbles[i].position.y += bubbles[i].speed * elapsed
        bubbles[i].position.x += sin(clock * 5 + bubbles[i].speed * 40) * elapsed * 0.05
        let surface = level.value + slope.x * bubbles[i].position.x
        if bubbles[i].position.y > surface - bubbles[i].radius { bubbles[i].radius = 0 }
      } else if Float.random(in: 0..<1) < elapsed * (0.02 + energy * 6) {
        let angle = Float.random(in: 0..<(2 * .pi))
        let out = Float.random(in: 0..<0.5)
        bubbles[i] = Bubble(
          position: SIMD3(cos(angle) * out, Float.random(in: -0.6 ... -0.35), sin(angle) * out),
          radius: Float.random(in: 0.022...0.067),
          speed: Float.random(in: 0.35...0.8)
        )
      }
    }
  }

  /// Returns how far the fastest point moved.
  private func stepSocks(_ elapsed: Float, tilt: Float) -> Float {
    rest = glow > 0.3 || abs(tilt - lastTilt) > 0.0005 ? 0 : rest + elapsed
    lastTilt = tilt
    guard !socks.isEmpty, rest < 6 else { return 0 }

    var points = socks.flatMap(\.points)
    let depths = socks.map(\.depth)
    var moved: Float = 0
    for _ in 0..<2 {
      moved = max(moved, tumble(&points, depths: depths, elapsed: elapsed / 2, tilt: tilt))
    }
    for i in socks.indices { socks[i].points = Array(points[i * 3..<i * 3 + 3]) }
    return moved
  }

  /// One Verlet step. Points push each other apart, links hold each sock together, glass keeps them in.
  private func tumble(_ points: inout [Point], depths: [Float], elapsed: Float, tilt: Float) -> Float {
    let radius = sockSize * 0.215
    let keep: Float = rest > 2.5 ? 0.86 : 0.985
    let pull = SIMD2(sin(tilt * 1.5), -cos(tilt * 1.5)) * 7.5 * elapsed * elapsed
    let limit = SIMD2<Float>(repeating: 0.07)

    for i in points.indices {
      let move = simd_clamp((points[i].at - points[i].was) * keep + pull, -limit, limit)
      points[i].was = points[i].at
      points[i].at += move
    }

    for _ in 0..<7 {
      for i in points.indices {
        // The rest of this sock is held by its links.
        for j in stride(from: (i / 3 + 1) * 3, to: points.count, by: 1) {
          // Socks at different depths overlap a little, so the pile looks deep.
          let apart = 2 * radius * max(0, 1 - layering * abs(depths[i / 3] - depths[j / 3]))
          let gap = points[j].at - points[i].at
          let squared = simd_length_squared(gap)
          guard squared < apart * apart else { continue }
          let distance = max(0.001, squared.squareRoot())
          let push = gap * ((apart - distance) / distance * 0.32)
          points[i].at -= push
          points[j].at += push
        }
      }
      for sock in stride(from: 0, to: points.count, by: 3) {
        for (a, b, length) in Self.links {
          let gap = points[sock + b].at - points[sock + a].at
          let distance = max(0.001, simd_length(gap))
          let pull = gap * ((distance - length * sockSize) / distance * 0.5)
          points[sock + a].at += pull
          points[sock + b].at -= pull
        }
      }
      for i in points.indices {
        let p = points[i].at
        let outside = Self.wallDistance(p) + radius * 0.86
        guard outside > 0 else { continue }
        let e: Float = 0.01
        let away = SIMD2(
          Self.wallDistance(p + SIMD2(e, 0)) - Self.wallDistance(p - SIMD2(e, 0)),
          Self.wallDistance(p + SIMD2(0, e)) - Self.wallDistance(p - SIMD2(0, e))
        )
        points[i].at -= away / max(0.0001, simd_length(away)) * outside
        points[i].was += (points[i].at - points[i].was) * 0.22
      }
    }

    var fastest: Float = 0
    for i in points.indices {
      let move = points[i].at - points[i].was
      let distance = simd_length(move)
      if distance < 0.0009 { points[i].was = points[i].at - move * 0.5 }
      fastest = max(fastest, distance)
    }
    return fastest
  }

  private static func wallDistance(_ p: SIMD2<Float>) -> Float {
    KettlebellShape.body(SIMD3(p.x, p.y, 0)) + KettlebellShape.wall
  }
}
