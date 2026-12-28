import SwiftUI

/// Home push — browse a routine with the tab bar still visible. Does not start tracking.
struct RoutinePreviewView: View {
    let routine: WorkoutRoutine
    var onStart: () -> Void

    @Environment(WorkoutStore.self) private var store
    @State private var isEditing = false

    static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
    static let startGreen = Color(red: 96 / 255, green: 210 / 255, blue: 139 / 255)
    static let exerciseCardRadius: CGFloat = 24

    private var currentRoutine: WorkoutRoutine {
        store.routines.first(where: { $0.id == routine.id }) ?? routine
    }

    var body: some View {
        ScrollView {
            preview
                .padding(.top, 12)
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
        }
        .background(Self.screenBackground.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Self.screenBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .navigationDestination(isPresented: $isEditing) {
            RoutineEditorView(routine: currentRoutine)
        }
    }

    private var preview: some View {
        let routine = currentRoutine
        let count = routine.exercises.count
        let exerciseCount = Text("^[\(count) exercise](inflect: true)")
        let minutes = routine.exercises.estimatedMinutes
        let title = Text(routine.name)
            .textCase(.uppercase)
            .font(.largeTitle.scaled(by: 1.3).weight(.black))
            .accessibilityAddTraits(.isHeader)
        let summary = Group {
            if let minutes {
                Text("\(exerciseCount) ± \(minutes) min")
                    .accessibilityLabel(Text("\(exerciseCount), about \(minutes) minutes"))
            } else {
                exerciseCount
            }
        }
        .font(.caption)

        return VStack(spacing: 22) {
            VStack(spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: 10) {
                        title.fixedSize()
                        Spacer(minLength: 0)
                        summary.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        title.fixedSize(horizontal: false, vertical: true)
                        summary
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                startButton
            }
            .padding(.horizontal, 8)

            RoutineExerciseTable(exercises: routine.exercises, onEdit: { isEditing = true })
        }
    }

    private var startButton: some View {
        let shape = RoundedRectangle(cornerRadius: 19)
        return Button {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onStart()
        } label: {
            Label("Start Workout", systemImage: "play.fill")
                .font(.headline.bold())
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Self.startGreen, in: shape)
                .padding(.bottom, 4)
                .background(Self.startGreen, in: shape)
                .overlay(alignment: .bottom) {
                    // Give the button a short, darker base like the routine tiles.
                    Color.black.opacity(0.28)
                        .frame(height: 4)
                        .clipShape(.rect(bottomLeadingRadius: 19, bottomTrailingRadius: 19))
                        .allowsHitTesting(false)
                }
                .contentShape(shape)
        }
        .buttonStyle(TilePressStyle())
    }
}
