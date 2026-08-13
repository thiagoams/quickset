import ImageIO
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Session HP / later monthly compound. `imageName` is the hook for per-stage GIFs.
struct CharacterProgress: Equatable {
  var completedSets: Int
  var totalSets: Int

  var fraction: Double {
    guard totalSets > 0 else { return 0 }
    return min(1, max(0, Double(completedSets) / Double(totalSets)))
  }

  /// 0...4 buckets — `CharacterSessionN` GIFs, falling back to the latest available stage.
  var stageIndex: Int {
    guard totalSets > 0 else { return 0 }
    return min(4, Int(fraction * 5))
  }

  var imageName: String { CharacterArt.sessionAsset(for: stageIndex) }
}

enum CharacterArt {
  static let placeholder = "CharacterPlaceholder"
  static let rest = "CharacterRest"
  static let restBurstDuration: TimeInterval = 10
  static let watchRestPageDuration: TimeInterval = 5

  static func sessionAsset(for stageIndex: Int) -> String {
    let available = availableSessionGIFs
    for i in stride(from: min(4, max(0, stageIndex)), through: 0, by: -1) {
      let name = "CharacterSession\(i)"
      if available.contains(name) { return name }
    }
    return placeholder
  }

  static func isGIF(_ name: String) -> Bool {
    name.hasPrefix("CharacterSession")
      || name.hasPrefix("CharacterMonth")
      || name == "CharacterCelebrate"
      || name == rest
  }

  static var hasRestGIF: Bool {
    Bundle.main.url(forResource: rest, withExtension: "gif") != nil
  }

  static func restBurstRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: restBurstDuration)
  }

  static func watchRestPageRemaining(since start: Date?) -> TimeInterval? {
    remaining(since: start, duration: watchRestPageDuration)
  }

  private static func remaining(since start: Date?, duration: TimeInterval) -> TimeInterval? {
    guard let start, hasRestGIF else { return nil }
    let value = duration - Date().timeIntervalSince(start)
    return value > 0 ? value : nil
  }

  private static let availableSessionGIFs: Set<String> = {
    var names = Set<String>()
    for i in 0...4 {
      let name = "CharacterSession\(i)"
      if Bundle.main.url(forResource: name, withExtension: "gif") != nil {
        names.insert(name)
      }
    }
    return names
  }()
}

/// Purple session card (iPhone) / compact card (Watch).
struct CharacterProgressCard: View {
  enum Style {
    case phone
    case watch
  }

  var name: String
  var progress: CharacterProgress
  var heartRate: Double?
  var zone: HeartRateZone?
  var style: Style = .phone
  /// Rest start time while the timer is running. Shows the rest GIF for 10s, then the session pose.
  var restStartedAt: Date? = nil

  @State private var showingRestPose = false
  @State private var shownFraction: Double = 0
  /// Gain effects: bar squash, glowing tip and a shimmer sweep across the fill.
  @State private var gainBump = false
  @State private var tipGlow = false
  @State private var shimmer: Double = 1
  @State private var fullPulse = false
  @State private var gainToken = 0

  var body: some View {
    Group {
      switch style {
      case .phone: phoneCard
      case .watch: watchPage
      }
    }
    .task(id: restStartedAt) {
      guard let remaining = CharacterArt.restBurstRemaining(since: restStartedAt) else {
        showingRestPose = false
        return
      }
      showingRestPose = true
      try? await Task.sleep(for: .seconds(remaining))
      showingRestPose = false
    }
    .onAppear {
      shownFraction = progress.fraction
      fullPulse = progress.fraction >= 1
    }
    .onChange(of: progress.fraction) { old, new in
      withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { shownFraction = new }
      fullPulse = new >= 1
      guard new > old else { return }
      playGainEffect()
    }
  }

