import SwiftUI
import UserNotifications

/// Watch first launch. Continue opens Home right away, then asks for Health and notifications.
struct WatchOnboardingView: View {
  var onContinue: () -> Void
  @State private var isRequesting = false

  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      Text("Less phone.\nMore lifting.")
        .font(.system(size: 28, weight: .bold, design: .rounded))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .minimumScaleFactor(0.7)
      Spacer(minLength: 8)
      QSGlassButton(
        title: "Continue",
        tint: .brand,
        ink: .white,
        action: continueTapped
      )
      .disabled(isRequesting)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.black)
    .onAppear {
      WatchSyncService.shared.activate()
    }
  }

  private func continueTapped() {
    guard !isRequesting else { return }
    isRequesting = true
    onContinue()
  }
}

enum WatchPermissions {
  static func requestNotifications() async {
    let center = UNUserNotificationCenter.current()
    _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
  }
}
