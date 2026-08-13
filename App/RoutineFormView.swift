import SwiftUI

struct RoutineFormView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss

  var editing: WorkoutRoutine?

  @State private var name: String = ""
  @State private var exercises: [ExerciseTemplate] = []
  @State private var isEditingExercises = false
  @State private var confirmDelete = false
  @State private var showInlineTitle = false

  private var isNew: Bool { editing == nil }
  private var canSave: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private var formTitle: String { isNew ? "New Routine" : "Edit Routine" }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          Text(isNew ? "New\nRoutine" : "Edit\nRoutine")
            .font(.system(size: 64, weight: .black))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 4)

          routineNameSection
          exercisesSection
          if !isNew {
            deleteRoutineButton
              .padding(.top, 8)
          }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle(showInlineTitle ? formTitle : "")
      .toolbarTitleDisplayMode(.inline)
      .onScrollGeometryChange(for: CGFloat.self) { geo in
        geo.contentOffset.y + geo.contentInsets.top
      } action: { _, offset in
        let shouldShow = offset > 56
        if shouldShow != showInlineTitle {
          showInlineTitle = shouldShow
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel("Back")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .disabled(!canSave)
        }
      }
      .preferredColorScheme(.dark)
      .onAppear { prefill() }
      .alert("Delete this routine?", isPresented: $confirmDelete) {
        Button("Delete", role: .destructive) { deleteRoutine() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This can’t be undone.")
      }
    }
  }

  // MARK: - Sections

  private var routineNameSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Routine name")
        .font(.title2.bold())
        .foregroundStyle(.white)

      TextField("e.g. Chest", text: $name)
        .font(.body)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(white: 0.16))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
  }

  private var exercisesSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Exercises")
          .font(.title2.bold())
          .foregroundStyle(.white)
        Spacer()
        Button(isEditingExercises ? "Done" : "Edit") {
          withAnimation(.easeInOut(duration: 0.2)) {
            isEditingExercises.toggle()
          }
        }
        .font(.subheadline.bold())
        .foregroundStyle(.black)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(white: 0.78))
        .clipShape(Capsule())
        .disabled(exercises.isEmpty && !isEditingExercises)
      }

      ForEach($exercises) { $exercise in
        ExerciseEditorCard(
          exercise: $exercise,
          isEditingList: isEditingExercises,
          onDelete: {
            withAnimation {
              exercises.removeAll { $0.id == exercise.id }
            }
          }
        )
      }

      Button {
        withAnimation {
          exercises.append(ExerciseTemplate(name: ""))
          isEditingExercises = false
        }
      } label: {
        Label("Add exercise", systemImage: "plus")
          .font(.body.bold())
          .foregroundStyle(Color.brand)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 14)
          .background(Color(white: 0.16))
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
      .buttonStyle(.plain)
    }
  }

  private var deleteRoutineButton: some View {
    Button {
      confirmDelete = true
    } label: {
      Text("Delete Routine")
        .font(.body.bold())
        .foregroundStyle(Color.red.opacity(0.85))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color(white: 0.22))
        .clipShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  // MARK: - Data

  private func prefill() {
    guard let r = editing else {
      if exercises.isEmpty {
        exercises = [ExerciseTemplate(name: "")]
      }
      return
    }
    name = r.name
    exercises = r.exercises
  }

  private func save() {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return }
    let validExercises = exercises.filter {
      !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
    }
    if var r = editing {
      r.name = trimmed
      r.exercises = validExercises
      store.updateRoutine(r)
    } else {
      store.addRoutine(WorkoutRoutine(name: trimmed, exercises: validExercises))
    }
    dismiss()
  }

  private func deleteRoutine() {
    guard let r = editing else { return }
    store.deleteRoutine(id: r.id)
    dismiss()
  }
}

// MARK: - Exercise card

private struct ExerciseEditorCard: View {
  @Binding var exercise: ExerciseTemplate
  var isEditingList: Bool
  var onDelete: () -> Void

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        if isEditingList {
          Button(role: .destructive, action: onDelete) {
            Image(systemName: "minus.circle.fill")
              .font(.title2)
              .foregroundStyle(.red)
          }
          .buttonStyle(.plain)
        }

        TextField("Exercise name", text: $exercise.name)
          .font(.body.weight(.medium))
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .padding(.vertical, 14)
          .background(Color(white: 0.16))
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }

      LazyVGrid(
        columns: [
          GridItem(.flexible(), spacing: 20),
          GridItem(.flexible(), spacing: 20),
        ],
        spacing: 18
      ) {
        MetricStepper(
          label: "REPS",
          text: "\(exercise.targetReps)",
          onMinus: { exercise.targetReps = max(1, exercise.targetReps - 1) },
          onPlus: { exercise.targetReps = min(50, exercise.targetReps + 1) }
        )
        MetricStepper(
          label: measurementSystem.weightLabel,
          text: WeightFormatting.displayText(kg: exercise.targetWeightKg, system: measurementSystem),
          onMinus: {
            let step = WeightFormatting.step(system: measurementSystem)
            let display = WeightFormatting.displayValue(kg: exercise.targetWeightKg, system: measurementSystem)
            exercise.targetWeightKg = WeightFormatting.kgValue(display: max(0, display - step), system: measurementSystem)
          },
          onPlus: {
            let step = WeightFormatting.step(system: measurementSystem)
            let display = WeightFormatting.displayValue(kg: exercise.targetWeightKg, system: measurementSystem)
            exercise.targetWeightKg = WeightFormatting.kgValue(display: min(999, display + step), system: measurementSystem)
          }
        )
        MetricStepper(
          label: "SETS",
          text: "\(exercise.targetSets)",
          onMinus: { exercise.targetSets = max(1, exercise.targetSets - 1) },
          onPlus: { exercise.targetSets = min(20, exercise.targetSets + 1) }
        )
        MetricStepper(
          label: "REST",
          text: "\(exercise.restSeconds)",
          onMinus: { exercise.restSeconds = max(0, exercise.restSeconds - 15) },
          onPlus: { exercise.restSeconds = min(600, exercise.restSeconds + 15) }
        )
      }
      .padding(.horizontal, 4)
    }
  }
}

// MARK: - Custom − value + stepper

private struct MetricStepper: View {
  let label: String
  let text: String
  var onMinus: () -> Void
  var onPlus: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(label)
        .font(.caption.bold())
        .tracking(0.8)
        .foregroundStyle(.white)

      HStack(spacing: 10) {
        squareButton("minus", action: onMinus)
        Text(text)
          .font(.qsNumber(28))
          .foregroundStyle(.white)
          .monospacedDigit()
          .frame(minWidth: 36)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        squareButton("plus", action: onPlus)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func squareButton(_ systemName: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.body.bold())
        .foregroundStyle(.black)
        .frame(width: 32, height: 32)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
    .buttonStyle(.plain)
  }
}

#Preview {
  RoutineFormView(editing: WorkoutRoutine(
    name: "Chest",
    exercises: [
      ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 10, targetWeightKg: 45, restSeconds: 120),
      ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 10, targetWeightKg: 45, restSeconds: 120),
    ]
  ))
  .environment(WorkoutStore())
}
