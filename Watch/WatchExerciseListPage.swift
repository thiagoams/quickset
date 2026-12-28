import SwiftUI

/// Right of the exercise: the whole workout. Tap one to go straight to it.
struct WatchExerciseListPage: View {
  let exercises: [ExerciseTemplate]
  let log: WatchWorkoutLog
  let current: UUID?
  var onSelect: (ExerciseTemplate) -> Void

  var body: some View {
    GeometryReader { geo in
      list(topInset: geo.safeAreaInsets.top)
    }
  }

  private func list(topInset: CGFloat) -> some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(spacing: 5) {
          ForEach(exercises) { exercise in
            row(exercise)
              .id(exercise.id)
          }
        }
        .padding(.horizontal, 7)
        .padding(.bottom, 16)
        .padding(.top, topInset)
        .clockShade()
      }
      .ignoresSafeArea(edges: .top)
      .onAppear { scroll.scrollTo(current, anchor: .center) }
      .onChange(of: current) { _, current in scroll.scrollTo(current, anchor: .center) }
    }
  }

  private func row(_ exercise: ExerciseTemplate) -> some View {
    let isDone = log.isDone(exercise)
    return Button {
      onSelect(exercise)
    } label: {
      HStack(spacing: 6) {
        Text(exercise.name)
          .qsFont(14, weight: .bold)
          .lineLimit(3)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)

        if isDone {
          Image(systemName: "checkmark")
            .qsFont(14, weight: .black)
            .foregroundStyle(Color.watchMint)
            .accessibilityLabel("Done")
        } else {
          Text("\(log.completed(exercise))/\(exercise.targetSets)")
            .qsNumberFont(14, weight: .black)
            .monospacedDigit()
            .accessibilityLabel("\(log.completed(exercise)) of \(exercise.targetSets) sets")
        }
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .frame(minHeight: 46)
      .background(
        exercise.id == current ? Color.brand : .watchTile,
        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
      )
    }
    .buttonStyle(.plain)
  }
}
