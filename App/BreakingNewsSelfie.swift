import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import Vision

/// Put your head on the body: camera or a photo, then drag and pinch until it fits.
struct NewsSelfieScreen: View {
  var figure: NewsBody
  var onUse: (UIImage) -> Void

  private enum Step {
    case shooting
    case cutting
    case fitting(NewsHead)
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @StateObject private var camera = NewsCamera()
  @State private var step = Step.shooting
  @State private var count: Int?
  @State private var countdown: Task<Void, Never>?
  @State private var picked: PhotosPickerItem?
  @State private var failed = false

  @State private var offset = CGSize.zero
  @State private var zoom = 1.0
  @State private var dragStart: CGSize?
  @State private var zoomStart: Double?

  var body: some View {
    GeometryReader { geo in
      // The head shape is 140 × 190 points in the drawing.
      let panel: CGFloat = 132
      let room = geo.size.height - panel - 84
      let scale = max(0.5, min(geo.size.width * 0.874 / 140, room / 190))
      ZStack(alignment: .top) {
        scene(scale: scale, size: geo.size, top: 84)
        cue.padding(.top, 14)
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
      .contentShape(Rectangle())
      .gesture(fitGesture(scale: scale))
      .overlay(alignment: .bottom) {
        controls
          .frame(maxWidth: .infinity)
          .frame(height: panel, alignment: .top)
          .background(Color.black.ignoresSafeArea())
      }
    }
    .background(Color.black.ignoresSafeArea())
    .foregroundStyle(.white)
    .preferredColorScheme(.dark)
    .task { await camera.start() }
    .onDisappear {
      countdown?.cancel()
      camera.stop()
    }
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
          failed = true
          return
        }
        await prepare(image)
      }
    }
    .alert("That photo would not open", isPresented: $failed) {
      Button("OK", role: .cancel) {}
    }
  }

  // MARK: Scene

  private func scene(scale: CGFloat, size: CGSize, top: CGFloat) -> some View {
    let still = NewsClock(now: .distantPast, start: .distantPast)
    return ZStack(alignment: .topLeading) {
      NewsPicture(name: "market-shelves", width: 504, height: 904)
        .offset(x: -71, y: -108)
      NewsMannequin(figure: figure, face: nil, clock: still, hidesHead: true)
      head
        .frame(width: NewsMannequin.headBox.width, height: NewsMannequin.headBox.height)
        .offset(x: NewsMannequin.headBox.minX, y: NewsMannequin.headBox.minY)
    }
    .frame(width: 362, height: 643, alignment: .topLeading)
    .scaleEffect(scale, anchor: .topLeading)
    // The shape's own top left corner is at 111, 72.
    .offset(x: size.width / 2 - 181 * scale, y: top - 72 * scale)
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .clipped()
  }

  @ViewBuilder
  private var head: some View {
    let shape = NewsHeadShape().offset(x: 40, y: 40)
    ZStack(alignment: .topLeading) {
      switch step {
      case .shooting:
        shape.fill(Color(red: 0.1, green: 0.09, blue: 0.086))
        if camera.state == .live {
          NewsCameraPreview(session: camera.session)
            .frame(width: 140, height: 190)
            .offset(x: 40, y: 40)
            .mask(alignment: .topLeading) { shape }
        } else if camera.state == .waiting {
          ProgressView().frame(width: 220, height: 270)
        }
        guides
      case .cutting:
        shape.fill(Color(red: 0.1, green: 0.09, blue: 0.086))
        ProgressView().frame(width: 220, height: 270)
      case .fitting(let head):
        NewsHeadPicture(head: head, offset: offset, zoom: zoom)
        guides
      }
    }
    .frame(width: 220, height: 240, alignment: .topLeading)
  }

  private var guides: some View {
    Path { path in
      path.move(to: CGPoint(x: 110, y: 46))
      path.addLine(to: CGPoint(x: 110, y: 224))
      path.move(to: CGPoint(x: 46, y: 135))
      path.addLine(to: CGPoint(x: 174, y: 135))
    }
    .stroke(Color.newsYellow, style: StrokeStyle(lineWidth: 1.1, dash: [5, 4]))
    .allowsHitTesting(false)
  }

  private var cue: some View {
    let text: String
    switch step {
    case .cutting: text = "CUTTING YOU OUT"
    case .fitting(let head): text = head.isCutOut ? "DRAG TO FIT" : "FILL THE SHAPE"
    case .shooting:
      switch count {
      case 3: text = "3: SUFFER"
      case 2: text = "2: SUFFER MORE"
      case 1: text = "1: THAT ONE"
      default: text = "SHOW US THE PAIN"
      }
    }
    return NewsType.text(text, size: 42)
      .foregroundStyle(.black)
      .fixedSize()
      .padding(.horizontal, 14)
      .frame(height: 54)
      .background(Color.newsYellow)
      .id(text)
      .transition(.scale(scale: 1.4).combined(with: .opacity))
      .animation(.easeOut(duration: 0.2), value: text)
  }

  // MARK: Controls

  @ViewBuilder
  private var controls: some View {
    switch step {
    case .shooting:
      VStack(spacing: 10) {
        note
        HStack {
          PhotosPicker(selection: $picked, matching: .images) {
            roundIcon("photo.on.rectangle")
          }
          .accessibilityLabel("Pick a photo")
          Spacer()
          Button(action: shoot) {
            Circle()
              .fill(Color.newsRed)
              .padding(9)
              .overlay { Circle().strokeBorder(.white, lineWidth: 5) }
              .frame(width: 80, height: 80)
          }
          .disabled(camera.state != .live || count != nil)
          .opacity(camera.state == .live ? 1 : 0.35)
          .accessibilityLabel("Take the selfie")
          Spacer()
          Button { dismiss() } label: { roundIcon("xmark") }
            .accessibilityLabel("Close the camera")
        }
      }
      .buttonStyle(NewsPress())
      .padding(.horizontal, 34)
      .padding(.top, 12)
    case .cutting:
      Color.clear
    case .fitting(let head):
      VStack(spacing: 12) {
        HStack(spacing: 14) {
          Text("Zoom").font(.system(size: 16, weight: .semibold))
          Slider(value: Binding(get: { zoom }, set: { setZoom($0) }), in: 0.5...4)
            .tint(Color.newsGreen)
        }
        .frame(height: 44)
        HStack(spacing: 10) {
          Button { retake() } label: {
            Text("Retake")
              .font(.system(size: 17, weight: .semibold))
              .frame(width: 104, height: 52)
              .background(Color.newsButton, in: Capsule())
          }
          Button {
            onUse(NewsHeadPicture(head: head, offset: offset, zoom: zoom).drawn())
            dismiss()
          } label: {
            Text("Use this face")
              .font(.system(size: 18, weight: .bold))
              .foregroundStyle(.black)
              .frame(maxWidth: .infinity)
              .frame(height: 52)
              .background(Color.newsGreen, in: Capsule())
          }
        }
        .buttonStyle(NewsPress())
      }
      .padding(.horizontal, 27)
      .padding(.top, 10)
    }
  }

  @ViewBuilder
  private var note: some View {
    let font = Font.system(size: 15, weight: .semibold)
    switch camera.state {
    case .denied:
      HStack(spacing: 6) {
        Text("The camera is off.")
        Button("Open Settings") {
          if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .foregroundStyle(Color.newsGreen)
      }
      .font(font)
    case .missing: Text("No camera here. Pick a photo.").font(font)
    case .waiting: Text("Waiting for the camera").font(font)
    case .live: Text("Put your head on the body").font(font)
    }
  }

  private func roundIcon(_ name: String) -> some View {
    Image(systemName: name)
      .font(.system(size: 20, weight: .semibold))
      .frame(width: 56, height: 56)
      .background(Color.newsButton, in: Circle())
  }

  // MARK: Shoot

  private func shoot() {
    countdown = Task {
      for number in [3, 2, 1] {
        count = number
        UISelectionFeedbackGenerator().newsTick()
        try? await Task.sleep(for: .seconds(0.9))
        guard !Task.isCancelled else { return }
      }
      let photo = await camera.shoot()
      count = nil
      guard !Task.isCancelled else { return }
      if let photo { await prepare(photo) }
    }
  }

  private func prepare(_ image: UIImage) async {
    withAnimation { step = .cutting }
    camera.stop()
    let head = await NewsHead.make(from: image)
    offset = head.startOffset
    zoom = 1
    withAnimation { step = .fitting(head) }
  }

  private func retake() {
    withAnimation { step = .shooting }
    Task { await camera.start() }
  }

  // MARK: Fit

  private var isFitting: Bool {
    if case .fitting = step { return true }
    return false
  }

  private func fitGesture(scale: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 1)
      .onChanged { value in
        guard isFitting else { return }
        let from = dragStart ?? offset
        dragStart = from
        offset = clamped(CGSize(
          width: from.width + value.translation.width / scale,
          height: from.height + value.translation.height / scale
        ))
      }
      .onEnded { _ in dragStart = nil }
      .simultaneously(with: MagnifyGesture()
        .onChanged { value in
          guard isFitting else { return }
          let from = zoomStart ?? zoom
          zoomStart = from
          setZoom(from * value.magnification)
        }
        .onEnded { _ in zoomStart = nil })
  }

  /// Grows from the middle of the shape, not from the middle of the photo.
  private func setZoom(_ new: Double) {
    let new = min(4, max(0.5, new))
    offset = clamped(CGSize(width: offset.width * new / zoom, height: offset.height * new / zoom))
    zoom = new
  }

  /// The photo can go far, but never out of sight.
  private func clamped(_ offset: CGSize) -> CGSize {
    guard case .fitting(let head) = step else { return offset }
    let x = head.size.width * zoom / 2 + 40
    let y = head.size.height * zoom / 2 + 60
    return CGSize(width: min(x, max(-x, offset.width)), height: min(y, max(-y, offset.height)))
  }
}

