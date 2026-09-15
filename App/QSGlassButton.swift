import SwiftUI

/// Product CTA: iOS 26 glass prominent, radius 20, Dynamic Type.
struct QSGlassButton: View {
  var title: String
  var systemImage: String? = nil
  var tint: Color
  var ink: Color
  var radius: CGFloat = 20
  var controlSize: ControlSize = .large
  var action: () -> Void

  var body: some View {
    Group {
      if let systemImage {
        Button(title, systemImage: systemImage, action: action)
      } else {
        Button(title, action: action)
      }
    }
    .font(.headline.weight(.bold))
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.roundedRectangle(radius: radius))
    .buttonSizing(.flexible)
    .controlSize(controlSize)
    .tint(tint)
    .foregroundStyle(ink)
  }
}
