import SwiftUI

/// Product CTA: iOS 26 / watchOS 26 glass prominent, radius 20, Dynamic Type.
struct QSGlassButton: View {
  var title: String
  var systemImage: String? = nil
  var tint: Color
  var ink: Color
  var radius: CGFloat = 20
  var controlSize: ControlSize = .large
  var titleFont: Font = .headline.weight(.bold)
  var action: () -> Void

  var body: some View {
    Group {
      if let systemImage {
        Button(title, systemImage: systemImage, action: action)
      } else {
        Button(title, action: action)
      }
    }
    .font(titleFont)
    .modifier(QSGlassChrome())
    .buttonBorderShape(.roundedRectangle(radius: radius))
    .controlSize(controlSize)
    .tint(tint)
    .foregroundStyle(ink)
  }
}

private struct QSGlassChrome: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 26.0, watchOS 26.0, *) {
      content
        .buttonStyle(.glassProminent)
        .buttonSizing(.flexible)
    } else {
      content
        .buttonStyle(.borderedProminent)
    }
  }
}
