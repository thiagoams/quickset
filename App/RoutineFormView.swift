import SwiftUI

struct RoutineFormView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss

  var editing: WorkoutRoutine?

  @State private var name: String = ""
  @State private var exercises: [ExerciseTemplate] = []
  @State private var showAddExercise = false

  var body: some View {
    NavigationStack {
      Form {
        Section("Routine name") {
          TextField("e.g. Chest day", text: $name)
        }

        Section("Exercises") {
          ForEach($exercises) { $exercise in
            ExerciseRow(exercise: $exercise)
          }
          .onDelete { exercises.remove(atOffsets: $0) }
          .onMove { exercises.move(fromOffsets: $0, toOffset: $1) }

          Button("Add exercise", systemImage: "plus") {
            exercises.append(ExerciseTemplate(name: ""))
          }
          .foregroundStyle(Color.brand)
        }
      }
      .navigationTitle(editing == nil ? "New Routine" : "Edit Routine")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Save") { save() }
            .bold()
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        ToolbarItem(placement: .bottomBar) {
          EditButton()
        }
      }
      .onAppear { prefill() }
    }
  }

  private func prefill() {
    guard let r = editing else { return }
    name = r.name
    exercises = r.exercises
  }

  private func save() {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return }
    let validExercises = exercises.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    if var r = editing {
      r.name = trimmed
      r.exercises = validExercises
      store.updateRoutine(r)
    } else {
      guard store.canAddRoutine else { return }
      store.addRoutine(WorkoutRoutine(name: trimmed, exercises: validExercises))
    }
    dismiss()
  }
}

struct ExerciseRow: View {
  @Binding var exercise: ExerciseTemplate

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("Exercise name", text: $exercise.name)
        .font(.headline)

      HStack(spacing: 16) {
        LabeledContent("Sets") {
          Stepper("\(exercise.targetSets)", value: $exercise.targetSets, in: 1...10)
        }
        LabeledContent("Reps") {
          Stepper("\(exercise.targetReps)", value: $exercise.targetReps, in: 1...50)
        }
      }
      .font(.caption)

      HStack(spacing: 16) {
        LabeledContent("Weight (kg)") {
          TextField("kg", value: $exercise.targetWeightKg, format: .number)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .frame(width: 60)
        }
        LabeledContent("Rest (s)") {
          Stepper("\(exercise.restSeconds)s", value: $exercise.restSeconds, in: 15...300, step: 15)
        }
      }
      .font(.caption)
    }
    .padding(.vertical, 4)
  }
}
