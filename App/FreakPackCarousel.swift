import CoreMotion
import SwiftUI
import UIKit

/// Live knobs for the Freak Pack card. `defaults` matches the shipping card.
struct FreakPackTuning: Codable, Equatable {
  var tiltYMaxDeg: Double
  var tiltXMaxDeg: Double
  var perspective: Double
  var gravityRollRange: Double
  var gravityPitchRange: Double
  /// Spring stiffness k. Tuned so a step matches the old 0.2 low-pass at 40 Hz.
  var springStiffness: Double
  /// Spring damping c. Overdamped so the card does not bounce past the target.
  var springDamping: Double
  var idleWobbleX: Double
  var idleWobbleY: Double
  var idleSpeed: Double
  var cornerRadiusFraction: Double
  var shadowOpacity: Double
  var shadowRadius: Double
  var shadowXFactor: Double
  var shadowYBase: Double
  var shadowYFactor: Double
  var contactOpacity: Double
  var contactRadius: Double
  var foilStrength: Double
  var prismOpacity: Double
  var prismRotationFactor: Double
  var prismOffsetX: Double
  var prismOffsetY: Double
  var prismScale: Double
  var sheenOpacity: Double
  var sheenBaseAngle: Double
  var sheenAngleFactor: Double
  var sheenOffsetX: Double
  var sheenOffsetY: Double
  var glareOpacity: Double
  var glareWidth: Double
  var glareAngle: Double
  var glareOffsetX: Double
  var glareOffsetY: Double
  var rimBaseOpacity: Double
  var rimGain: Double
  var rimWidth: Double
  /// Unlocked card uses the Metal foil. Off restores the blend-mode rectangles.
  var useShaderFoil: Bool
  var foilShaderStrength: Double
  var foilBands: Double
  var foilBandAngle: Double
  var foilSaturation: Double
  var foilLumaInfluence: Double
  var sparkleAmount: Double
  var sparkleDensity: Double
  var glareStrength: Double
  /// Shader streak thickness. Separate from `glareWidth`, which sizes the old rectangle foil.
  var shaderGlareWidth: Double
  /// Full turns in a tap spin. The animation ends on a multiple of 360°.
  var spinTurns: Double
  var spinDuration: Double
  var anticipationDeg: Double
  var overshootDeg: Double
  var popScale: Double
  /// Added to the foil light as `sin(spin) * spinFoilBoost` so the chrome races across the card.
  var spinFoilBoost: Double
  /// Y control of the ease-out bezier `(0.08, sharpness, 0.2, 1)`. Higher is a harder attack.
  var spinCurveSharpness: Double

  static let defaults = FreakPackTuning(
    tiltYMaxDeg: 44.33,
    tiltXMaxDeg: 15.22,
    perspective: 0.587,
    gravityRollRange: 0.3,
    gravityPitchRange: 0.4,
    springStiffness: 395,
    springDamping: 46,
    idleWobbleX: 0.12,
    idleWobbleY: 0.10,
    idleSpeed: 0.6,
    cornerRadiusFraction: 0.0459,
    shadowOpacity: 0.6,
    shadowRadius: 22,
    shadowXFactor: 22,
    shadowYBase: 16,
    shadowYFactor: 14,
    contactOpacity: 0.3,
    contactRadius: 6,
    foilStrength: 0.847,
    prismOpacity: 0.445,
    prismRotationFactor: 22.16,
    prismOffsetX: 1.506,
    prismOffsetY: 0.9,
    prismScale: 2.008,
    sheenOpacity: 0.7,
    sheenBaseAngle: 31.89,
    sheenAngleFactor: 12,
    sheenOffsetX: 0.901,
    sheenOffsetY: 1.2,
    glareOpacity: 0.6,
    glareWidth: 0.982,
    glareAngle: 47.46,
    glareOffsetX: 1.119,
    glareOffsetY: 0.541,
    rimBaseOpacity: 0.6,
    rimGain: 0.328,
    rimWidth: 1.759,
    useShaderFoil: true,
    foilShaderStrength: 0.7,
    foilBands: 2.356,
    foilBandAngle: 79.59,
    foilSaturation: 1.026,
    foilLumaInfluence: 0.724,
    sparkleAmount: 1.686,
    sparkleDensity: 0.420,
    glareStrength: 0.319,
    shaderGlareWidth: 0.210,
    spinTurns: 2,
    spinDuration: 1.5,
    anticipationDeg: 6,
    overshootDeg: 4,
    popScale: 1.06,
    spinFoilBoost: 1,
    spinCurveSharpness: 0.9
  )

  /// Locked foil stays at today's ratio of the unlocked opacity.
  func foilOpacity(unlocked: Bool, unlockedOpacity: Double, lockedRatio: Double) -> Double {
    let base = unlocked ? unlockedOpacity : unlockedOpacity * lockedRatio
    return base * foilStrength
  }

  /// Same card, quieter chrome. Used on the back face during a spin.
  func withFoilScale(_ scale: Double) -> FreakPackTuning {
    var copy = self
    copy.foilStrength *= scale
    copy.foilShaderStrength *= scale
    copy.sparkleAmount *= scale
    copy.glareStrength *= scale
    copy.prismOpacity *= scale
    copy.sheenOpacity *= scale
    copy.glareOpacity *= scale
    return copy
  }
}

/// Persists lab edits. The shipping carousel does not read this; it uses `.defaults`.
@MainActor
final class FreakPackTuningStore: ObservableObject {
  @Published var tuning: FreakPackTuning {
    didSet { persist() }
  }

  private static let key = "freakPackTuning"

  init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
       let saved = try? JSONDecoder().decode(FreakPackTuning.self, from: data) {
      tuning = saved
    } else {
      tuning = .defaults
    }
  }

  func reset() {
    tuning = .defaults
  }

  private func persist() {
    guard let data = try? JSONEncoder().encode(tuning) else { return }
    UserDefaults.standard.set(data, forKey: Self.key)
  }
}

/// Horizontal pack under Evolution. A tap centers the card and opens its detail sheet.
struct FreakPackCarousel: View {
  var name: String

  private struct Slot: Identifiable {
    var id: Int
    var unlocked: Bool
  }

  private static let slots = [
    Slot(id: 0, unlocked: true),
    Slot(id: 1, unlocked: false),
    Slot(id: 2, unlocked: false),
    Slot(id: 3, unlocked: false),
  ]

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var motion = FreakPackMotion()
  @State private var selectedID: Int? = 0
  @State private var detailSlot: Slot?
  @State private var width: CGFloat = 360

  var body: some View {
    let allowsMotion = !reduceMotion
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Freak Pack")
          .font(.system(size: 34, weight: .bold))
          .foregroundStyle(.white)
        Text("Collect them all!")
          .font(.system(size: 20, weight: .regular))
          .foregroundStyle(.white)
      }
      .padding(.horizontal, 16)
      .accessibilityElement(children: .combine)

