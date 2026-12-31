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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    .overlay(alignment: .topTrailing) {
      if editing != nil, isFront, !NumberHint.shared.isLearned {
        WatchCrownMark()
          // Beside the page dots.
          .padding(.trailing, 6)
          .offset(y: -8)
          .transition(.opacity)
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
          .overlay(alignment: .top) { hint }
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

  /// Points at KG. Over the squares, like the cheer in the rest.
  private var hint: some View {
    Group {
      if isFront, editing == nil, let line = NumberHint.shared.line {
        Image(systemName: "arrowtriangle.down.fill")
          .font(.system(size: 9))
          .overlay(alignment: .top) {
            Text(line)
              .qsFont(12, weight: .black)
              .foregroundStyle(.black)
              .lineLimit(1)
              .padding(.horizontal, 9)
              .padding(.vertical, 4)
              .background(.white, in: .capsule)
              .fixedSize()
              // A long one grows to the left. There is no room on the other side.
              .alignmentGuide(HorizontalAlignment.center) { $0.width > 84 ? $0.width - 42 : $0.width / 2 }
              .alignmentGuide(.top) { $0.height - 3 }
          }
          .foregroundStyle(.white)
          .alignmentGuide(.top) { $0.height - 2 }
          .transition(reduceMotion ? .opacity : .scale(scale: 0.4, anchor: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.6), value: NumberHint.shared.line)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func numberBox(_ number: WatchSetNumber, label: String, value: String) -> some View {
    let isEditing = editing == number && isFront
    let isHinted = number == .weight && isFront
    let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
    return Button {
      editing = isEditing ? nil : number
    } label: {
      VStack(spacing: -2) {
        Text(label)
          .qsFont(12, weight: .heavy)
          .foregroundStyle(.white.opacity(0.7))
          // Out of the way of the number, which goes up when it rolls.
          .opacity(isHinted ? max(0, 1 - NumberHint.shared.roll * 4) : 1)
        Text(value)
          .qsNumberFont(23, weight: .black)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .foregroundStyle(isEditing ? Color.watchYellow : .white)
          .numberHintRoll(
            Text(watchKg(WatchWorkoutLog.weight(target.weightKg, of: exercise, by: 1)))
              .font(.system(size: 23, weight: .black, design: .rounded))
              .foregroundStyle(Color.watchYellow),
            travel: 24,
            alignment: .center,
            isOn: isHinted
          )
          .frame(maxWidth: .infinity)
          .clipped()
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