/// The head drawn in its 220 × 240 box. The same on screen and in the final picture.
private struct NewsHeadPicture: View {
  var head: NewsHead
  var offset: CGSize
  var zoom: Double

  var body: some View {
    let width = head.size.width * zoom
    let height = head.size.height * zoom
    Image(uiImage: head.image)
      .resizable()
      .frame(width: width, height: height)
      .offset(x: 110 - width / 2 + offset.width, y: 135 - height / 2 + offset.height)
      .frame(width: 220, height: 240, alignment: .topLeading)
      .mask(alignment: .topLeading) {
        if head.isCutOut {
          // Only the neck is cut. Hair goes wherever it goes.
          UnevenRoundedRectangle(bottomLeadingRadius: 96, bottomTrailingRadius: 96)
            .frame(width: 220, height: 232)
        } else {
          NewsHeadShape().offset(x: 40, y: 40)
        }
      }
  }

  @MainActor
  func drawn() -> UIImage {
    let renderer = ImageRenderer(content: self)
    renderer.scale = 3
    return renderer.uiImage ?? head.image
  }
}

/// A head seen from the front, 140 × 190.
private struct NewsHeadShape: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    path.move(to: p(70, 0))
    path.addCurve(to: p(137, 70), control1: p(112, 0), control2: p(137, 29))
    path.addCurve(to: p(114, 166), control1: p(137, 112), control2: p(131, 142))
    path.addCurve(to: p(70, 190), control1: p(102, 182), control2: p(86, 190))
    path.addCurve(to: p(26, 166), control1: p(54, 190), control2: p(38, 182))
    path.addCurve(to: p(3, 70), control1: p(9, 142), control2: p(3, 112))
    path.addCurve(to: p(70, 0), control1: p(3, 29), control2: p(28, 0))
    path.closeSubpath()
    return path
  }
}

