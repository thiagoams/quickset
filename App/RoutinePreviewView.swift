import SwiftUI

/// Home push — read a routine before starting it. Does not start tracking.
struct RoutinePreviewView: View {
    let routine: WorkoutRoutine
    var onStart: () -> Void

    @Environment(WorkoutStore.self) private var store
    @State private var isEditing = false

    static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)

    private var currentRoutine: WorkoutRoutine {
        store.routines.first(where: { $0.id == routine.id }) ?? routine
    }

    var body: some View {
        let routine = currentRoutine
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(routine)
                    .padding(.horizontal, 8)
                RoutineExerciseTable(exercises: routine.exercises)
            }
            .padding(.top, 8)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Self.screenBackground.ignoresSafeArea())
        .safeAreaBar(edge: .bottom, spacing: 0) {
            // A workout already going has its own bar down there, with resume and finish.
            if store.activeSession == nil {
                RoutinePrimaryButton(title: "Start Workout", systemImage: "play.fill") {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onStart()
                }
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { isEditing = true }
                    .accessibilityLabel("Edit routine")
            }
        }
        .toolbar(.visible, for: .navigationBar)
        // Start Workout takes the bottom of the screen, as in the editor.
        .toolbar(.hidden, for: .tabBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .navigationDestination(isPresented: $isEditing) {
            RoutineEditorView(routine: currentRoutine)
        }
    }

    // MARK: - Header

    private func header(_ routine: WorkoutRoutine) -> some View {
        let exercises = routine.exercises
        let sets = exercises.reduce(0) { $0 + $1.targetSets }
        return VStack(alignment: .leading, spacing: 14) {
            BensoletaStyle.text(
                routine.name.uppercased(),
                font: .largeTitle.scaled(by: 1.3).weight(.black),
                digits: .system(.largeTitle, design: .rounded).scaled(by: 1.3).weight(.black)
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(routine.name)
            .accessibilityAddTraits(.isHeader)

            if !exercises.isEmpty {
                HStack(spacing: 20) {
                    stat("\(exercises.count)", exercises.count == 1 ? "exercise" : "exercises")
                    divider
                    stat("\(sets)", sets == 1 ? "set" : "sets")
                    if let minutes = exercises.estimatedMinutes {
                        divider
                        stat("~\(minutes)", "min")
                            .accessibilityLabel("About \(minutes) minutes")
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .qsNumberFont(28, weight: .heavy)
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.14))
            .frame(width: 1, height: 36)
            .accessibilityHidden(true)
    }
}