      ScrollView(.horizontal) {
        HStack(spacing: 18) {
          ForEach(Self.slots) { slot in
            FreakPackCard(
              unlocked: slot.unlocked,
              title: packName,
              roll: allowsMotion ? motion.roll : 0,
              pitch: allowsMotion ? motion.pitch : 0,
              tiltEnabled: allowsMotion,
              onSelect: { focus(slot.id) },
              onSettled: { detailSlot = slot }
            )
            .containerRelativeFrame(.horizontal) { length, _ in
              min(236, max(172, length * 0.64))
            }
            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
              content
                .scaleEffect(allowsMotion ? 1 - abs(phase.value) * 0.08 : 1)
                .opacity(1 - abs(phase.value) * 0.25)
            }
          }
        }
        .scrollTargetLayout()
        .padding(.vertical, 30)
      }
      .scrollTargetBehavior(.viewAligned)
      .scrollPosition(id: $selectedID, anchor: .center)
      .scrollIndicators(.hidden)
      .scrollClipDisabled()
      .contentMargins(.horizontal, 16, for: .scrollContent)
      .frame(height: carouselHeight)

      FreakPackPageDots(count: Self.slots.count, selectedID: selectedID ?? 0, select: focus)
    }
    .padding(.top, 16)
    .padding(.bottom, 14)
    .background(Color.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .buttonStyle(.plain)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .onAppear(perform: updateMotion)
    .onDisappear { motion.stop() }
    .onChange(of: reduceMotion) { _, _ in updateMotion() }
    .sheet(item: $detailSlot) { slot in
      FreakPackDetailSheet(name: packName, unlocked: slot.unlocked)
    }
  }

  private var packName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = trimmed.isEmpty ? CharacterDefaults.name : trimmed
    return raw.uppercased()
  }

  private var cardWidth: CGFloat { min(236, max(172, width * 0.64)) }

  private var carouselHeight: CGFloat { cardWidth * 211 / 157 + 60 }

  private func focus(_ id: Int) {
    withAnimation(.snappy) {
      selectedID = id
    }
  }

  private func updateMotion() {
    if reduceMotion {
      motion.stop()
    } else {
      motion.start()
    }
  }
}

private struct FreakPackDetailSheet: View {
  var name: String
  var unlocked: Bool

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 28) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Character")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(unlocked ? name : "Coming soon")
            .font(.title2.weight(.bold))
        }
        VStack(alignment: .leading, spacing: 6) {
          Text("Author")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text("Placeholder")
            .font(.body)
            .foregroundStyle(.secondary)
        }
        Spacer()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(24)
      .navigationTitle("Freak Pack")
      .navigationBarTitleDisplayMode(.inline)
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }
}

private struct CardSpinPose {
  var angle: Double = 0
  var scale: Double = 1
  var shake: Double = 0
}

private struct FreakPackCard: View {
  var unlocked: Bool
  var title: String
  var roll: CGFloat
  var pitch: CGFloat
  var tiltEnabled: Bool
  var tuning: FreakPackTuning = .defaults
  var onSelect: () -> Void
  var onSettled: () -> Void = {}
  /// Lab increments this to play the spin without a tap.
  var spinRequest: Int = 0

  private enum TapMotion {
    case spin, shake, pulse
  }

  @State private var spinToken = 0
  @State private var tapMotion: TapMotion = .spin
  @State private var spinning = false
  @State private var spinTask: Task<Void, Never>?

  private var anticipationLength: Double { 0.09 }
  private var settleLength: Double { 0.42 }
  private var spinTime: Double { max(0.2, tuning.spinDuration) }
  private var spinLength: Double { anticipationLength + spinTime + settleLength }

  var body: some View {
    KeyframeAnimator(initialValue: CardSpinPose(), trigger: spinToken) { pose in
      Button(action: poke) {
        if tiltEnabled {
          TimelineView(.animation(minimumInterval: 1.0 / 40.0)) { timeline in
            let drift = timeline.date.timeIntervalSinceReferenceDate * tuning.idleSpeed
            tiltedFace(idle: drift, time: timeline.date.timeIntervalSinceReferenceDate, pose: pose)
          }
        } else {
          tiltedFace(idle: 0, time: 0, pose: pose)
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(unlocked ? title : "Coming soon")
    } keyframes: { _ in
      KeyframeTrack(\.angle) {
        switch tapMotion {
        case .spin:
          LinearKeyframe(-max(0, tuning.anticipationDeg), duration: anticipationLength)
          LinearKeyframe(sampledAngle(0.04), duration: spinTime * 0.04)
          LinearKeyframe(sampledAngle(0.08), duration: spinTime * 0.04)
          LinearKeyframe(sampledAngle(0.12), duration: spinTime * 0.04)
          LinearKeyframe(sampledAngle(0.18), duration: spinTime * 0.06)
          LinearKeyframe(sampledAngle(0.26), duration: spinTime * 0.08)
          LinearKeyframe(sampledAngle(0.36), duration: spinTime * 0.10)
          LinearKeyframe(sampledAngle(0.48), duration: spinTime * 0.12)
          LinearKeyframe(sampledAngle(0.62), duration: spinTime * 0.14)
          LinearKeyframe(sampledAngle(0.76), duration: spinTime * 0.14)
          LinearKeyframe(sampledAngle(0.88), duration: spinTime * 0.12)
          LinearKeyframe(overshootAngle, duration: spinTime * 0.12)
          SpringKeyframe(restAngle, duration: settleLength, spring: .smooth(duration: settleLength))
        case .shake:
          LinearKeyframe(0, duration: 0.35)
        case .pulse:
          LinearKeyframe(0, duration: 0.30)
        }
      }
      KeyframeTrack(\.scale) {
        switch tapMotion {
        case .spin:
          CubicKeyframe(max(1, tuning.popScale), duration: 0.15)
          CubicKeyframe(1, duration: max(0.05, spinLength - 0.15))
        case .shake:
          LinearKeyframe(1, duration: 0.35)
        case .pulse:
          CubicKeyframe(1.04, duration: 0.15)
          CubicKeyframe(1, duration: 0.15)
        }
      }
      KeyframeTrack(\.shake) {
        switch tapMotion {
        case .spin:
          LinearKeyframe(0, duration: spinLength)
        case .pulse:
          LinearKeyframe(0, duration: 0.30)
        case .shake:
          let step = 0.35 / 6
          LinearKeyframe(6, duration: step)
          LinearKeyframe(-6, duration: step)
          LinearKeyframe(6, duration: step)
          LinearKeyframe(-6, duration: step)
          LinearKeyframe(6, duration: step)
          LinearKeyframe(0, duration: step)
        }
      }
    }
    .onChange(of: spinRequest) { _, value in
      guard value > 0 else { return }
      begin(tiltEnabled ? .spin : .pulse)
    }
  }

  /// Whole turns, so the card finishes facing the camera.
  private var wholeTurns: Double { max(1, tuning.spinTurns.rounded()) }
  private var restAngle: Double { wholeTurns * 360 }
  private var overshootAngle: Double { restAngle + max(0, tuning.overshootDeg) }

  private func sampledAngle(_ fraction: Double) -> Double {
    let start = -max(0, tuning.anticipationDeg)
    let progress = easeOutProgress(fraction, sharpness: tuning.spinCurveSharpness)
    return start + (overshootAngle - start) * progress
  }

  private func poke() {
    // TODO: a second tap during the spin should add momentum instead of being ignored.
    guard !spinning else { return }
    onSelect()
    let motion: TapMotion = if !tiltEnabled {
      .pulse
    } else if unlocked {
      .spin
    } else {
      .shake
    }
    // Next turn, same path as the lab's Test spin, so the scroll animation
    // doesn't freeze the keyframes. The sheet waits so the spin is visible, then stays behind it.
    Task { @MainActor in
      begin(motion)
    }
    let sheetDelay: Double = motion == .spin ? 1.5 : (motion == .shake ? 0.35 : 0.3)
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(sheetDelay))
      onSettled()
    }
  }