  private func playGainEffect() {
    gainToken += 1
    let token = gainToken

    withAnimation(.easeOut(duration: 0.1)) {
      gainBump = true
      tipGlow = true
    }
    shimmer = 0
    withAnimation(.easeInOut(duration: 0.75)) { shimmer = 1 }

    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(150))
      guard token == gainToken else { return }
      withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { gainBump = false }
      try? await Task.sleep(for: .milliseconds(350))
      guard token == gainToken else { return }
      withAnimation(.easeOut(duration: 0.35)) { tipGlow = false }
    }
  }

  private var phoneCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      art
        .frame(maxWidth: .infinity)
        .frame(height: 168)

      hpRow

      HStack(alignment: .bottom) {
        identity
        Spacer(minLength: 8)
        bpmBadge
      }
    }
    .padding(14)
    .background(Color.characterPurple, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var watchPage: some View {
    VStack(spacing: 6) {
      art
        .frame(maxWidth: .infinity)
        .frame(height: 78)

      hpRow

      HStack(alignment: .bottom) {
        identity
        Spacer(minLength: 4)
        bpmBadge
      }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 8)
    .background(Color.characterPurple, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var displayedImageName: String {
    showingRestPose ? CharacterArt.rest : progress.imageName
  }

  @ViewBuilder
  private var art: some View {
    Group {
      if CharacterArt.isGIF(displayedImageName) {
        Color.clear
          .overlay {
            AnimatedGIFView(name: displayedImageName)
          }
          .clipped()
      } else if style == .watch {
        Rectangle()
          .fill(Color(white: 0.72))
      } else {
        Image(displayedImageName)
          .resizable()
          .scaledToFill()
          .clipped()
      }
    }
    .clipped()
    .overlay {
      Rectangle()
        .strokeBorder(Color.black, lineWidth: 2)
    }
    .accessibilityLabel(showingRestPose ? "Character resting" : "Character, stage \(progress.stageIndex + 1)")
  }

  private var hpRow: some View {
    let barHeight: CGFloat = 32
    let insetY: CGFloat = 4
    let insetX: CGFloat = 2
    return HStack(spacing: 8) {
      Text("HP")
        .font(.system(size: style == .watch ? 12 : 15, weight: .black))
        .foregroundStyle(.black)
        .scaleEffect(gainBump ? 1.18 : 1)
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.black)
        .frame(height: barHeight)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            let innerWidth = max(0, geo.size.width - insetX * 2)
            let innerHeight = max(0, geo.size.height - insetY * 2)
            hpFill(
              width: max(innerHeight, innerWidth * max(0.04, shownFraction)),
              height: innerHeight
            )
            .padding(.horizontal, insetX)
            .padding(.vertical, insetY)
          }
        }
        .scaleEffect(x: gainBump ? 1.01 : 1, y: gainBump ? 1.14 : 1)
    }
  }

  private func hpFill(width: CGFloat, height: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: 2, style: .continuous)
    let band = max(18, width * 0.28)

    return shape
      .fill(Color.brandYellow)
      .frame(width: width, height: height)
      .overlay {
        // Brighter core so the bar reads like a charged game meter.
        shape
          .fill(
            LinearGradient(
              colors: [.white.opacity(0.55), .clear, .black.opacity(0.12)],
              startPoint: .top,
              endPoint: .bottom
            )
          )
      }
      .overlay(alignment: .trailing) {
        // Glowing head that flares when HP is gained.
        Rectangle()
          .fill(.white)
          .frame(width: tipGlow ? 5 : 2)
          .opacity(tipGlow ? 1 : 0.45)
          .shadow(color: .white.opacity(tipGlow ? 0.9 : 0), radius: 5)
      }
      .overlay {
        // One-shot shimmer sweep on gain.
        LinearGradient(
          colors: [.clear, .white.opacity(0.9), .clear],
          startPoint: .leading,
          endPoint: .trailing
        )
        .frame(width: band)
        .offset(x: (width + band) * (shimmer - 0.5))
        .opacity(shimmer >= 1 ? 0 : 1)
      }
      .overlay {
        shape
          .fill(.white)
          .opacity(fullPulse ? 0.4 : 0)
          .animation(
            fullPulse
              ? .easeInOut(duration: 0.65).repeatForever(autoreverses: true)
              : .easeOut(duration: 0.2),
            value: fullPulse
          )
      }
      .clipShape(shape)
  }

  private var identity: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name.uppercased())
        .font(.system(size: style == .watch ? 13 : 18, weight: .black))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text("\(progress.completedSets)/\(max(progress.totalSets, 0)) SETS")
        .font(.system(size: style == .watch ? 10 : 12, weight: .bold))
        .foregroundStyle(.black.opacity(0.85))
        .lineLimit(1)
    }
  }

  private var bpmBadge: some View {
    let fill = zone?.badgeColor ?? Color.brandYellow
    let ink = zone.map(\.badgeForeground) ?? Color.black
    return HStack(spacing: 4) {
      Image(systemName: "heart.fill")
        .font(.system(size: style == .watch ? 9 : 12, weight: .bold))
      Text("\(bpmText) BPM")
        .font(.qsNumber(style == .watch ? 11 : 14))
        .monospacedDigit()
        .lineLimit(1)
    }
    .foregroundStyle(ink)
    .padding(.horizontal, style == .watch ? 6 : 10)
    .padding(.vertical, style == .watch ? 4 : 7)
    .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
  }

  private var bpmText: String {
    guard let heartRate, heartRate.isFinite, heartRate >= 0 else { return "--" }
    return String(Int(min(heartRate, 300).rounded(.towardZero)))
  }
}

