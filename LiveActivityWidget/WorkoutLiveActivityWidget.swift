import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkoutLiveAttributes.self) { context in
      let tint = lockTint(for: context.state)
      let onTint = lockInk(for: context.state)
      LockScreenCard(state: context.state, tint: tint, onTint: onTint)
        .widgetURL(WorkoutLiveDeepLink.url(routineId: context.attributes.routineId))
        .activityBackgroundTint(tint)
        .activitySystemActionForegroundColor(onTint)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.state.exerciseName.uppercased())
            .font(.system(size: 17, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(context.state.completedSets)/\(context.state.targetSets)")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(0.75))
        }
        DynamicIslandExpandedRegion(.bottom) {
          IslandBottom(state: context.state, tint: lockTint(for: context.state))
        }
      } compactLeading: {
        Image(systemName: "dumbbell.fill")
          .foregroundStyle(.white)
          .accessibilityHidden(true)
          .widgetURL(WorkoutLiveDeepLink.url(routineId: context.attributes.routineId))
      } compactTrailing: {
        compactTrailing(context.state)
          .widgetURL(WorkoutLiveDeepLink.url(routineId: context.attributes.routineId))
      } minimal: {
        Image(systemName: "dumbbell.fill")
          .foregroundStyle(.white)
          .accessibilityHidden(true)
          .widgetURL(WorkoutLiveDeepLink.url(routineId: context.attributes.routineId))
      }
    }
  }

  @ViewBuilder
  private func compactTrailing(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    if state.isResting, let end = state.restEndDate {
      Text(end, style: .timer)
        .monospacedDigit()
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(.white)
        .contentTransition(.numericText(countsDown: true))
    } else if state.isRecovering {
      HStack(spacing: 3) {
        Image(systemName: "heart.fill")
        if let zone = state.heartRateZone { Text(zone.shortLabel) }
      }
      .font(.system(size: 13, weight: .bold, design: .rounded))
      .foregroundStyle(lockTint(for: state))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Recovering")
      .accessibilityValue(state.heartRateZone?.title ?? "")
    } else {
      Text("\(state.completedSets)/\(state.targetSets)")
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(.white)
    }
  }

  private func lockTint(for state: WorkoutLiveAttributes.ContentState) -> Color {
    state.heartRateZone?.restColor ?? .brand
  }

  private func lockInk(for state: WorkoutLiveAttributes.ContentState) -> Color {
    state.heartRateZone?.usesDarkForeground == true ? .black : .white
  }
}

/// Lock Screen card. The system truncates anything taller than 160 pt,
/// which clips padding and can blank the update. Stay under that cap.
private struct LockScreenCard: View {
  var state: WorkoutLiveAttributes.ContentState
  var tint: Color
  var onTint: Color

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        Text(state.exerciseName.uppercased())
          .font(.system(size: 20, weight: .black, design: .rounded))
          .foregroundStyle(onTint)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity, alignment: .leading)

        SessionSetCircles(
          count: state.targetSets,
          completed: state.completedSets,
          isResting: state.isResting,
          size: 34,
          showsLabel: false,
          centersHorizontally: false,
          interactive: false
        )
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      VStack(alignment: .center, spacing: 8) {
        // Two lines here: "Recovering · Zone 4" does not fit next to the set squares.
        LiveActivityCopy.status(for: state, zoneSeparator: "\n")
          .font(.system(size: 17, weight: .heavy, design: .rounded))
          .foregroundStyle(onTint)
          .multilineTextAlignment(.center)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity)

        LiveActivityActionButton(state: state, tint: tint)
      }
      .frame(maxWidth: 210)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
  }
}

private struct IslandBottom: View {
  var state: WorkoutLiveAttributes.ContentState
  var tint: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      LiveActivityCopy.status(for: state)
        .font(.system(size: 12, weight: .heavy, design: .rounded))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.interpolate)
      LiveActivityActionButton(state: state, tint: tint)
    }
  }
}

private enum LiveActivityCopy {
  /// The status line. While the heart recovers, the time since Log Set goes along.
  static func status(
    for state: WorkoutLiveAttributes.ContentState,
    zoneSeparator: String = " · "
  ) -> Text {
    let line = statusLine(for: state, zoneSeparator: zoneSeparator)
    guard !state.isResting, let recovery = state.recovery, recovery.stage == .recovering,
          let start = recovery.startedAt
    else { return Text(line) }
    let clock = Text(timerInterval: start...start.addingTimeInterval(3600), countsDown: false).monospacedDigit()
    return Text("\(line) · \(clock)")
  }

  static func statusLine(
    for state: WorkoutLiveAttributes.ContentState,
    zoneSeparator: String = " · "
  ) -> String {
    if let recovery = state.recovery, !state.isResting {
      switch recovery.stage {
      case .started:
        return "Resting activated"
      case .recovering:
        return ["Recovering", state.heartRateZone?.title].compactMap(\.self).joined(separator: zoneSeparator)
      case .done:
        return "Time to lift"
      }
    }
    if state.isResting {
      let caption = state.restCaption.trimmingCharacters(in: .whitespacesAndNewlines)
      return sentenceCase(caption.isEmpty ? RestTimerCopy.plain : caption)
    }
    return "LIFT! LIFT! LIFT!"
  }