  /// Lab "Test spin" calls this directly, including over a locked card.
  private func begin(_ motion: TapMotion) {
    guard !spinning else { return }
    spinTask?.cancel()
    spinning = true
    tapMotion = motion
    spinToken += 1
    switch motion {
    case .spin, .shake:
      haptic(.rigid, intensity: motion == .spin ? 1 : 0.85)
    case .pulse:
      haptic(.soft, intensity: 0.7)
    }
    let duration: Double
    switch motion {
    case .spin: duration = spinLength
    case .shake: duration = 0.35
    case .pulse: duration = 0.30
    }
    spinTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(duration))
      guard !Task.isCancelled else { return }
      if motion == .spin {
        haptic(.soft, intensity: 0.65)
      }
      spinning = false
    }
  }

  private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    let impact = UIImpactFeedbackGenerator(style: style)
    impact.prepare()
    impact.impactOccurred(intensity: intensity)
  }

  /// Idle shimmer so the foil breathes even when the phone is held still.
  /// Y stays at 0.8× the X phase so the two axes don't lock together.
  private func effectiveLight(idle: Double) -> (x: CGFloat, y: CGFloat) {
    guard tiltEnabled else { return (0, 0) }
    let wobbleX = CGFloat(sin(idle)) * tuning.idleWobbleX
    let wobbleY = CGFloat(cos(idle * 0.8)) * tuning.idleWobbleY
    return (roll + wobbleX, pitch + wobbleY)
  }

  private func tiltedFace(idle: Double, time: TimeInterval, pose: CardSpinPose) -> some View {
    let light = effectiveLight(idle: idle)
    let radians = pose.angle * .pi / 180
    let showingBack = cos(radians) < 0
    let foilX = light.x + CGFloat(sin(radians) * tuning.spinFoilBoost)
    let edge = abs(sin(radians))
    return ZStack {
      FreakPackCardFace(
        unlocked: unlocked,
        title: title,
        lightX: foilX,
        lightY: light.y,
        foilTime: time,
        tuning: tuning
      )
      .opacity(showingBack ? 0 : 1)
      FreakPackCardBack(
        title: title,
        lightX: foilX,
        lightY: light.y,
        foilTime: time,
        tuning: tuning.withFoilScale(0.4)
      )
      .rotation3DEffect(
        .degrees(180),
        axis: (x: 0, y: 1, z: 0),
        perspective: tuning.perspective
      )
      .opacity(showingBack ? 1 : 0)
    }
    .animation(.none, value: showingBack)
    .scaleEffect(pose.scale)
    .rotation3DEffect(
      .degrees(Double(light.x) * tuning.tiltYMaxDeg + pose.angle),
      axis: (x: 0, y: 1, z: 0),
      perspective: tuning.perspective
    )
    .rotation3DEffect(
      .degrees(Double(-light.y) * tuning.tiltXMaxDeg),
      axis: (x: 1, y: 0, z: 0),
      perspective: tuning.perspective
    )
    .shadow(
      color: .black.opacity(tuning.shadowOpacity),
      radius: tuning.shadowRadius * (1 + edge * 0.7),
      x: light.x * -tuning.shadowXFactor + CGFloat(sin(radians)) * tuning.shadowXFactor * 0.45,
      y: tuning.shadowYBase - light.y * tuning.shadowYFactor
    )
    .shadow(color: .black.opacity(tuning.contactOpacity), radius: tuning.contactRadius, y: 4)
    .offset(x: pose.shake)
  }
}

/// Beige back. Rotated 180° on Y by the card so it faces the camera mid-spin, unmirrored.
private struct FreakPackCardBack: View {
  var title: String
  var lightX: CGFloat
  var lightY: CGFloat
  var foilTime: TimeInterval
  var tuning: FreakPackTuning

  private static let frame = Color(freakHex: 0xF4EAD0)
  private static let ink = Color(red: 0.55, green: 0.42, blue: 0.28)

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let radius = size.width * tuning.cornerRadiusFraction
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      let inset = size.width * 0.058

      ZStack {
        Self.frame
          .modifier(FreakPackBaseFoil(
            enabled: tuning.useShaderFoil,
            size: size,
            lightX: lightX,
            lightY: lightY,
            tuning: tuning
          ))
        FreakPackBackPattern()
          .padding(inset)
          .clipShape(RoundedRectangle(cornerRadius: max(4, radius - inset), style: .continuous))
        VStack(spacing: 4) {
          Text("?")
            .font(.system(size: size.width * 0.2, weight: .heavy, design: .rounded))
          Text(title)
            .font(.system(size: size.width * 0.07, weight: .heavy, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, inset)
        .accessibilityHidden(true)
      }
      .clipShape(shape)
      .overlay {
        if tuning.useShaderFoil {
          Rectangle()
            .fill(Color.white)
            .colorEffect(FreakPackShaders.sparkle(
              size: size,
              lightX: lightX,
              lightY: lightY,
              time: foilTime,
              tuning: tuning
            ))
            .blendMode(.plusLighter)
            .clipShape(shape)
            .allowsHitTesting(false)
        } else {
          FreakPackFoil(unlocked: true, lightX: lightX, lightY: lightY, tuning: tuning)
            .clipShape(shape)
            .allowsHitTesting(false)
        }
      }
      .overlay {
        shape
          .strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.75), .clear, .white.opacity(0.12)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            ),
            lineWidth: tuning.rimWidth
          )
          .opacity((tuning.rimBaseOpacity + Double(abs(lightX) + abs(lightY)) * tuning.rimGain) * 0.4)
          .allowsHitTesting(false)
      }
    }
    .aspectRatio(157.0 / 211.0, contentMode: .fit)
  }
}

private struct FreakPackBackPattern: View {
  var body: some View {
    Canvas { context, size in
      let shading = GraphicsContext.Shading.color(Color(red: 0.62, green: 0.50, blue: 0.34).opacity(0.35))
      var path = Path()
      let gap: CGFloat = 8
      var x = -size.height
      while x < size.width {
        path.move(to: CGPoint(x: x, y: size.height))
        path.addLine(to: CGPoint(x: x + size.height, y: 0))
        x += gap
      }
      context.stroke(path, with: shading, lineWidth: 1)
    }
    .background(Color(red: 0.90, green: 0.84, blue: 0.71))
  }
}

