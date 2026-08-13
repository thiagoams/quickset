import SwiftUI
import UserNotifications

/// Watch first-launch screen explaining Health + notification access.
struct WatchOnboardingView: View {
  var onContinue: () -> Void
  @State private var isRequesting = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text("BEFORE YOU LIFT")
          .font(.system(size: 15, weight: .black))
          .foregroundStyle(.white)

        Text("QuickSet needs Health for BPM & calories, and alerts when rest ends.")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)

        labelRow(icon: "heart.fill", tint: .red, title: "Apple Health")
        labelRow(icon: "bell.badge.fill", tint: Color.brandYellow, title: "Rest alerts")

        Button {
          guard !isRequesting else { return }
          isRequesting = true
          onContinue()
        } label: {
          Text(isRequesting ? "…" : "Continue")
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(isRequesting)
        .padding(.top, 4)
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
    }
    .background(Color.black)
  }

  private func labelRow(icon: String, tint: Color, title: String) -> some View {
    HStack(spacing: 8) {
      Image(systemName: icon)
        .font(.caption.bold())
        .foregroundStyle(tint)
      Text(title)
        .font(.caption.bold())
        .foregroundStyle(.white)
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
    .padding(.horizontal, 8)
    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
  }
}

enum WatchPermissions {
  static func requestNotifications() async {
    let center = UNUserNotificationCenter.current()
    _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
  }
}