  /// Rest copy is stored in caps. The lock screen shows it as a sentence.
  static func sentenceCase(_ value: String) -> String {
    let lower = value.lowercased()
    guard let first = lower.first else { return lower }
    return first.uppercased() + lower.dropFirst()
  }

  static func restFallback(_ seconds: Int) -> String {
    let s = max(seconds, 0)
    return String(format: "%d:%02d", s / 60, s % 60)
  }
}

private struct LiveActivityActionButton: View {
  var state: WorkoutLiveAttributes.ContentState
  var tint: Color

  private var actionShape: RoundedRectangle {
    RoundedRectangle(cornerRadius: 20)
  }

  var body: some View {
    if state.allExercisesDone {
      Text("WORKOUT DONE")
        .font(.system(size: 17, weight: .black, design: .rounded))
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(.white, in: actionShape)
    } else if state.isResting {
      // Timer must stay OUTSIDE the Button label. Text(timerInterval:)
      // inside a Live Activity button makes the system drop the whole view
      // and leave only activityBackgroundTint.
      Button(intent: SkipRestLiveIntent()) {
        actionShape
          .fill(.white)
          .frame(maxWidth: .infinity)
          .frame(height: 44)
      }
      .buttonStyle(.plain)
      .overlay {
        HStack(spacing: 6) {
          Image(systemName: "forward.fill")
            .font(.system(size: 15, weight: .bold))
          if let range = state.restRange {
            Text(timerInterval: range, countsDown: true, showsHours: false)
              .font(.system(size: 20, weight: .black, design: .rounded))
              .monospacedDigit()
              .multilineTextAlignment(.center)
              .frame(width: 64)
          } else {
            Text(LiveActivityCopy.restFallback(state.restSeconds))
              .font(.system(size: 20, weight: .black, design: .rounded))
              .monospacedDigit()
              .frame(width: 64)
          }
        }
        .foregroundStyle(tint)
        .allowsHitTesting(false)
      }
      .accessibilityLabel("Skip rest")
      .accessibilityInputLabels(["Skip rest", "Skip"])
    } else if state.isRecovering {
      Button(intent: SkipRestLiveIntent()) {
        ZStack {
          actionShape.fill(.white)
          HStack(spacing: 6) {
            Image(systemName: "forward.fill")
              .font(.system(size: 14, weight: .bold))
            Text("Go now")
              .font(.system(size: 17, weight: .black, design: .rounded))
          }
          .foregroundStyle(state.heartRateZone?.onWhiteFill ?? tint)
          .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Go now")
      .accessibilityHint("Ends the rest without waiting for your heart to recover")
      .accessibilityInputLabels(["Go now"])
    } else {
      Button(intent: StartRestLiveIntent()) {
        ZStack {
          actionShape.fill(.white)
          HStack(spacing: 6) {
            Image(systemName: "play.fill")
              .font(.system(size: 14, weight: .bold))
            Text("Log Set")
              .font(.system(size: 17, weight: .black, design: .rounded))
          }
          .foregroundStyle(tint)
          .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Log set")
      .accessibilityInputLabels(["Log set"])
    }
  }
}

#Preview("Lifting") {
  LiveActivityLockPreview(resting: false)
}

#Preview("Resting") {
  LiveActivityLockPreview(resting: true)
}

#Preview("Recovering") {
  LiveActivityLockPreview(
    resting: false,
    recovery: WorkoutLiveRecovery(stage: .recovering, startedAt: Date().addingTimeInterval(-45)),
    zone: .three
  )
}

private struct LiveActivityLockPreview: View {
  var resting: Bool
  var recovery: WorkoutLiveRecovery? = nil
  var zone: HeartRateZone? = nil

  var body: some View {
    let now = Date()
    let state = WorkoutLiveAttributes.ContentState(
      exerciseName: "Really Long Exercise Name",
      exerciseId: UUID(),
      exerciseIndex: 0,
      exerciseCount: 4,
      nextExerciseName: "Lat Pulldown",
      completedSets: resting ? 1 : 0,
      targetSets: 3,
      sessionCompletedSets: resting ? 1 : 0,
      sessionTargetSets: 12,
      restSeconds: 90,
      restStartDate: resting ? now : nil,
      restEndDate: resting ? now.addingTimeInterval(90) : nil,
      isResting: resting,
      isRestFinished: false,
      allExercisesDone: false,
      restCaption: resting ? "PRETEND YOU'RE FINE FOR" : "",
      heartRateZoneRaw: zone?.rawValue,
      recovery: recovery
    )
    let tint = zone?.restColor ?? .brand
    LockScreenCard(state: state, tint: tint, onTint: zone?.usesDarkForeground == true ? .black : .white)
      .frame(maxWidth: .infinity, maxHeight: 160, alignment: .top)
      .background(tint)
  }
}