private func easeOutProgress(_ x: Double, sharpness: Double) -> Double {
  let y1 = min(max(sharpness, 0.05), 1.15)
  let x1 = 0.08
  let x2 = 0.2
  let y2 = 1.0
  func component(_ u: Double, _ c1: Double, _ c2: Double) -> Double {
    let o = 1 - u
    return 3 * o * o * u * c1 + 3 * o * u * u * c2 + u * u * u
  }
  var lo = 0.0
  var hi = 1.0
  for _ in 0..<24 {
    let mid = (lo + hi) / 2
    if component(mid, x1, x2) < x {
      lo = mid
    } else {
      hi = mid
    }
  }
  return component((lo + hi) / 2, y1, y2)
}

/// The static card art plus the chrome foil. Tilt comes in as `lightX`/`lightY` in -1...1.
private struct FreakPackCardFace: View {
  var unlocked: Bool
  var title: String
  var lightX: CGFloat
  var lightY: CGFloat
  var foilTime: TimeInterval = 0
  var tuning: FreakPackTuning = .defaults

  private static let collected = Color(red: 84 / 255, green: 204 / 255, blue: 251 / 255)
  private static let locked = Color(red: 153 / 255, green: 150 / 255, blue: 149 / 255)

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let radius = size.width * tuning.cornerRadiusFraction
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

      ZStack {
        FreakPackCardBackground(unlocked: unlocked)
          .modifier(FreakPackBaseFoil(
            enabled: unlocked && tuning.useShaderFoil,
            size: size,
            lightX: lightX,
            lightY: lightY,
            tuning: tuning
          ))
          .clipShape(shape)
        artwork
      }
      .overlay {
        if unlocked && tuning.useShaderFoil {
          Rectangle()
            .fill(Color.white)
            .colorEffect(FreakPackShaders.sparkle(
              size: size,
              lightX: lightX,
              lightY: lightY,
              time: foilTime,
              tuning: tuning
            ))
            .blendMode(.plusLighter)
            .clipShape(shape)
            .allowsHitTesting(false)
        } else {
          FreakPackFoil(unlocked: unlocked, lightX: lightX, lightY: lightY, tuning: tuning)
            .clipShape(shape)
            .allowsHitTesting(false)
        }
      }
      .overlay {
        // Rim light catches the top-left edge as the card leans.
        shape
          .strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.75), .clear, .white.opacity(0.12)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            ),
            lineWidth: tuning.rimWidth
          )
          .opacity(tuning.rimBaseOpacity + Double(abs(lightX) + abs(lightY)) * tuning.rimGain)
          .allowsHitTesting(false)
      }
      .overlay(alignment: .bottom) { pill(width: size.width) }
      .overlay(alignment: .topLeading) {
        if unlocked {
          FreakPackSticker(cardWidth: size.width)
        }
      }
    }
    .aspectRatio(157.0 / 211.0, contentMode: .fit)
  }

  @ViewBuilder
  private var artwork: some View {
    if unlocked {
      CharacterGIFArt(name: CharacterArt.resting, fit: true)
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 42)
        .accessibilityHidden(true)
    } else {
      Image("FreakPackMonster")
        .resizable()
        .scaledToFit()
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 46)
        .overlay {
          Image("EvolutionLock")
            .resizable()
            .scaledToFit()
            .frame(width: 46, height: 46)
        }
        .accessibilityHidden(true)
    }
  }

  private func pill(width: CGFloat) -> some View {
    Text(unlocked ? title : "COMING SOON")
      .font(.system(size: width * 0.1, weight: .black))
      .foregroundStyle(.black)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .padding(.horizontal, 14)
      .padding(.vertical, 4)
      .frame(maxWidth: width - 42)
      .background(unlocked ? Self.collected : Self.locked, in: Capsule())
      .padding(.bottom, width * 0.1)
  }
}

/// Shader arguments for the unlocked foil. Kept off any view that hosts the GIF.
private enum FreakPackShaders {
  static func base(size: CGSize, lightX: CGFloat, lightY: CGFloat, tuning: FreakPackTuning) -> Shader {
    ShaderLibrary.default.freakFoilBase(
      .float2(size),
      .float2(CGPoint(x: lightX, y: lightY)),
      .float(tuning.foilShaderStrength),
      .float(tuning.foilBands),
      .float(tuning.foilBandAngle),
      .float(tuning.foilSaturation),
      .float(tuning.foilLumaInfluence)
    )
  }

  static func sparkle(
    size: CGSize,
    lightX: CGFloat,
    lightY: CGFloat,
    time: TimeInterval,
    tuning: FreakPackTuning
  ) -> Shader {
    ShaderLibrary.default.freakFoilSparkle(
      .float2(size),
      .float2(CGPoint(x: lightX, y: lightY)),
      .float(time),
      .float(tuning.sparkleAmount),
      .float(tuning.sparkleDensity),
      .float(tuning.glareStrength),
      .float(tuning.shaderGlareWidth),
      .float(tuning.glareAngle)
    )
  }
}

/// Applies the base foil only to the SwiftUI card art. The GIF is a sibling, not a child.
private struct FreakPackBaseFoil: ViewModifier {
  var enabled: Bool
  var size: CGSize
  var lightX: CGFloat
  var lightY: CGFloat
  var tuning: FreakPackTuning

  func body(content: Content) -> some View {
    if enabled {
      content.colorEffect(FreakPackShaders.base(
        size: size,
        lightX: lightX,
        lightY: lightY,
        tuning: tuning
      ))
    } else {
      content
    }
  }
}

/// SwiftUI-built card art: a beige frame around an inset panel. The panel is a
/// white → `#FFF8C7` radial, a top-down yellow wash, the hand-made halftone PNG,
/// and a hairline border. Locked cards drop the yellow/halftone for flat grays.
private struct FreakPackCardBackground: View {
  var unlocked: Bool

  private static let frameBeige = Color(freakHex: 0xF4EAD0)
  private static let panelYellow = Color(red: 0.969, green: 0.859, blue: 0.396)
  private static let lockedBorder = Color(red: 0.35, green: 0.33, blue: 0.30)

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let inset = w * 0.058
      let border = max(1, w * 0.0068)

      ZStack {
        Self.frameBeige
        panel(border: border)
          .padding(inset)
      }
    }
  }

  @ViewBuilder
  private func panel(border: CGFloat) -> some View {
    if unlocked {
      ZStack {
        // Base white so the radial's transparent center doesn't show the beige frame.
        Color.white

        // Figma radial: center white at 0% opacity → `#FFF8C7` at the edge.
        EllipticalGradient(
          stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: Color(freakHex: 0xFFF8C7), location: 1),
          ],
          center: .center
        )

        // Figma linear wash, top → bottom.
        LinearGradient(
          colors: [.white.opacity(0), Self.panelYellow.opacity(0.32)],
          startPoint: .top,
          endPoint: .bottom
        )

        // Hand-made halftone art. Overlay + clip so it never drives layout.
        Color.clear
          .overlay(alignment: .top) {
            Image("FreakPackHalftone")
              .resizable()
              .scaledToFill()
          }
          .clipped()
      }
      .overlay {
        Rectangle().strokeBorder(.black, lineWidth: border)
      }
    } else {
      EllipticalGradient(
        stops: [
          .init(color: Color(white: 0.86), location: 0),
          .init(color: Color(white: 0.78), location: 1),
        ],
        center: .center
      )
      .overlay {
        Rectangle().strokeBorder(Self.lockedBorder, lineWidth: border)
      }
    }
  }
}