// MARK: - Cut-out

/// A photo ready to be a head: background gone when the iPhone manages it, and already placed
/// over the shape when it finds a face.
struct NewsHead {
  var image: UIImage
  var isCutOut: Bool
  /// Points in the drawing at zoom 1.
  var size: CGSize
  var startOffset: CGSize

  static func make(from photo: UIImage) async -> NewsHead {
    await Task.detached(priority: .userInitiated) { cut(photo) }.value
  }

  private static func cut(_ photo: UIImage) -> NewsHead {
    let photo = upright(photo)
    guard let source = photo.cgImage else {
      return NewsHead(image: photo, isCutOut: false, size: CGSize(width: 140, height: 190), startOffset: .zero)
    }
    let handler = VNImageRequestHandler(cgImage: source)
    let faces = VNDetectFaceRectanglesRequest()
    try? handler.perform([faces])
    // In a crowd, the biggest face is the one that took the selfie.
    let face = faces.results?.map(\.boundingBox).max { $0.width * $0.height < $1.width * $1.height }

    var picture = CIImage(cgImage: source)
    var isCutOut = hasClearBackground(source)
    if !isCutOut, let person = person(in: handler, source: picture, face: face) {
      picture = person
      isCutOut = true
    }
    // A bit of punch, to sit next to flat paint.
    picture = picture.applyingFilter("CIColorControls", parameters: [
      kCIInputContrastKey: 1.08, kCIInputSaturationKey: 1.15,
    ])
    let extent = CGRect(x: 0, y: 0, width: source.width, height: source.height)
    let image = CIContext().createCGImage(picture, from: extent).map { UIImage(cgImage: $0) } ?? photo

    let width = CGFloat(source.width)
    let height = CGFloat(source.height)
    if let face {
      // Vision's face goes from the forehead to the chin, about 0.74 of a whole head.
      let scale = 190 * 0.74 / (face.height * height)
      let chin = (1 - face.minY) * height
      return NewsHead(
        image: image,
        isCutOut: isCutOut,
        size: CGSize(width: width * scale, height: height * scale),
        startOffset: CGSize(
          width: (width / 2 - face.midX * width) * scale,
          height: (height / 2 - chin) * scale + 91
        )
      )
    }
    let scale = isCutOut ? min(140 / width, 190 / height) : max(140 / width, 190 / height)
    return NewsHead(
      image: image,
      isCutOut: isCutOut,
      size: CGSize(width: width * scale, height: height * scale),
      startOffset: .zero
    )
  }

