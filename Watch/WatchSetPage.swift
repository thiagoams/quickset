import SwiftUI

/// The number of a set the crown is changing.
enum WatchSetNumber { case reps, weight }

/// One exercise, waiting for the next set. Tap REPS or KG and the crown changes it.
struct WatchSetPage: View {
  let exercise: ExerciseTemplate
  let log: WatchWorkoutLog
  /// On screen right now, so Double Tap and the crown belong to it.
  let isFront: Bool
  @Binding var editing: WatchSetNumber?
  var onStep: (WatchSetNumber, Int) -> Void
  var onLogSet: () -> Void
  var onNextExercise: () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var isDone: Bool { log.isDone(exercise) }
  private var target: SetTarget { log.nextTarget(exercise) }

  var body: some View {
    GeometryReader { geo in
      // A scroll view keeps the crown to itself, and the crown is what changes exercises.
      // So only text too big for the screen gets one.
      if dynamicTypeSize > .xLarge {
        ScrollView {
          content(in: geo.size)
            .frame(minHeight: geo.size.height)
        }
      } else {
        content(in: geo.size)
          .frame(height: geo.size.height)
      }
    }
    .watchPage()
    // Only there while editing: with it gone, the crown goes back to the exercises.
    .background {
      if let editing, isFront {
        Color.clear
          .crownSteps { onStep(editing, $0) }
          .id(editing)
          .accessibilityHidden(true)
      }
    }
  }

  private func content(in size: CGSize) -> some View {
    // The 40 mm: slimmer, so a long name still gets its two lines.
    let isCompact = size.height < 165
    return VStack(alignment: .leading, spacing: 0) {
      Text(exercise.name)
        .qsFont(isCompact ? 15 : 17, weight: .heavy)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .layoutPriority(1)
        .padding(.leading, 4)
        .padding(.trailing, 10)

      Spacer(minLength: 2)

      WatchSetSquares(
        count: exercise.targetSets,
        completed: log.completed(exercise),
        width: size.width - 28,
        warmups: log.warmupSets(exercise)
      )
      .padding(.leading, 4)

      Spacer(minLength: 3)

      HStack(spacing: 5) {
        numberBox(.reps, label: "REPS", value: "\(target.reps)")
        numberBox(.weight, label: "KG", value: watchKg(target.weightKg))
      }

      Spacer(minLength: 3)

      QSGlassButton(
        title: isDone ? "Next exercise" : log.nextWarmup(exercise) != nil ? "Log Warmup" : "Log Set",
        tint: isDone ? .brand : .white,
        ink: isDone ? .white : .brand,
        controlSize: .regular,
        action: isDone ? onNextExercise : onLogSet
      )
      .doubleTapAction(isFront)
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 7)
  }

  private func numberBox(_ number: WatchSetNumber, label: String, value: String) -> some View {
    let isEditing = editing == number && isFront
    let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
    return Button {
      editing = isEditing ? nil : number
    } label: {
      VStack(spacing: -2) {
        Text(label)
          .qsFont(12, weight: .heavy)
          .foregroundStyle(.white.opacity(0.7))
        Text(value)
          .qsNumberFont(23, weight: .black)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .foregroundStyle(isEditing ? Color.watchYellow : .white)
      }
      .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 46)
      .background(Color.watchTile, in: shape)
      .overlay { shape.strokeBorder(isEditing ? Color.watchYellow : .clear, lineWidth: 2) }
    }
    .buttonStyle(.plain)
    .disabled(isDone)
    .accessibilityLabel(label == "KG" ? "Weight" : "Reps")
    .accessibilityValue(label == "KG" ? "\(value) kilograms" : value)
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: onStep(number, 1)
      case .decrement: onStep(number, -1)
      @unknown default: break
      }
    }
  }
}