private extension Color {
  /// 0xRRGGBB literal → sRGB color. Unique label to avoid clashing with other hex inits.
  init(freakHex: UInt32, alpha: Double = 1) {
    let r = Double((freakHex >> 16) & 0xFF) / 255
    let g = Double((freakHex >> 8) & 0xFF) / 255
    let b = Double(freakHex & 0xFF) / 255
    self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
  }
}

/// TOPPS-style chrome: prismatic bands, a silver sheen, and a sharp glare streak,
/// all driven by device tilt. Locked cards get a dim, desaturated version.
private struct FreakPackFoil: View {
  var unlocked: Bool
  var lightX: CGFloat
  var lightY: CGFloat
  var tuning: FreakPackTuning = .defaults

  /// Today's locked opacities divided by the unlocked ones.
  private static let lockedPrism = 0.18 / 0.55
  private static let lockedSheen = 0.4 / 0.7
  private static let lockedGlare = 0.25 / 0.6

  private static let prism: [Color] = [
    .clear,
    Color(red: 1, green: 0.2, blue: 0.6),
    Color(red: 1, green: 0.75, blue: 0.1),
    Color(red: 0.2, green: 1, blue: 0.6),
    Color(red: 0.2, green: 0.7, blue: 1),
    Color(red: 0.7, green: 0.3, blue: 1),
    Color(red: 1, green: 0.2, blue: 0.6),
    .clear,
  ]

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let h = geo.size.height
      let span = max(w, h)

      ZStack {
        // Prismatic rainbow bands sliding across the card.
        Rectangle()
          .fill(
            LinearGradient(colors: Self.prism, startPoint: .topLeading, endPoint: .bottomTrailing)
          )
          .frame(width: span * tuning.prismScale, height: span * tuning.prismScale)
          .rotationEffect(.degrees(Double(lightX) * tuning.prismRotationFactor))
          .offset(x: lightX * w * tuning.prismOffsetX, y: lightY * h * tuning.prismOffsetY)
          .blendMode(.overlay)
          .opacity(tuning.foilOpacity(unlocked: unlocked, unlockedOpacity: tuning.prismOpacity, lockedRatio: Self.lockedPrism))

        // Brushed silver sheen for the metal base.
        Rectangle()
          .fill(
            LinearGradient(
              colors: [.white.opacity(0.0), .white.opacity(0.5), .white.opacity(0.0), .black.opacity(0.25)],
              startPoint: .top,
              endPoint: .bottom
            )
          )
          .frame(width: span * tuning.prismScale, height: span * tuning.prismScale)
          .rotationEffect(.degrees(tuning.sheenBaseAngle + Double(lightY) * tuning.sheenAngleFactor))
          .offset(x: lightX * w * tuning.sheenOffsetX, y: lightY * h * tuning.sheenOffsetY)
          .blendMode(.softLight)
          .opacity(tuning.foilOpacity(unlocked: unlocked, unlockedOpacity: tuning.sheenOpacity, lockedRatio: Self.lockedSheen))

        // Sharp specular glare that tracks the light hardest.
        Rectangle()
          .fill(
            LinearGradient(
              colors: [.clear, .white.opacity(0.0), .white.opacity(0.9), .white.opacity(0.0), .clear],
              startPoint: .leading,
              endPoint: .trailing
            )
          )
          .frame(width: span * tuning.glareWidth, height: span * 2.6)
          .rotationEffect(.degrees(tuning.glareAngle))
          .offset(x: lightX * w * tuning.glareOffsetX, y: lightY * h * tuning.glareOffsetY)
          .blendMode(.plusLighter)
          .opacity(tuning.foilOpacity(unlocked: unlocked, unlockedOpacity: tuning.glareOpacity, lockedRatio: Self.lockedGlare))
      }
    }
  }
}

/// Block arrow pointing right. Normalized to its rect, so it scales without blur.
private struct BlockArrow: Shape {
  func path(in r: CGRect) -> Path {
    let w = r.width
    let h = r.height
    var p = Path()
    p.move(to: CGPoint(x: 0, y: h * 0.24))
    p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.24))
    p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.03))
    p.addLine(to: CGPoint(x: w * 0.97, y: h * 0.50))
    p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.97))
    p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.78))
    p.addLine(to: CGPoint(x: 0, y: h * 0.78))
    p.closeSubpath()
    return p
  }
}

private struct FreakPackSticker: View {
  var cardWidth: CGFloat

  private var arrowWidth: CGFloat { cardWidth * 0.42 }
  private var arrowHeight: CGFloat { arrowWidth * 40 / 43 }
  private var lineWidth: CGFloat { max(1, arrowWidth * 0.035) }

  var body: some View {
    BlockArrow()
      .fill(Color(red: 1, green: 1, blue: 0))
      .shadow(color: .black.opacity(0.35), radius: 3, x: 1, y: 2)
      .overlay {
        BlockArrow()
          .stroke(.black, style: StrokeStyle(lineWidth: lineWidth, lineJoin: .miter))
      }
      .overlay(alignment: .leading) {
        VStack(spacing: -4) {
          Text("GOT")
          Text("IT")
        }
        .font(.system(size: arrowWidth * 0.19, weight: .black, design: .rounded))
        .foregroundStyle(.black)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.5)
        .frame(width: arrowWidth * 0.58, height: arrowHeight * 0.54)
      }
      .padding(lineWidth / 2)
      .frame(width: arrowWidth, height: arrowHeight)
      .rotationEffect(.degrees(45))
      .offset(x: -arrowWidth * 0.18, y: -arrowWidth * 0.22)
      .accessibilityHidden(true)
  }
}

private struct FreakPackPageDots: View {
  var count: Int
  var selectedID: Int
  var select: (Int) -> Void

  private static let current = Color(red: 103 / 255, green: 251 / 255, blue: 165 / 255)

