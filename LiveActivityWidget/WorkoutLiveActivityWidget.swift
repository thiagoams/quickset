import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkoutLiveAttributes.self) { context in
      lockScreen(context.state)
        .activityBackgroundTint(Color.brand)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(context.state.exerciseName)
            .font(.headline.weight(.black))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(context.state.exerciseIndex + 1)/\(context.state.exerciseCount)")
            .font(.caption.bold())
            .foregroundStyle(.white.opacity(0.7))
        }
        DynamicIslandExpandedRegion(.bottom) {
          islandBottom(context.state)
        }
      } compactLeading: {
        Image(systemName: "dumbbell.fill")
          .foregroundStyle(.white)
      } compactTrailing: {
        compactTrailing(context.state)
      } minimal: {
        Image(systemName: "dumbbell.fill")
          .foregroundStyle(.white)
      }
    }
  }

  private func lockScreen(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text(state.exerciseName.uppercased())
          .font(.system(size: 20, weight: .black))
          .foregroundStyle(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Spacer()
        Text("\(state.exerciseIndex + 1)/\(state.exerciseCount)")
          .font(.caption.bold())
          .foregroundStyle(.white.opacity(0.55))
      }

      setRow(state)

      restRow(state)
    }
    .padding(16)
  }

  private func islandBottom(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      setRow(state)
      restRow(state)
    }
  }

  private func setRow(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    HStack(spacing: 6) {
      ForEach(0..<min(state.targetSets, 8), id: \.self) { i in
        let done = i < state.completedSets
        RoundedRectangle(cornerRadius: 3)
          .fill(done ? Color.white : Color.clear)
          .frame(width: 16, height: 16)
          .overlay {
            RoundedRectangle(cornerRadius: 3)
              .strokeBorder(Color.white.opacity(done ? 1 : 0.55), lineWidth: 1.5)
          }
      }
      Text("\(state.completedSets)/\(state.targetSets)")
        .font(.caption.bold())
        .foregroundStyle(.white.opacity(0.7))
      Spacer(minLength: 0)
    }
  }

  @ViewBuilder
  private func restRow(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    if state.allExercisesDone {
      Text("WORKOUT DONE")
        .font(.system(size: 15, weight: .black))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    } else if state.isResting, let range = state.restRange {
      VStack(spacing: 10) {
        HStack {
          Text("RESTING")
            .font(.caption.weight(.heavy))
            .tracking(1)
            .foregroundStyle(.white.opacity(0.85))
          Spacer()
          Text(timerInterval: range, countsDown: true, showsHours: false)
            .font(.system(size: 22, weight: .black, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
        }

        Button(intent: SkipRestLiveIntent()) {
          Label("Skip Rest", systemImage: "forward.fill")
            .font(.headline.bold())
            .foregroundStyle(Color.brand)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(.white, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
      }
    } else if state.isRestFinished {
      Text("GO LIFT")
        .font(.system(size: 15, weight: .black))
        .foregroundStyle(Color.brand)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
    } else {
      Button(intent: StartRestLiveIntent()) {
        HStack(spacing: 8) {
          Image(systemName: "play.fill")
          Text("Rest \(state.restSeconds)s")
            .font(.qsNumber(16))
        }
        .foregroundStyle(Color.brand)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private func compactTrailing(_ state: WorkoutLiveAttributes.ContentState) -> some View {
    if state.isResting, let end = state.restEndDate {
      Text(end, style: .timer)
        .monospacedDigit()
        .font(.caption.bold())
        .foregroundStyle(.white)
    } else {
      Text("\(state.completedSets)/\(state.targetSets)")
        .font(.caption.bold())
        .foregroundStyle(.white)
    }
  }
}
