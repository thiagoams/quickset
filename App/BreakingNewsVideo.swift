import AVFoundation
import SwiftUI
import UIKit

/// Turns a card into a video the size of an Instagram story: the opening, then a few seconds still.
@MainActor
enum NewsVideo {
  enum Failure: Error { case couldNotWrite }

  static let size = CGSize(width: 1080, height: 1920)
  private static let fps = 30
  private static let hold = 3.4

  static func make(
    _ kind: NewsCardKind,
    state: NewsState,
    progress: (Double) -> Void
  ) async throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BreakingNews", isDirectory: true)
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent("QuickSet \(kind.title).mp4")

    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: Int(size.width),
      AVVideoHeightKey: Int(size.height),
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 9_000_000],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: Int(size.width),
      kCVPixelBufferHeightKey as String: Int(size.height),
      kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Failure.couldNotWrite }
    writer.startSession(atSourceTime: .zero)

    var state = state
    state.forgetChanges()
    let start = Date(timeIntervalSinceReferenceDate: 0)
    let frames = Int((kind.opening + hold) * Double(fps))
    let renderer = ImageRenderer(content: page(kind, state: state, start: start, second: 0))
    renderer.scale = 1
    renderer.isOpaque = true

    do {
      for frame in 0..<frames {
        try Task.checkCancellation()
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
        try autoreleasepool {
          renderer.content = page(kind, state: state, start: start, second: Double(frame) / Double(fps))
          guard let image = renderer.cgImage, let pool = adaptor.pixelBufferPool,
                let buffer = buffer(from: pool, drawing: image),
                adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
          else { throw writer.error ?? Failure.couldNotWrite }
        }
        if frame.isMultiple(of: 3) { progress(Double(frame + 1) / Double(frames)) }
        await Task.yield()
      }
    } catch {
      writer.cancelWriting()
      throw error
    }
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? Failure.couldNotWrite }
    return url
  }

  private static func page(_ kind: NewsCardKind, state: NewsState, start: Date, second: Double) -> some View {
    NewsCard(kind: kind, state: state, clock: NewsClock(now: start.addingTimeInterval(second), start: start))
      .scaleEffect(size.width / 390)
      .frame(width: size.width, height: size.height)
      .environment(\.colorScheme, .dark)
  }

  private static func buffer(from pool: CVPixelBufferPool, drawing image: CGImage) -> CVPixelBuffer? {
    var made: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let context = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer),
      width: Int(size.width),
      height: Int(size.height),
      bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return nil }
    context.draw(image, in: CGRect(origin: .zero, size: size))
    return buffer
  }
}
