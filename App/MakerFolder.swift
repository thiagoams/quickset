import SwiftUI
import UIKit

private enum MakerInfo {
  static let name = "Thiago A.M.S."
  static let role = "Artist & UX designer"
  static let bio = "I make zines. SPREAD THE WORD: READ COMICS, BE AWESOME."
  static let email = "thiagoams3@gmail.com"
  static let mailURL = URL(string: "mailto:\(email)?subject=QuickSet")!
  static let instagramURL = URL(string: "https://www.instagram.com/pizzariadofelix")!
}

/// Bottom of Settings: who made the app. A folder with a photo and a comic sticking out of it.
struct MakerFolder: View {
  @State private var showsDrawing = false
  @State private var readsComic = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private static let cyan = Color(red: 117 / 255, green: 251 / 255, blue: 253 / 255)
  private static let deepCyan = Color(red: 43 / 255, green: 196 / 255, blue: 200 / 255)
  private static let line = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("WHO MADE\nTHIS FUCKING\nSICKO ASS\nAPP?!")
        .font(.system(size: 34, weight: .black))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
        .accessibilityAddTraits(.isHeader)

      folder
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)

      Text("Do you have feedback? Message me!\nIf I beat anxiety, I’ll reply it.")
        .font(.body)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 8)
    }
    .foregroundStyle(.white)
    .fullScreenCover(isPresented: $readsComic) { ComicReader() }
  }

  private var folder: some View {
    ZStack(alignment: .top) {
      FolderBack()
        .fill(Self.deepCyan)
        .stroke(.black, style: Self.line)
        .accessibilityHidden(true)

      HStack(alignment: .top, spacing: 0) {
        Button {
          playImpact(.soft, intensity: 0.7)
          withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.25)) { showsDrawing.toggle() }
        } label: {
          MakerPhoto(angle: showsDrawing ? 180 : 0)
        }
        .rotationEffect(.degrees(-7))
        .padding(.top, 34)
        .accessibilityLabel(showsDrawing ? "Drawing of \(MakerInfo.name)" : "Photo of \(MakerInfo.name)")
        .accessibilityHint("Turns it over")

        Spacer(minLength: 0)

        Button { readsComic = true } label: { comic }
          .rotationEffect(.degrees(5))
          .padding(.top, 6)
          .accessibilityLabel("Read the comic")
      }
      .buttonStyle(.plain)
      .padding(.leading, 20)
      .padding(.trailing, 24)

      front
        .padding(.top, 250)
    }
  }

  private var comic: some View {
    Image("MakerComic")
      .resizable()
      .frame(width: 158, height: 239)
      .padding(5)
      .background(.white, in: .rect(cornerRadius: 3))
      .overlay(alignment: .top) {
        Text("Read")
          .font(.system(size: 16, weight: .bold))
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .frame(height: 36)
          .background(.black, in: .capsule)
          .padding(.top, 158)
      }
      .compositingGroup()
      .shadow(color: .black.opacity(0.4), radius: 6, y: 5)
      .contentShape(.rect)
  }

  private var front: some View {
    let links = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))
    return VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 0) {
        Text(MakerInfo.name)
          .font(.title.weight(.heavy))
        Text(MakerInfo.role)
          .font(.callout.weight(.semibold))
        Text(MakerInfo.bio)
          .font(.subheadline)
          .padding(.top, 7)
      }
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)

      links {
        link("Say hi", icon: "envelope", ink: Self.cyan, fill: .black, url: MakerInfo.mailURL)
          .contextMenu {
            Button("Copy email", systemImage: "doc.on.doc") { UIPasteboard.general.string = MakerInfo.email }
          }
        link("Instagram", icon: "camera", ink: .black, fill: .white, url: MakerInfo.instagramURL)
      }
    }
    .foregroundStyle(.black)
    .padding(EdgeInsets(top: 22, leading: 38, bottom: 34, trailing: 38))
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      FolderFront()
        .fill(Self.cyan)
        .stroke(.black, style: Self.line)
        .overlay { FolderShine().stroke(.white, style: Self.line) }
        .accessibilityHidden(true)
    }
  }

  private func link(_ title: String, icon: String, ink: Color, fill: Color, url: URL) -> some View {
    Link(destination: url) {
      Label(title, systemImage: icon)
        .labelIconToTitleSpacing(8)
        .font(.callout.bold())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(ink)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(fill, in: .capsule)
        .contentShape(.capsule)
    }
    .buttonStyle(.plain)
  }
}

/// The photo on one side, the drawing on the other. Animatable, so the sides swap edge-on.
private struct MakerPhoto: View, Animatable {
  var angle: Double

  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  var body: some View {
    let isBack = cos(angle * .pi / 180) < 0
    Image(isBack ? "MakerIllustration" : "MakerPortrait")
      .resizable()
      .scaledToFill()
      .frame(width: 164, height: 164)
      .clipped()
      .scaleEffect(x: isBack ? -1 : 1)
      .padding(EdgeInsets(top: 9, leading: 9, bottom: 33, trailing: 9))
      .background(.white, in: .rect(cornerRadius: 4))
      .contentShape(.rect)
      .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
  }
}

// MARK: - Folder

/// Drawn 402 points wide. Wider or narrower stretches it, taller only moves the bottom.
private struct FolderPen {
  var path = Path()
  let stretch: CGFloat
  let drop: CGFloat

  init(_ rect: CGRect, height: CGFloat) {
    stretch = rect.width / 402
    drop = rect.height - height
  }

  private func point(_ x: CGFloat, _ y: CGFloat, _ isLow: Bool) -> CGPoint {
    CGPoint(x: x * stretch, y: y + (isLow ? drop : 0))
  }