  private static func person(in handler: VNImageRequestHandler, source: CIImage, face: CGRect?) -> CIImage? {
    let subjects = VNGenerateForegroundInstanceMaskRequest()
    if (try? handler.perform([subjects])) != nil, let found = subjects.results?.first {
      let mine = face.flatMap { instance(at: CGPoint(x: $0.midX, y: 1 - $0.midY), in: found.instanceMask) }
      let wanted = mine.map { IndexSet(integer: $0) } ?? found.allInstances
      if let mask = try? found.generateScaledMaskForImage(forInstances: wanted, from: handler) {
        return masked(source, by: CIImage(cvPixelBuffer: mask))
      }
    }
    let people = VNGeneratePersonSegmentationRequest()
    people.qualityLevel = .accurate
    people.outputPixelFormat = kCVPixelFormatType_OneComponent8
    guard (try? handler.perform([people])) != nil, let mask = people.results?.first?.pixelBuffer else { return nil }
    guard isUseful(mask) else { return nil }
    return masked(source, by: CIImage(cvPixelBuffer: mask))
  }

  /// Which cut-out is under a point. Zero is the background.
  private static func instance(at point: CGPoint, in mask: CVPixelBuffer) -> Int? {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
    let x = min(CVPixelBufferGetWidth(mask) - 1, max(0, Int(point.x * CGFloat(CVPixelBufferGetWidth(mask)))))
    let y = min(CVPixelBufferGetHeight(mask) - 1, max(0, Int(point.y * CGFloat(CVPixelBufferGetHeight(mask)))))
    let label = base.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(mask) + x, as: UInt8.self)
    return label == 0 ? nil : Int(label)
  }

  /// A mask with nobody in it would leave an empty head.
  private static func isUseful(_ mask: CVPixelBuffer) -> Bool {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { return false }
    let (width, height, row) = (
      CVPixelBufferGetWidth(mask), CVPixelBufferGetHeight(mask), CVPixelBufferGetBytesPerRow(mask)
    )
    var seen = 0
    var solid = 0
    for y in stride(from: 0, to: height, by: 8) {
      for x in stride(from: 0, to: width, by: 8) {
        seen += 1
        if base.load(fromByteOffset: y * row + x, as: UInt8.self) > 128 { solid += 1 }
      }
    }
    return seen > 0 && Double(solid) / Double(seen) > 0.03
  }

  private static func masked(_ image: CIImage, by mask: CIImage) -> CIImage {
    let scaled = mask.transformed(by: CGAffineTransform(
      scaleX: image.extent.width / mask.extent.width,
      y: image.extent.height / mask.extent.height
    ))
    return image.applyingFilter("CIBlendWithMask", parameters: [
      kCIInputBackgroundImageKey: CIImage.empty(),
      kCIInputMaskImageKey: scaled,
    ])
  }

  /// A photo that comes already cut out, like a sticker, is used as it is.
  private static func hasClearBackground(_ image: CGImage) -> Bool {
    guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return false }
    let side = 24
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    guard let context = CGContext(
      data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] < 40 }.count > 30
  }

  /// Turns the photo the right way up and keeps it to a size worth cutting.
  private static func upright(_ photo: UIImage) -> UIImage {
    let shrink = min(1, 1600 / max(photo.size.width, photo.size.height))
    let size = CGSize(width: (photo.size.width * shrink).rounded(), height: (photo.size.height * shrink).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      photo.draw(in: CGRect(origin: .zero, size: size))
    }
  }
}

