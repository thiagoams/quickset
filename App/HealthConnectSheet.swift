import SwiftUI

struct HealthConnectSheet: View {
  var onContinue: () -> Void
  var onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Spacer()
        Button(action: onClose) {
          Image(systemName: "xmark")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(.white.opacity(0.16), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
      }

      VStack(alignment: .leading, spacing: 16) {
        Image(systemName: "heart.fill")
          .font(.system(size: 28, weight: .semibold))
          .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.35))
          .frame(width: 68, height: 68)
          .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
          .frame(maxWidth: .infinity)

        Text("Connect to Apple\nHealth")
          .font(.system(size: 40, weight: .bold))
          .foregroundStyle(.white)
          .fixedSize(horizontal: false, vertical: true)

        Text("QuickSet needs access to Apple Health to track your gym activity and progress.")
          .font(.body)
          .foregroundStyle(.white.opacity(0.92))
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.top, 8)

      Spacer(minLength: 16)

      HStack(spacing: 6) {
        Image(systemName: "lock.fill")
          .font(.caption.weight(.semibold))
        Text("Your health data stays on your device.")
          .font(.subheadline)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .padding(.bottom, 18)

      Button(action: onContinue) {
        Text("Continue")
          .font(.body.weight(.semibold))
          .foregroundStyle(Color.brand)
          .frame(maxWidth: .infinity)
          .frame(height: 54)
          .background(.white, in: Capsule())
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 24)
    .padding(.top, 16)
    .padding(.bottom, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Color.brand)
  }
}

extension View {
  func healthConnectPresentation() -> some View {
    presentationDetents([.height(500)])
      .presentationDragIndicator(.hidden)
      .presentationCornerRadius(32)
      .presentationBackground(Color.brand)
  }
}

#Preview("Health connect") {
  Color.black.ignoresSafeArea()
    .sheet(isPresented: .constant(true)) {
      HealthConnectSheet(onContinue: {}, onClose: {})
        .healthConnectPresentation()
    }
}
