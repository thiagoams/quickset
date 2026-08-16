import SwiftUI
import UserNotifications

private enum WatchOnboardingStep {
  case welcome
  case permissions
}

/// Watch first-launch: welcome, then Health + rest alerts.
struct WatchOnboardingView: View {
  var onContinue: () -> Void
  @State private var step: WatchOnboardingStep = .welcome
  @State private var isRequesting = false

  var body: some View {
    Group {
      switch step {
      case .welcome: welcomePage
      case .permissions: permissionsPage
      }
    }
    .background(Color.black)
  }

  private var welcomePage: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text("QUICKSET")
          .font(.system(size: 18, weight: .black))
          .foregroundStyle(.white)

        Text("Rest on your wrist.")
          .font(.caption.bold())
          .foregroundStyle(.white.opacity(0.9))

        Text("Heart rate, calories, and the rest timer live here. Routines and your character sync from iPhone.")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)

        Button {
          step = .permissions
        } label: {
          Text("Get started")
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
    }
  }

  private var permissionsPage: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Button {
          isRequesting = false
          step = .welcome
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "chevron.left")
              .font(.caption.weight(.semibold))
            Text("Back")
              .font(.caption.bold())
          }
          .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(isRequesting)
        .accessibilityLabel("Back")

        Text("BEFORE YOU LIFT")
          .font(.system(size: 15, weight: .black))
          .foregroundStyle(.white)

        Text("Health for BPM & calories. Alerts when rest ends. Add workouts on iPhone — they show up here.")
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