// MARK: - Camera

@MainActor
final class NewsCamera: NSObject, ObservableObject {
  enum State { case waiting, live, denied, missing }

  @Published private(set) var state = State.waiting

  nonisolated(unsafe) let session = AVCaptureSession()
  private nonisolated(unsafe) let output = AVCapturePhotoOutput()
  private let queue = DispatchQueue(label: "news.camera")
  private var isReady = false
  private var waiting: CheckedContinuation<UIImage?, Never>?

  func start() async {
    state = .waiting
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
      state = .missing
      return
    }
    guard await AVCaptureDevice.requestAccess(for: .video) else {
      state = .denied
      return
    }
    if !isReady {
      guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input),
            session.canAddOutput(output)
      else {
        state = .missing
        return
      }
      session.beginConfiguration()
      session.sessionPreset = .photo
      session.addInput(input)
      session.addOutput(output)
      session.commitConfiguration()
      isReady = true
    }
    await withCheckedContinuation { done in
      queue.async { [session] in
        session.startRunning()
        done.resume()
      }
    }
    state = .live
  }

  func stop() {
    waiting?.resume(returning: nil)
    waiting = nil
    queue.async { [session] in
      if session.isRunning { session.stopRunning() }
    }
  }

  func shoot() async -> UIImage? {
    guard state == .live, session.isRunning, waiting == nil else { return nil }
    if let connection = output.connection(with: .video) {
      if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
      // The same way round as the preview.
      if connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
      }
    }
    return await withCheckedContinuation { done in
      waiting = done
      output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }
  }
}

extension NewsCamera: AVCapturePhotoCaptureDelegate {
  nonisolated func photoOutput(
    _ output: AVCapturePhotoOutput,
    didFinishProcessingPhoto photo: AVCapturePhoto,
    error: Error?
  ) {
    let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
    Task { @MainActor in
      waiting?.resume(returning: image)
      waiting = nil
    }
  }
}

private struct NewsCameraPreview: UIViewRepresentable {
  var session: AVCaptureSession

  final class Preview: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var video: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
  }

  func makeUIView(context: Context) -> Preview {
    let view = Preview()
    view.video?.session = session
    view.video?.videoGravity = .resizeAspectFill
    return view
  }

  func updateUIView(_ view: Preview, context: Context) {}
}
