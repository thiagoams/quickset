import SwiftUI

struct ActiveRoutineCard: View {
  let startedAt: Date
  let routineName: String
  let onResume: () -> Void
  let onEnd: () -> Void

  @EnvironmentObject private var health: HealthKitManager
  @State private var confirmEnd = false

  var body: some View {
    // The tab bar's bottom accessory provides the outer Liquid Glass capsule.
    HStack(spacing: 12) {
      resumeButton
      finishButton
    }
    .padding(.leading, 14)
    .padding(.trailing, 10)
    .frame(minHeight: 54)
    .foregroundStyle(.white)
  }

  private var resumeButton: some View {
    TimelineView(.periodic(from: startedAt, by: 1)) { context in
      let elapsed = Duration.seconds(max(0, context.date.timeIntervalSince(startedAt)).rounded(.down))
        .formatted(.time(pattern: .hourMinuteSecond(padHourToLength: 2)))
      let clock = SessionLiveStats.elapsedLabel(from: startedAt, to: context.date)

      Button(action: onResume) {
        HStack(spacing: 12) {
          Text(routineName)
            .qsNumberFont(14, weight: .black)
            .textCase(.uppercase)
            .tracking(1)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)

          HStack(spacing: 12) {
            Text(clock)
              .qsNumberFont(17, weight: .heavy)
              .monospacedDigit()
              .minimumScaleFactor(0.7)

            Rectangle()
              .fill(.quaternary)
              .frame(width: 1, height: 20)

            Label {
              Text(heartRate.map { $0.formatted() } ?? "—")
                .qsNumberFont(17, weight: .heavy)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
            } icon: {
              Image(systemName: "heart.fill")
                .font(.subheadline)
                .foregroundStyle(.red)
            }
          }
          .lineLimit(1)
          .layoutPriority(1)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Resume \(routineName)")
      .accessibilityValue(heartRate.map { Text("\(elapsed), \($0) beats per minute") } ?? Text(elapsed))
      .accessibilityIdentifier("activeRoutine.resume")
    }
  }

  private var heartRate: Int? {
    guard let bpm = health.heartRate, bpm.isFinite, (1...300).contains(bpm) else { return nil }
    return Int(bpm.rounded())
  }

  private var finishButton: some View {
    Button(role: .destructive, action: { confirmEnd = true }) {
      Text("Finish")
        .font(.body.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .glassEffect(.regular.tint(.red).interactive(), in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .fixedSize(horizontal: true, vertical: false)
    .accessibilityIdentifier("activeRoutine.end")
    .alert("End workout?", isPresented: $confirmEnd) {
      Button("End", role: .destructive, action: onEnd)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This finishes the session that’s in progress.")
    }
  }
}