  var body: some View {
    HStack(spacing: 8) {
      ForEach(0..<count, id: \.self) { index in
        let selected = index == selectedID
        Button {
          select(index)
        } label: {
          Capsule()
            .fill(selected ? Self.current : Color.white)
            .frame(width: selected ? 22 : 8, height: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Card \(index + 1) of \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .frame(maxWidth: .infinity)
    .animation(.snappy, value: selectedID)
  }
}

/// Gravity, pulled toward the phone by a damped spring.
@MainActor
private final class FreakPackMotion: ObservableObject {
  @Published var roll: CGFloat = 0
  @Published var pitch: CGFloat = 0
  var tuning: FreakPackTuning = .defaults

  private let motion = CMMotionManager()
  private var rollPosition: CGFloat = 0
  private var pitchPosition: CGFloat = 0
  private var rollVelocity: CGFloat = 0
  private var pitchVelocity: CGFloat = 0
  private var lastTick: TimeInterval?
  private var manualRollTarget: CGFloat = 0
  private var manualPitchTarget: CGFloat = 0
  private var lastManualTick: TimeInterval?

  func start() {
    guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
    motion.deviceMotionUpdateInterval = 1.0 / 40.0
    lastTick = nil
    motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
      guard let data else { return }
      let gravity = data.gravity
      let now = data.timestamp
      MainActor.assumeIsolated {
        guard let self else { return }
        let rollRange = CGFloat(max(self.tuning.gravityRollRange, 0.01))
        let pitchRange = CGFloat(max(self.tuning.gravityPitchRange, 0.01))
        let rollTarget = CGFloat(max(-1, min(1, gravity.x / rollRange)))
        let pitchTarget = CGFloat(max(-1, min(1, gravity.z / pitchRange)))
        let dt = self.tickInterval(now: now)
        self.step(&self.rollPosition, velocity: &self.rollVelocity, target: rollTarget, dt: dt)
        self.step(&self.pitchPosition, velocity: &self.pitchVelocity, target: pitchTarget, dt: dt)
        let rollMoved = abs(self.rollPosition - self.roll) > 0.003
        let pitchMoved = abs(self.pitchPosition - self.pitch) > 0.003
        if rollMoved || pitchMoved {
          self.roll = self.rollPosition
          self.pitch = self.pitchPosition
        }
      }
    }
  }

  func stop() {
    guard motion.isDeviceMotionActive else { return }
    motion.stopDeviceMotionUpdates()
    roll = 0
    pitch = 0
    rollPosition = 0
    pitchPosition = 0
    rollVelocity = 0
    pitchVelocity = 0
    lastTick = nil
  }

  /// Drag, auto, and replay drive these targets. The same spring integrates them.
  func setManualTarget(roll: CGFloat, pitch: CGFloat) {
    manualRollTarget = min(1, max(-1, roll))
    manualPitchTarget = min(1, max(-1, pitch))
  }

  func tickManual(now: TimeInterval) {
    let dt: CGFloat
    if let lastManualTick {
      dt = CGFloat(now - lastManualTick)
    } else {
      dt = 1.0 / 40.0
    }
    lastManualTick = now
    let clamped = min(max(dt, 0), 0.05)
    step(&rollPosition, velocity: &rollVelocity, target: manualRollTarget, dt: clamped)
    step(&pitchPosition, velocity: &pitchVelocity, target: manualPitchTarget, dt: clamped)
    publishIfMoved()
  }

  /// Parks the card at an angle with the target back at rest, so the spring returns.
  func kick(roll: CGFloat, pitch: CGFloat) {
    manualRollTarget = 0
    manualPitchTarget = 0
    rollPosition = roll
    pitchPosition = pitch
    rollVelocity = 0
    pitchVelocity = 0
    self.roll = roll
    self.pitch = pitch
    lastManualTick = nil
  }

  private func publishIfMoved() {
    let rollMoved = abs(rollPosition - roll) > 0.003
    let pitchMoved = abs(pitchPosition - pitch) > 0.003
    if rollMoved || pitchMoved {
      roll = rollPosition
      pitch = pitchPosition
    }
  }

  private func tickInterval(now: TimeInterval) -> CGFloat {
    let dt: CGFloat
    if let lastTick {
      dt = CGFloat(now - lastTick)
    } else {
      dt = 1.0 / 40.0
    }
    lastTick = now
    return min(max(dt, 0), 0.05)
  }

  /// Semi-implicit Euler, mass 1. `a = -k (x - target) - c v`.
  private func step(_ position: inout CGFloat, velocity: inout CGFloat, target: CGFloat, dt: CGFloat) {
    let k = CGFloat(tuning.springStiffness)
    let c = CGFloat(tuning.springDamping)
    let stepSize: CGFloat = 1.0 / 120.0
    var remaining = dt
    while remaining > 0 {
      let h = min(stepSize, remaining)
      let acceleration = -k * (position - target) - c * velocity
      velocity += acceleration * h
      position += velocity * h
      remaining -= h
    }
  }
}

#Preview("Freak Pack") {
  FreakPackCarousel(name: "BENSINHO")
    .padding()
    .background(Color(white: 0.08))
    .preferredColorScheme(.dark)
}

#if DEBUG
struct FreakPackLabView: View {
  private enum InputMode: String, CaseIterable, Identifiable {
    case gyro = "Gyro"
    case drag = "Drag"
    case auto = "Auto"
    var id: String { rawValue }
  }

  @StateObject private var store = FreakPackTuningStore()
  @StateObject private var motion = FreakPackMotion()
  @State private var mode: InputMode = .drag
  @State private var unlocked = true
  @State private var copied = ""
  @State private var spinRequest = 0

  var body: some View {
    VStack(spacing: 0) {
      preview
        .frame(maxWidth: .infinity)
        .frame(height: 420)
        .background(Color(white: 0.08))

      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          Picker("Input", selection: $mode) {
            ForEach(InputMode.allCases) { item in
              Text(item.rawValue).tag(item)
            }
          }
          .pickerStyle(.segmented)
          .padding(.horizontal, 16)
          .padding(.top, 12)

          Toggle("Unlocked", isOn: $unlocked)
            .tint(.green)
            .padding(.horizontal, 16)
          Button("Test spin") { spinRequest += 1 }
            .buttonStyle(.bordered)
            .padding(.horizontal, 16)

          group("Card", startsOpen: true) {
            slider("Tilt Y", value: $store.tuning.tiltYMaxDeg, range: 0...45, fallback: FreakPackTuning.defaults.tiltYMaxDeg)
            slider("Tilt X", value: $store.tuning.tiltXMaxDeg, range: 0...45, fallback: FreakPackTuning.defaults.tiltXMaxDeg)
            slider("Perspective", value: $store.tuning.perspective, range: 0.1...1.5, fallback: FreakPackTuning.defaults.perspective)
            slider("Corner radius", value: $store.tuning.cornerRadiusFraction, range: 0...0.2, fallback: FreakPackTuning.defaults.cornerRadiusFraction)
          }
          group("Motion") {
            slider("Gravity roll", value: $store.tuning.gravityRollRange, range: 0.05...1.2, fallback: FreakPackTuning.defaults.gravityRollRange)
            slider("Gravity pitch", value: $store.tuning.gravityPitchRange, range: 0.05...1.2, fallback: FreakPackTuning.defaults.gravityPitchRange)
            slider("Spring stiffness", value: $store.tuning.springStiffness, range: 20...800, fallback: FreakPackTuning.defaults.springStiffness)
            slider("Spring damping", value: $store.tuning.springDamping, range: 2...120, fallback: FreakPackTuning.defaults.springDamping)
            slider("Idle wobble X", value: $store.tuning.idleWobbleX, range: 0...0.6, fallback: FreakPackTuning.defaults.idleWobbleX)
            slider("Idle wobble Y", value: $store.tuning.idleWobbleY, range: 0...0.6, fallback: FreakPackTuning.defaults.idleWobbleY)
            slider("Idle speed", value: $store.tuning.idleSpeed, range: 0...2, fallback: FreakPackTuning.defaults.idleSpeed)
          }
          group("Spin") {
            slider("Turns", value: $store.tuning.spinTurns, range: 1...5, fallback: FreakPackTuning.defaults.spinTurns, step: 1)
            slider("Duration", value: $store.tuning.spinDuration, range: 0.4...3, fallback: FreakPackTuning.defaults.spinDuration)
            slider("Anticipation", value: $store.tuning.anticipationDeg, range: 0...20, fallback: FreakPackTuning.defaults.anticipationDeg)
            slider("Overshoot", value: $store.tuning.overshootDeg, range: 0...20, fallback: FreakPackTuning.defaults.overshootDeg)
            slider("Pop scale", value: $store.tuning.popScale, range: 1...1.2, fallback: FreakPackTuning.defaults.popScale)
            slider("Foil boost", value: $store.tuning.spinFoilBoost, range: 0...2, fallback: FreakPackTuning.defaults.spinFoilBoost)
            slider("Curve sharpness", value: $store.tuning.spinCurveSharpness, range: 0.2...1.15, fallback: FreakPackTuning.defaults.spinCurveSharpness)
          }
          group("Shadow") {
            slider("Opacity", value: $store.tuning.shadowOpacity, range: 0...1, fallback: FreakPackTuning.defaults.shadowOpacity)
            slider("Radius", value: $store.tuning.shadowRadius, range: 0...60, fallback: FreakPackTuning.defaults.shadowRadius)
            slider("X factor", value: $store.tuning.shadowXFactor, range: 0...60, fallback: FreakPackTuning.defaults.shadowXFactor)
            slider("Y base", value: $store.tuning.shadowYBase, range: 0...40, fallback: FreakPackTuning.defaults.shadowYBase)
            slider("Y factor", value: $store.tuning.shadowYFactor, range: 0...40, fallback: FreakPackTuning.defaults.shadowYFactor)
            slider("Contact opacity", value: $store.tuning.contactOpacity, range: 0...1, fallback: FreakPackTuning.defaults.contactOpacity)
            slider("Contact radius", value: $store.tuning.contactRadius, range: 0...30, fallback: FreakPackTuning.defaults.contactRadius)
          }
          group("Foil/Prism") {
            Toggle("Shader foil", isOn: $store.tuning.useShaderFoil)
              .tint(.green)
            slider("Foil strength", value: $store.tuning.foilStrength, range: 0...2, fallback: FreakPackTuning.defaults.foilStrength)
            slider("Prism opacity", value: $store.tuning.prismOpacity, range: 0...1, fallback: FreakPackTuning.defaults.prismOpacity)
            slider("Prism rotation", value: $store.tuning.prismRotationFactor, range: 0...60, fallback: FreakPackTuning.defaults.prismRotationFactor)
            slider("Prism offset X", value: $store.tuning.prismOffsetX, range: 0...3, fallback: FreakPackTuning.defaults.prismOffsetX)
            slider("Prism offset Y", value: $store.tuning.prismOffsetY, range: 0...3, fallback: FreakPackTuning.defaults.prismOffsetY)
            slider("Prism scale", value: $store.tuning.prismScale, range: 1...4, fallback: FreakPackTuning.defaults.prismScale)
            slider("Shader strength", value: $store.tuning.foilShaderStrength, range: 0...1.5, fallback: FreakPackTuning.defaults.foilShaderStrength)
            slider("Bands", value: $store.tuning.foilBands, range: 0.2...8, fallback: FreakPackTuning.defaults.foilBands)
            slider("Band angle", value: $store.tuning.foilBandAngle, range: 0...180, fallback: FreakPackTuning.defaults.foilBandAngle)
            slider("Saturation", value: $store.tuning.foilSaturation, range: 0...1.5, fallback: FreakPackTuning.defaults.foilSaturation)
            slider("Luma influence", value: $store.tuning.foilLumaInfluence, range: 0...1, fallback: FreakPackTuning.defaults.foilLumaInfluence)
          }
          group("Foil/Sheen") {
            slider("Opacity", value: $store.tuning.sheenOpacity, range: 0...1, fallback: FreakPackTuning.defaults.sheenOpacity)
            slider("Base angle", value: $store.tuning.sheenBaseAngle, range: 0...180, fallback: FreakPackTuning.defaults.sheenBaseAngle)
            slider("Angle factor", value: $store.tuning.sheenAngleFactor, range: 0...40, fallback: FreakPackTuning.defaults.sheenAngleFactor)
            slider("Offset X", value: $store.tuning.sheenOffsetX, range: 0...3, fallback: FreakPackTuning.defaults.sheenOffsetX)
            slider("Offset Y", value: $store.tuning.sheenOffsetY, range: 0...3, fallback: FreakPackTuning.defaults.sheenOffsetY)
          }
          group("Foil/Glare") {
            slider("Opacity", value: $store.tuning.glareOpacity, range: 0...1, fallback: FreakPackTuning.defaults.glareOpacity)
            slider("Width", value: $store.tuning.glareWidth, range: 0.1...2, fallback: FreakPackTuning.defaults.glareWidth)
            slider("Angle", value: $store.tuning.glareAngle, range: 0...180, fallback: FreakPackTuning.defaults.glareAngle)
            slider("Offset X", value: $store.tuning.glareOffsetX, range: 0...3, fallback: FreakPackTuning.defaults.glareOffsetX)
            slider("Offset Y", value: $store.tuning.glareOffsetY, range: 0...3, fallback: FreakPackTuning.defaults.glareOffsetY)
            slider("Sparkle", value: $store.tuning.sparkleAmount, range: 0...2, fallback: FreakPackTuning.defaults.sparkleAmount)
            slider("Sparkle density", value: $store.tuning.sparkleDensity, range: 0.01...0.6, fallback: FreakPackTuning.defaults.sparkleDensity)
            slider("Glare strength", value: $store.tuning.glareStrength, range: 0...1.5, fallback: FreakPackTuning.defaults.glareStrength)
            slider("Shader glare width", value: $store.tuning.shaderGlareWidth, range: 0.02...0.6, fallback: FreakPackTuning.defaults.shaderGlareWidth)
          }
          group("Rim light") {
            slider("Base opacity", value: $store.tuning.rimBaseOpacity, range: 0...1, fallback: FreakPackTuning.defaults.rimBaseOpacity)
            slider("Gain", value: $store.tuning.rimGain, range: 0...1, fallback: FreakPackTuning.defaults.rimGain)
            slider("Width", value: $store.tuning.rimWidth, range: 0...4, fallback: FreakPackTuning.defaults.rimWidth)
          }
          Text(copied)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
      }
    }
    .background(Color.black)
    .navigationTitle("Card Lab")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Replay", action: replay)
          .foregroundStyle(.white)
      }
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button("Reset all") { store.reset() }
          .foregroundStyle(.white)
        Button("Copy as Swift", action: copySwift)
          .foregroundStyle(.white)
        Button("Copy JSON", action: copyJSON)
          .foregroundStyle(.white)
      }
    }
    .onAppear {
      motion.tuning = store.tuning
    }
    .onChange(of: store.tuning) { _, newValue in
      motion.tuning = newValue
    }
    .onChange(of: mode) { _, newMode in
      motion.stop()
      if newMode == .gyro {
        motion.start()
      }
    }
    .onDisappear {
      motion.stop()
    }
    .onReceive(Timer.publish(every: 1.0 / 40.0, on: .main, in: .common).autoconnect()) { date in
      guard mode != .gyro else { return }
      let now = date.timeIntervalSinceReferenceDate
      if mode == .auto {
        motion.setManualTarget(
          roll: CGFloat(sin(now * 0.6)),
          pitch: CGFloat(sin(now * 0.4 + 1.2))
        )
      }
      motion.tickManual(now: now)
    }
  }

  private var preview: some View {
    FreakPackCard(
      unlocked: unlocked,
      title: "BENSINHO",
      roll: motion.roll,
      pitch: motion.pitch,
      tiltEnabled: true,
      tuning: store.tuning,
      onSelect: {},
      spinRequest: spinRequest
    )
    .frame(width: 260)
    .contentShape(Rectangle())
    .gesture(drag)
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        guard mode == .drag else { return }
        let x = min(1, max(-1, (value.location.x - 130) / 130))
        let y = min(1, max(-1, (value.location.y - 180) / 180))
        motion.setManualTarget(roll: x, pitch: y)
      }
      .onEnded { _ in
        guard mode == .drag else { return }
        motion.setManualTarget(roll: 0, pitch: 0)
      }
  }

  private func group<Content: View>(_ title: String, startsOpen: Bool = false, @ViewBuilder content: @escaping () -> Content) -> some View {
    LabDisclosure(title: title, startsOpen: startsOpen, content: content)
      .padding(.horizontal, 16)
      .padding(.vertical, 4)
  }

  private func slider(
    _ title: String,
    value: Binding<Double>,
    range: ClosedRange<Double>,
    fallback: Double,
    step: Double? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title)
          .onTapGesture(count: 2) { value.wrappedValue = fallback }
        Spacer()
        Text(labNumber(value.wrappedValue))
          .font(.system(.caption, design: .monospaced))
          .foregroundStyle(.secondary)
      }
      if let step {
        Slider(value: value, in: range, step: step)
      } else {
        Slider(value: value, in: range)
      }
    }
  }

  private func replay() {
    mode = .drag
    motion.stop()
    motion.kick(roll: 1, pitch: -0.85)
  }

  private func copySwift() {
    UIPasteboard.general.string = store.tuning.swiftLiteral
    copied = "Copied Swift."
  }

  private func copyJSON() {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(store.tuning),
          let text = String(data: data, encoding: .utf8) else { return }
    UIPasteboard.general.string = text
    copied = "Copied JSON."
  }
}

