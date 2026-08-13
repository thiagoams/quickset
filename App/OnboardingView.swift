import SwiftUI
import UserNotifications

/// First-launch screen that explains Health + notification access before
/// the system permission sheets appear.
struct OnboardingView: View {
  var onContinue: () -> Void
  @State private var isRequesting = false

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      VStack(alignment: .leading, spacing: 0) {
        Text("QUICKSET")
          .font(.system(size: 40, weight: .black))
          .foregroundStyle(.white)
          .padding(.top, 12)

        Text("Before you lift")
          .font(.title2.bold())
          .foregroundStyle(.white.opacity(0.9))
          .padding(.top, 8)

        Text("QuickSet needs a couple of permissions to track your session and ping you when rest is over.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .padding(.top, 8)

        VStack(alignment: .leading, spacing: 16) {
          permissionRow(
            icon: "heart.fill",
            tint: .red,
            title: "Apple Health",
            detail: "Heart rate, active calories, and saving workouts to Health."
          )
          permissionRow(
            icon: "bell.badge.fill",
            tint: Color.brandYellow,
            title: "Notifications",
            detail: "Alerts when your rest timer finishes — even if you leave the app."
          )
        }
        .padding(.top, 28)

        Spacer(minLength: 24)

        Button {
          guard !isRequesting else { return }
          isRequesting = true
          onContinue()
        } label: {
          Text(isRequesting ? "Continuing…" : "Continue")
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 14))
        }
        .disabled(isRequesting)
        .padding(.bottom, 8)

        Text("You can change these later in Settings.")
          .font(.caption)
          .foregroundStyle(.tertiary)
          .frame(maxWidth: .infinity)
          .padding(.bottom, 12)
      }
      .padding(.horizontal, 24)
    }
  }

  private func permissionRow(icon: String, tint: Color, title: String, detail: String) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: icon)
        .font(.title3.bold())
        .foregroundStyle(tint)
        .frame(width: 36, height: 36)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))

      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.headline.bold())
          .foregroundStyle(.white)
        Text(detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

enum AppPermissions {
  static func requestNotifications() async {
    let center = UNUserNotificationCenter.current()
    _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
  }
}

#Preview {
  OnboardingView(onContinue: {})
}