struct CharacterGIFArt: View {
  var name: String

  var body: some View {
    Color.clear
      .overlay {
        AnimatedGIFView(name: name)
      }
      .clipped()
  }
}

private struct CharacterGIFClip {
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

private final class CharacterGIFCache {
  static let shared = CharacterGIFCache()
  private var cache: [String: CharacterGIFClip] = [:]

  func clip(named name: String) -> CharacterGIFClip? {
    if let cached = cache[name] { return cached }
    guard let url = Bundle.main.url(forResource: name, withExtension: "gif"),
          let data = try? Data(contentsOf: url),
          let clip = Self.clip(from: data) else { return nil }
    cache[name] = clip
    return clip
  }

  private static func clip(from data: Data) -> CharacterGIFClip? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    var frames: [CGImage] = []
    var delays: [TimeInterval] = []
    var duration: Double = 0
    for index in 0..<count {
      guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
      let delay = frameDelay(source: source, index: index)
      duration += delay
      frames.append(downscaleIfNeeded(cgImage))
      delays.append(delay)
    }
    guard !frames.isEmpty else { return nil }
    return CharacterGIFClip(frames: frames, delays: delays, duration: max(duration, 0.1))
  }

  private static func downscaleIfNeeded(_ image: CGImage) -> CGImage {
    #if os(watchOS)
    let maxWidth = 240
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
    #else
    return image
    #endif
  }

  private static func frameDelay(source: CGImageSource, index: Int) -> Double {
    let fallback = 0.1
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
          let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
      return fallback
    }
    let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
    let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
    let delay = unclamped ?? clamped ?? fallback
    return delay < 0.02 ? fallback : delay
  }
}

#if os(iOS)
private struct AnimatedGIFView: UIViewRepresentable {
  let name: String

  func makeUIView(context: Context) -> UIImageView {
    let view = UIImageView()
    view.contentMode = .scaleAspectFill
    view.clipsToBounds = true
    view.animationRepeatCount = 0
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    apply(name, to: view)
    return view
  }

  func updateUIView(_ uiView: UIImageView, context: Context) {
    apply(name, to: uiView)
  }

  private func apply(_ name: String, to view: UIImageView) {
    guard view.accessibilityIdentifier != name else { return }
    view.accessibilityIdentifier = name
    guard let clip = CharacterGIFCache.shared.clip(named: name) else {
      view.image = nil
      view.animationImages = nil
      return
    }
    let images = clip.frames.map { UIImage(cgImage: $0) }
    view.image = images.first
    if images.count > 1 {
      view.animationImages = images
      view.animationDuration = clip.duration
      view.startAnimating()
    } else {
      view.animationImages = nil
    }
  }
}
#else
private struct AnimatedGIFView: View {
  let name: String

  var body: some View {
    if let clip = CharacterGIFCache.shared.clip(named: name), let first = clip.frames.first {
      TimelineView(.animation(minimumInterval: clip.frameInterval, paused: clip.frames.count < 2)) { context in
        let index = clip.frameIndex(at: context.date.timeIntervalSinceReferenceDate)
        Image(decorative: clip.frames.indices.contains(index) ? clip.frames[index] : first, scale: 1, orientation: .up)
          .resizable()
          .scaledToFill()
      }
    } else {
      Rectangle()
        .fill(Color(white: 0.72))
    }
  }
}
#endif