private struct LabDisclosure<Content: View>: View {
  var title: String
  @ViewBuilder var content: () -> Content
  @State private var open: Bool

  init(title: String, startsOpen: Bool, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.content = content
    _open = State(initialValue: startsOpen)
  }

  var body: some View {
    DisclosureGroup(title, isExpanded: $open) {
      VStack(alignment: .leading, spacing: 10) {
        content()
      }
      .padding(.top, 8)
    }
  }
}

private extension FreakPackTuning {
  var swiftLiteral: String {
    """
    FreakPackTuning(
      tiltYMaxDeg: \(labLiteral(tiltYMaxDeg)),
      tiltXMaxDeg: \(labLiteral(tiltXMaxDeg)),
      perspective: \(labLiteral(perspective)),
      gravityRollRange: \(labLiteral(gravityRollRange)),
      gravityPitchRange: \(labLiteral(gravityPitchRange)),
      springStiffness: \(labLiteral(springStiffness)),
      springDamping: \(labLiteral(springDamping)),
      idleWobbleX: \(labLiteral(idleWobbleX)),
      idleWobbleY: \(labLiteral(idleWobbleY)),
      idleSpeed: \(labLiteral(idleSpeed)),
      cornerRadiusFraction: \(labLiteral(cornerRadiusFraction)),
      shadowOpacity: \(labLiteral(shadowOpacity)),
      shadowRadius: \(labLiteral(shadowRadius)),
      shadowXFactor: \(labLiteral(shadowXFactor)),
      shadowYBase: \(labLiteral(shadowYBase)),
      shadowYFactor: \(labLiteral(shadowYFactor)),
      contactOpacity: \(labLiteral(contactOpacity)),
      contactRadius: \(labLiteral(contactRadius)),
      foilStrength: \(labLiteral(foilStrength)),
      prismOpacity: \(labLiteral(prismOpacity)),
      prismRotationFactor: \(labLiteral(prismRotationFactor)),
      prismOffsetX: \(labLiteral(prismOffsetX)),
      prismOffsetY: \(labLiteral(prismOffsetY)),
      prismScale: \(labLiteral(prismScale)),
      sheenOpacity: \(labLiteral(sheenOpacity)),
      sheenBaseAngle: \(labLiteral(sheenBaseAngle)),
      sheenAngleFactor: \(labLiteral(sheenAngleFactor)),
      sheenOffsetX: \(labLiteral(sheenOffsetX)),
      sheenOffsetY: \(labLiteral(sheenOffsetY)),
      glareOpacity: \(labLiteral(glareOpacity)),
      glareWidth: \(labLiteral(glareWidth)),
      glareAngle: \(labLiteral(glareAngle)),
      glareOffsetX: \(labLiteral(glareOffsetX)),
      glareOffsetY: \(labLiteral(glareOffsetY)),
      rimBaseOpacity: \(labLiteral(rimBaseOpacity)),
      rimGain: \(labLiteral(rimGain)),
      rimWidth: \(labLiteral(rimWidth)),
      useShaderFoil: \(useShaderFoil ? "true" : "false"),
      foilShaderStrength: \(labLiteral(foilShaderStrength)),
      foilBands: \(labLiteral(foilBands)),
      foilBandAngle: \(labLiteral(foilBandAngle)),
      foilSaturation: \(labLiteral(foilSaturation)),
      foilLumaInfluence: \(labLiteral(foilLumaInfluence)),
      sparkleAmount: \(labLiteral(sparkleAmount)),
      sparkleDensity: \(labLiteral(sparkleDensity)),
      glareStrength: \(labLiteral(glareStrength)),
      shaderGlareWidth: \(labLiteral(shaderGlareWidth)),
      spinTurns: \(labLiteral(spinTurns)),
      spinDuration: \(labLiteral(spinDuration)),
      anticipationDeg: \(labLiteral(anticipationDeg)),
      overshootDeg: \(labLiteral(overshootDeg)),
      popScale: \(labLiteral(popScale)),
      spinFoilBoost: \(labLiteral(spinFoilBoost)),
      spinCurveSharpness: \(labLiteral(spinCurveSharpness))
    )
    """
  }
}

private func labLiteral(_ value: Double) -> String {
  if value == value.rounded() {
    return String(Int(value))
  }
  var text = String(format: "%.4f", value)
  while text.contains("."), text.hasSuffix("0") || text.hasSuffix(".") {
    text.removeLast()
  }
  return text
}

private func labNumber(_ value: Double) -> String {
  labLiteral(value)
}
#endif

