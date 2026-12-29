import SwiftUI

/// Left of the exercise: how the workout is going, undo and End.
struct WatchControlsPage: View {
  let startedAt: Date
  let progress: CharacterProgress
  let completedExercises: Int
  let totalExercises: Int
  /// Scene behind Bensinho. One pick for the whole workout, the same on the iPhone.
  let scene: String
  /// Nil while there is nothing to undo.
  var onUndo: (() -> Void)?
  var onEnd: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true

  var body: some View {
    VStack(spacing: 6) {
      if characterEnabled {
        stage
          .frame(minHeight: 36, maxHeight: 72)
      }

      HStack(spacing: 0) {
        // Its own clock, so the seconds do not redraw the workout.
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
          stat("TIME", clock(at: context.date))
        }
        stat("BPM", hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--")
          .debugHeartRateZoneControl(hkManager)
        stat("EXERCISES", "\(completedExercises) of \(totalExercises)")
      }

      HStack(spacing: 5) {
        controlButton("Undo set", systemImage: "arrow.uturn.backward", tint: Color(white: 0.18)) { onUndo?() }
          .disabled(onUndo == nil)
          .opacity(onUndo == nil ? 0.4 : 1)
        controlButton("End", systemImage: "xmark", tint: Color(red: 0.88, green: 0.14, blue: 0.11), action: onEnd)
      }
    }
    .padding(.horizontal, 7)
    .frame(maxHeight: .infinity)
    .watchPage()
    // Nowhere to scroll here.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }

  private var stage: some View {
    GeometryReader { geo in
      ZStack {
        Image(scene)
          .resizable()
          .scaledToFill()
          .frame(width: geo.size.width, height: geo.size.height)

        CharacterHomeArt()
          .frame(width: geo.size.width, height: geo.size.height * 0.92)
          .frame(maxHeight: .infinity, alignment: .bottom)
      }
      .overlay(alignment: .leading) {
        healthBar(height: geo.size.height * 0.9)
          .padding(.leading, 6)
      }
      .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .accessibilityHidden(true)
  }

  /// Fills from the bottom, one set at a time.
  private func healthBar(height: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: 3, style: .continuous)
      .fill(.black)
      .frame(width: 12, height: height)
      .overlay(alignment: .bottom) {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
          .fill(Color.brandYellow)
          .frame(height: (height - 3) * max(0.04, progress.fraction))
          .padding(1.5)
          .animation(.spring(response: 0.55, dampingFraction: 0.7), value: progress.fraction)
      }
  }

  private func clock(at date: Date) -> String {
    let (minutes, seconds) = max(0, date.timeIntervalSince(startedAt)).safeElapsedComponents
    return String(format: "%d:%02d", minutes, seconds)
  }

  private func stat(_ label: String, _ value: String) -> some View {
    VStack(spacing: -2) {
      Text(label)
        .qsFont(12, weight: .bold)
        .foregroundStyle(.white.opacity(0.65))
        // The longest label takes what it needs. The other two share the rest.
        .lineLimit(1)
        .fixedSize()
      Text(value)
        .qsNumberFont(17, weight: .black)
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }

  private func controlButton(
    _ title: String,
    systemImage: String,
    tint: Color,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(spacing: 2) {
        Image(systemName: systemImage)
          .qsFont(15, weight: .heavy)
        Text(title)
          .qsFont(12, weight: .bold)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, minHeight: 48)
      .background(tint, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
    .buttonStyle(.plain)
  }
}