  mutating func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: point(x, y, false)) }
  mutating func line(_ x: CGFloat, _ y: CGFloat, low: Bool = false) { path.addLine(to: point(x, y, low)) }
  mutating func curve(
    _ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat, low: Bool = false
  ) {
    path.addCurve(to: point(x, y, low), control1: point(ax, ay, low), control2: point(bx, by, low))
  }
}

private struct FolderBack: Shape {
  func path(in rect: CGRect) -> Path {
    var pen = FolderPen(rect, height: 482)
    pen.move(19, 214)
    pen.curve(18, 192, 24, 184, 44, 183)
    pen.line(362, 181)
    pen.curve(378, 181, 384, 189, 384, 204)
    pen.line(386, 440, low: true)
    pen.line(18, 444, low: true)
    pen.path.closeSubpath()
    return pen.path
  }
}

/// The tab stands above the top edge.
private struct FolderFront: Shape {
  func path(in rect: CGRect) -> Path {
    var pen = FolderPen(rect, height: 230)
    pen.move(11, 26)
    pen.curve(10, -14, 12, -25, 30, -26)
    pen.line(142, -27)
    pen.curve(158, -27, 161, -20, 166, -9)
    pen.curve(171, 2, 176, 5, 190, 5)
    pen.line(368, 3)
    pen.curve(386, 3, 392, 10, 391, 26)
    pen.line(384, 198, low: true)
    pen.curve(383, 216, 376, 224, 358, 224, low: true)
    pen.line(42, 226, low: true)
    pen.curve(24, 226, 19, 218, 18, 202, low: true)
    pen.path.closeSubpath()
    return pen.path
  }
}

private struct FolderShine: Shape {
  func path(in rect: CGRect) -> Path {
    var pen = FolderPen(rect, height: 230)
    pen.move(22, -2)
    pen.curve(22, -12, 25, -15, 34, -15)
    pen.line(138, -16)
    return pen.path
  }
}

// MARK: - Comic

/// The whole page first. Tap a panel to read it up close, then keep going.
private struct ComicReader: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// 0 is the whole page.
  @State private var step = 0

  private static let page = CGSize(width: 648, height: 980)
  /// In reading order, measured on a page of that size.
  private static let panels = [
    CGRect(x: 155, y: 8, width: 350, height: 316),
    CGRect(x: 10, y: 324, width: 314, height: 322),
    CGRect(x: 324, y: 318, width: 310, height: 328),
    CGRect(x: 8, y: 646, width: 316, height: 318),
    CGRect(x: 326, y: 644, width: 314, height: 326),
  ]

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Text("It’s not easy being a fly.")
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        round("Close the comic", "xmark") { dismiss() }
      }
      .padding(.horizontal, 16)

      GeometryReader { geo in
        page(in: geo.size)
      }
      .padding(.horizontal, 8)

      HStack {
        round("Previous panel", "chevron.left") { go(step - 1) }
          .disabled(step == 0)
        Spacer()
        Button { go(0) } label: {
          Text(step == 0 ? "Whole page" : "\(step) of \(Self.panels.count)")
            .font(.system(.headline, design: .rounded))
            .frame(minHeight: 48)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the whole page")
        Spacer()
        round("Next panel", "chevron.right", action: next)
      }
      .padding(.horizontal, 16)
    }
    .padding(.vertical, 8)
    .foregroundStyle(.white)
    .background(Color.black.ignoresSafeArea())
    .background { LightStatusBar() }
    .preferredColorScheme(.dark)
    .accessibilityAction(.escape) { dismiss() }
  }

  private func page(in size: CGSize) -> some View {
    let whole = CGRect(origin: .zero, size: Self.page)
    let shown = step == 0 ? whole : Self.panels[step - 1]
    let scale = max(0.01, min(size.width / shown.width, size.height / shown.height))
    return Image("MakerComic")
      .resizable()
      .clipShape(PagePart(part: shown, page: Self.page))
      .frame(width: Self.page.width * scale, height: Self.page.height * scale)
      .contentShape(.rect)
      .onTapGesture { place in
        guard step == 0 else { return next() }
        let point = CGPoint(x: place.x / scale, y: place.y / scale)
        go((Self.panels.firstIndex { $0.contains(point) } ?? 0) + 1)
      }
      .offset(
        x: size.width / 2 - shown.midX * scale,
        y: size.height / 2 - shown.midY * scale
      )
      .frame(width: size.width, height: size.height, alignment: .topLeading)
      .contentShape(.rect)
      .gesture(DragGesture(minimumDistance: 24).onEnded { drag in
        guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
        if drag.translation.width < 0 { next() } else { go(step - 1) }
      })
      .accessibilityElement()
      .accessibilityLabel(step == 0 ? "Comic page" : "Panel \(step) of \(Self.panels.count)")
      .accessibilityAddTraits(.isImage)
      .accessibilityAction(.default, next)
  }

  private func next() { go(step == Self.panels.count ? 0 : step + 1) }

  private func go(_ target: Int) {
    withAnimation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.1)) {
      step = min(Self.panels.count, max(0, target))
    }
  }

  private func round(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
    Button(title, systemImage: icon, action: action)
      .labelStyle(.iconOnly)
      .font(.system(size: 18, weight: .semibold))
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .controlSize(.large)
  }
}

/// A part of the page, so the panels around it stay out of the way.
private struct PagePart: Shape {
  var part: CGRect
  var page: CGSize

  var animatableData: CGRect.AnimatableData {
    get { part.animatableData }
    set { part.animatableData = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let x = rect.width / page.width
    let y = rect.height / page.height
    return Path(CGRect(x: part.minX * x, y: part.minY * y, width: part.width * x, height: part.height * y))
  }
}
