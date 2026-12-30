import ImageIO
import SwiftUI

/// Slim character / speech / HP pieces for the Live Activity.
/// Kept separate from `CharacterCard.swift` so the widget extension stays light.
enum LiveActivityCharacterArt {
  static let home = "CharacterHome"
  static let resting = "CharacterResting1"
  static let rest = "CharacterRest"
  static let restPoses = [rest, "CharacterRest2", "CharacterRest3"]
  static let sessionRestPoseDuration: TimeInterval = 3

  private static var restPoseCursor = 0

  static func nextRestPose() -> String {
    let name = restPoses[restPoseCursor % restPoses.count]
    restPoseCursor += 1
    return name
  }

  /// Pose to show at `date`, matching Workout Session timing.
  static func displayedAsset(
    isResting: Bool,
    logSetPose: String?,
    restPoseStartedAt: Date?,
    at date: Date = .now
  ) -> String {
    guard isResting else { return home }
    if let start = restPoseStartedAt,
       let pose = logSetPose,
       date.timeIntervalSince(start) < sessionRestPoseDuration
    {
      return pose
    }
    return resting
  }
}

enum LiveActivitySpeechLine {
  static let logSetLines = [
    "AW YEAH",
    "HELL YEAH",
    "uuuuuuuuu",
    "AJDSAIJDNC",
    "Let's go!",
    "UFS",
  ]

  static func nextLogSetLine() -> String {
    logSetLines.randomElement() ?? "AW YEAH"
  }
}

struct LiveActivityGIFArt: View {
  var name: String

  var body: some View {
    if let clip = LiveActivityGIFCache.shared.clip(named: name), let first = clip.frames.first {
      TimelineView(.animation(minimumInterval: clip.frameInterval, paused: clip.frames.count < 2)) { context in
        let index = clip.frameIndex(at: context.date.timeIntervalSinceReferenceDate)
        let frame = clip.frames.indices.contains(index) ? clip.frames[index] : first
        Image(decorative: frame, scale: 1, orientation: .up)
          .resizable()
          .scaledToFit()
      }
    } else {
      Color.clear
    }
  }
}

struct LiveActivityHPBar: View {
  /// Sets done, 0...1. Shows what is left, like the bar in the workout.
  var progress: CGFloat
  var barHeight: CGFloat = 88

  private let inset: CGFloat = 3
  private let width: CGFloat = 18
  private var clamped: CGFloat { 1 - min(1, max(0, progress)) }

  var body: some View {
    VStack(spacing: 4) {
      GeometryReader { geo in
        let innerW = max(0, geo.size.width - inset * 2)
        let innerMaxH = max(0, geo.size.height - inset * 2)
        let fillH = innerMaxH * clamped
        let track = RoundedRectangle(cornerRadius: 5, style: .continuous)
        let chip = RoundedRectangle(cornerRadius: 2.5, style: .continuous)

        ZStack(alignment: .bottom) {
          track.fill(Color.black)
          if clamped > 0.001 {
            chip
              .fill(Color.brandYellow)
              .overlay {
                chip.fill(
                  LinearGradient(
                    colors: [.white.opacity(0.5), .clear, .black.opacity(0.12)],
                    startPoint: .top,
                    endPoint: .bottom
                  )
                )
              }
              .frame(width: innerW, height: fillH)
              .padding(.horizontal, inset)
              .padding(.bottom, inset)
          }
        }
        .clipShape(track)
      }
      .frame(width: width, height: barHeight)

      Text("HP")
        .font(.system(size: 9, weight: .black, design: .rounded))
        .tracking(0.6)
        .foregroundStyle(.white)
    }
    .accessibilityLabel("HP \(Int((clamped * 100).rounded())) percent")
  }
}

struct LiveActivitySpeechBubble: View {
  var text: String

  var body: some View {
    VStack(alignment: .leading, spacing: -3) {
      Text(text.replacingOccurrences(of: "\n", with: " "))
        .font(.system(size: 11, weight: .black, design: .rounded))
        .foregroundStyle(.black)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white, in: Capsule())

      LiveActivitySpeechTail()
        .fill(Color.white)
        .frame(width: 10, height: 12)
        .padding(.leading, 12)
        .offset(y: -1)
    }
    .accessibilityLabel(text.replacingOccurrences(of: "\n", with: " "))
  }
}

