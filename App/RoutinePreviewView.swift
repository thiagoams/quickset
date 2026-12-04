import SwiftUI

/// Home push — browse/edit a routine with the tab bar still visible. Does not start tracking.
struct RoutinePreviewView: View {
    let routine: WorkoutRoutine
    var onStart: () -> Void

    @Environment(WorkoutStore.self) private var store
    @State private var showRoutineForm = false
    @State private var expandedExerciseID: UUID?

    private static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)

    private var currentRoutine: WorkoutRoutine {
        store.routines.first(where: { $0.id == routine.id }) ?? routine
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                startButton
                exerciseList
            }
            .padding(.top, 8)
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(Self.screenBackground.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") {
                    showRoutineForm = true
                }
            }
        }
        .toolbarBackground(Self.screenBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showRoutineForm) {
            RoutineFormView(editing: currentRoutine)
                .environment(store)
        }
    }

    private var header: some View {
        Text(currentRoutine.name.uppercased())
            .qsFont(36, weight: .black)
            .tracking(-0.4)
            .foregroundStyle(.white)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
    }

    private var startButton: some View {
        QSGlassButton(
            title: "Start Workout",
            systemImage: "play.fill",
            tint: Color.routineGreen,
            ink: .black
        ) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onStart()
        }
        .padding(.horizontal, 8)
    }

    private var exerciseList: some View {
        VStack(spacing: 8) {
            ForEach(currentRoutine.exercises.supersetRows, id: \.first!.id) { row in
                if row.count == 2 {
                    supersetGroup(row[0], row[1])
                } else {
                    previewCard(row[0])
                }
            }

            QSGlassButton(
                title: "Add Exercise",
                systemImage: "plus",
                tint: Color(white: 0.17),
                ink: Color.brand
            ) {
                addExercise()
            }
            .padding(.top, 8)
        }
    }

    private func supersetGroup(_ first: ExerciseTemplate, _ second: ExerciseTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.caption.weight(.black))
                Text("SUPERSET")
                    .font(.caption.bold())
                    .tracking(1.2)
            }
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 4)

            previewCard(first)
            previewCard(second)
        }
        .padding(8)
        .background(
            Color.brand.opacity(0.07),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.brand.opacity(0.5), lineWidth: 1.5)
        )
    }

    private func previewCard(_ exercise: ExerciseTemplate) -> some View {
        ExerciseCard(
            exercise: exercise,
            completedSets: 0,
            loggedEntries: [],
            ownsRest: false,
            restCountdown: nil,
            isOtherRestActive: false,
            startsExpanded: exercise.id == expandedExerciseID,
            showsLogActions: false,
            onLogSet: { _, _ in },
            onToggleSet: { _, _, _ in },
            onRemoveSet: { _ in removeTemplateSet(exercise) },
            onApplyToAllSets: { reps, kg in
                saveExercise(exercise, reps: reps, weightKg: kg)
            },
            onDeleteExercise: { deleteExercise(id: exercise.id) },
            onSave: { saveExercise($0) }
        )
    }

    private func deleteExercise(id: UUID) {
        guard var next = store.routines.first(where: { $0.id == routine.id }) else { return }
        next.exercises.removeAll { $0.id == id }
        next.exercises.normalizeSupersets()
        if expandedExerciseID == id {
            expandedExerciseID = nil
        }
        store.updateRoutine(next)
    }

    private func addExercise() {
        var next = currentRoutine
        let exercise = ExerciseTemplate(name: "")
        next.exercises.append(exercise)
        expandedExerciseID = exercise.id
        store.updateRoutine(next)
    }

    private func saveExercise(_ updated: ExerciseTemplate) {
        var next = currentRoutine
        guard let idx = next.exercises.firstIndex(where: { $0.id == updated.id }) else { return }
        next.exercises[idx] = updated
        store.updateRoutine(next)
    }

    private func saveExercise(_ exercise: ExerciseTemplate, reps: Int, weightKg: Double) {
        var updated = exercise
        updated.targetReps = reps
        updated.targetWeightKg = weightKg
        saveExercise(updated)
    }

    private func removeTemplateSet(_ exercise: ExerciseTemplate) {
        var updated = exercise
        updated.targetSets = max(1, exercise.targetSets - 1)
        saveExercise(updated)
    }
}
