import SwiftUI

/// Every set done. The arrow in the corner still takes back the last one.
struct WatchFinishPage: View {
  let exercises: Int
  let startedAt: Date
  var onFinish: () -> Void

  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  /// The workout stopped when the last set was logged, not when this gets tapped.
  @State private var finishedAt = Date()

  var body: some View {
    VStack(spacing: 2) {
      Text("YOU DID\nTHE THING.")
        .qsFont(20, weight: .black)
        .multilineTextAlignment(.center)
        .lineSpacing(-3)
        .minimumScaleFactor(0.7)

      if characterEnabled {
        CharacterGIFArt(name: CharacterArt.rest, fit: true)
          .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 72)
          .accessibilityHidden(true)
      } else {
        Spacer(minLength: 0)
      }

      Text("\(exercises) \(exercises == 1 ? "exercise" : "exercises") · \(duration)")
        .qsFont(13, weight: .bold)
        .foregroundStyle(.white.opacity(0.8))

      Spacer(minLength: 2)

      QSGlassButton(title: "Finish it", tint: .routineGreen, ink: .black, controlSize: .regular, action: onFinish)
        .doubleTapAction()
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 7)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .watchPage()
    // Nowhere to scroll here.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  private var duration: String {
    let (minutes, seconds) = max(0, finishedAt.timeIntervalSince(startedAt)).safeElapsedComponents
    return String(format: "%d:%02d", minutes, seconds)
  }
}