private struct LiveActivitySpeechTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}

/// Character + speech + HP column for the Live Activity lock screen.
struct LiveActivityCharacterStage: View {
  var showsCharacter: Bool
  var isResting: Bool
  var logSetPose: String?
  var restPoseStartedAt: Date?
  var speechText: String
  var speechToken: Int
  var hp: CGFloat

  @State private var showSpeech = false

  var body: some View {
    Group {
      if showsCharacter {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
          let asset = LiveActivityCharacterArt.displayedAsset(
            isResting: isResting,
            logSetPose: logSetPose,
            restPoseStartedAt: restPoseStartedAt,
            at: context.date
          )
          HStack(alignment: .bottom, spacing: 4) {
            ZStack(alignment: .topTrailing) {
              LiveActivityGIFArt(name: asset)
                .id(asset)
                .frame(width: 86, height: 108)
                .offset(y: 6)

              if showSpeech, !speechText.isEmpty {
                LiveActivitySpeechBubble(text: speechText)
                  .offset(x: 6, y: -2)
                  .transition(.scale(scale: 0.2, anchor: .bottomLeading).combined(with: .opacity))
              }
            }
            .frame(width: 92, height: 112)

            LiveActivityHPBar(progress: hp, barHeight: 86)
              .padding(.bottom, 2)
          }
        }
        .task(id: speechToken) {
          guard speechToken > 0, !speechText.isEmpty else {
            showSpeech = false
            return
          }
          withAnimation(.spring(response: 0.36, dampingFraction: 0.55)) {
            showSpeech = true
          }
          try? await Task.sleep(for: .seconds(2.4))
          withAnimation(.easeOut(duration: 0.2)) {
            showSpeech = false
          }
        }
      }
    }
  }
}

// MARK: - GIF decode (widget-safe TimelineView frames)

private struct LiveActivityGIFClip {
  var frames: [CGImage]
  var delays: [TimeInterval]
  var duration: TimeInterval

  var frameInterval: TimeInterval {
    max(0.05, delays.min() ?? 0.1)
  }

  func frameIndex(at timeline: TimeInterval) -> Int {
    guard frames.count > 1, duration > 0 else { return 0 }
    var remaining = timeline.truncatingRemainder(dividingBy: duration)
    if remaining < 0 { remaining += duration }
    for (index, delay) in delays.enumerated() {
      if remaining < delay { return index }
      remaining -= delay
    }
    return frames.count - 1
  }
}

private final class LiveActivityGIFCache {
  static let shared = LiveActivityGIFCache()
  private var cache: [String: LiveActivityGIFClip] = [:]

  func clip(named name: String) -> LiveActivityGIFClip? {
    if let cached = cache[name] { return cached }
    guard let url = Bundle.main.url(forResource: name, withExtension: "gif")
            ?? Bundle.main.url(forResource: name, withExtension: "GIF"),
          let data = try? Data(contentsOf: url),
          let clip = Self.clip(from: data)
    else { return nil }
    cache[name] = clip
    return clip
  }

  private static func clip(from data: Data) -> LiveActivityGIFClip? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    var frames: [CGImage] = []
    var delays: [TimeInterval] = []
    var duration: Double = 0
    for index in 0..<count {
      guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
      let delay = frameDelay(source: source, index: index)
      // Cap resolution for the widget process.
      frames.append(downscale(cgImage, maxWidth: 280))
      delays.append(delay)
      duration += delay
    }
    guard !frames.isEmpty else { return nil }
    return LiveActivityGIFClip(frames: frames, delays: delays, duration: max(duration, 0.1))
  }

  private static func downscale(_ image: CGImage, maxWidth: Int) -> CGImage {
    guard image.width > maxWidth else { return image }
    let height = max(1, Int((Double(image.height) / Double(image.width)) * Double(maxWidth)))
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
      data: nil,
      width: maxWidth,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return image }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: maxWidth, height: height))
    return context.makeImage() ?? image
  }

  private static func frameDelay(source: CGImageSource, index: Int) -> Double {
    let fallback = 0.1
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
          let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    else { return fallback }
    let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
    let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
    let delay = unclamped ?? clamped ?? fallback
    return delay < 0.02 ? fallback : delay
  }
}
