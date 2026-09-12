import SwiftUI

struct HomeViewNew: View {
    // MARK: - Deps
    @Bindable var store: WorkoutStore
    /// Blue "START WORKOUT" tile — starts the next routine immediately.
    var onStart: (WorkoutRoutine) -> Void
    /// Green routine card — opens the workout screen without starting yet.
    var onOpen: (WorkoutRoutine) -> Void
    /// Red sessions tile — switches to the History tab.
    var onShowHistory: () -> Void
    /// Reopen the in-progress workout screen.
    var onResumeSession: () -> Void = {}
    /// End the in-progress workout after the user confirms.
    var onEndSession: () -> Void = {}
    var morphingRoutineID: UUID? = nil
    var morphProgress: CGFloat = 0
    
    // MARK: - State
    @State private var showAddRoutine = false
    @State private var editingRoutine: WorkoutRoutine?
    @State private var showRestTimer = false
    @State private var restTimer = RestTimerManager()
    @State private var confirmEndSession = false
    @EnvironmentObject private var hkManager: HealthKitManager
    
    // MARK: - Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if store.activeSession != nil {
                        activeSessionTile
                            .tileEntrance(delay: 0.02)
                    }

                    startWorkoutTile
                        .tileEntrance(delay: 0.05)
                    
                    routinesGrid
                    
                    HStack(spacing: 12) {
                        restTile
                            .tileEntrance(delay: 0.35)
                        sessionsTile
                            .tileEntrance(delay: 0.40)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, showRestTimer ? 340 : 24)
            }
            .background(Color.black)
            .foregroundStyle(.white)
            .navigationTitle("QuickSet")
            .qsLargeTitle()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showAddRoutine = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add routine")
                }
            }
            .sheet(isPresented: $showAddRoutine) {
                RoutineFormView()
            }
            .sheet(item: $editingRoutine) { routine in
                RoutineFormView(editing: routine)
            }
            .sheet(isPresented: $showRestTimer, onDismiss: {
                if restTimer.isFinished {
                    restTimer.reset()
                }
            }) {
                RestSheet(
                    timer: restTimer,
                    showsAdjustButtons: true,
                    zone: hkManager.heartRateZone,
                    onAdjust: { restTimer.adjust(by: $0) },
                    onSkip: {
                        restTimer.reset()
                        showRestTimer = false
                    },
                    onClose: {
                        showRestTimer = false
                    }
                )
                .presentationDetents([.height(328)])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .height(328)))
                .presentationBackground(hkManager.heartRateZone?.restColor ?? Color.brand)
            }
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .alert("End workout?", isPresented: $confirmEndSession) {
            Button("End", role: .destructive) { onEndSession() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This finishes the session that’s in progress.")
        }
    }
    
    // MARK: - Lógica
    
    /// Próxima rotina na ordem da lista (round-robin após o último treino iniciado).
    private var nextRoutine: WorkoutRoutine? {
        WorkoutStore.nextRoutine(in: store.routines)
    }
    
    private var hasAnyRoutine: Bool { !store.routines.isEmpty }

    private var startWorkoutSubtitle: String {
        if let name = store.activeSession?.routineName, !name.isEmpty {
            return "RESUME: \(name.uppercased())"
        }
        if hasAnyRoutine {
            return "UP NEXT: \(nextRoutine?.name.uppercased() ?? "—")"
        }
        return "ADD A ROUTINE FIRST"
    }

    /// Under 3 routines: always 3 cols (filled + empty placeholders).
    /// 3+: odd → 3/row, even → 2/row.
    private var routineGridColumnCount: Int {
      let count = store.routines.count
      if count < 3 { return 3 }
      return count.isMultiple(of: 2) ? 2 : 3
    }

    /// Slot indexes shown in the grid (0-based). Under 3 routines, pad to 3.
    private var routineSlotIndexes: [Int] {
      let count = store.routines.count
      let total = max(count, 3)
      return Array(0..<total)
    }
    
    private var sessionsThisWeek: Int {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return store.sessions.filter { ($0.endDate ?? $0.startDate) >= start }.count
    }
    
    private var sessionsLabel: String {
        sessionsThisWeek == 1 ? "1 SESSION" : "\(sessionsThisWeek) SESSIONS"
    }
    
    // MARK: - Start Workout
    private var activeSessionTile: some View {
        HStack(spacing: 10) {
            Button(action: onResumeSession) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SESSION OPEN")
                            .font(.caption.bold())
                            .opacity(0.85)
                        Text(store.activeSession?.routineName.uppercased() ?? "WORKOUT")
                            .font(.system(size: 20, weight: .black))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                confirmEndSession = true
            } label: {
                Image(systemName: "xmark")
                    .font(.body.bold())
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End workout")
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.yellow)
        .overlay(alignment: .bottom) {
            Color.black.opacity(0.25)
                .frame(height: 5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var startWorkoutTile: some View {
        TileButton(
            background: hasAnyRoutine ? .brand : .brand.opacity(0.3),
            foreground: .white,
            height: 280,
            action: {
                if store.activeSession != nil {
                    onResumeSession()
                } else if let next = nextRoutine {
                    onStart(next)
                }
            }
        ) {
            VStack(alignment: .leading) {
                Image(systemName: "dumbbell.fill")
                    .font(.title)
                Spacer()
                Text("START WORKOUT")
                    .font(.system(size: 32, weight: .black))
                Text(startWorkoutSubtitle)
                    .font(.subheadline.bold())
                    .opacity(0.8)
            }
        }
        .disabled(!hasAnyRoutine)
    }
    
    // MARK: - Routines grid
    private var routinesGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12),
            count: routineGridColumnCount
        )
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(routineSlotIndexes, id: \.self) { index in
                slotAt(index: index)
                    .tileEntrance(delay: 0.15 + Double(index) * 0.05)
            }
        }
    }

    @ViewBuilder
    private func slotAt(index: Int) -> some View {
        if index < store.routines.count {
            filledSlot(routine: store.routines[index])
        } else {
            emptySlot(number: index + 1)
        }
    }
    
    private func filledSlot(routine: WorkoutRoutine) -> some View {
        let hideCard = morphingRoutineID == routine.id && morphProgress < 0.5
        return TileButton(
            background: Self.slotGreen,
            foreground: .black,
            action: {
                onOpen(routine)
            }
        ) {
            VStack(alignment: .leading) {
                Image(systemName: "list.bullet")
                    .font(.title3)
                Spacer()
                Text(routine.name.uppercased())
                    .font(.system(size: 22, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    Image(systemName: "clock.fill")
                        .font(.caption2)
                    Text(dateLabel(routine.lastSessionDate))
                        .font(.caption.bold())
                }
            }
        }
        .reportWorkoutCardFrame(id: routine.id)
        .opacity(hideCard ? 0 : 1)
        .allowsHitTesting(!hideCard)
        .contextMenu {
            Button("Edit", systemImage: "square.and.pencil") {
                editingRoutine = routine
            }
        }
    }
    
    private static let slotGreen = Color(red: 0/255, green: 215/255, blue: 136/255)

    private func emptySlot(number: Int) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddRoutine = true
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "plus")
                    .font(.title2.bold())
                Spacer()
                Text("ADD")
                    .font(.system(size: 22, weight: .black))
                Text("ROUTINE")
                    .font(.caption.bold())
                    .opacity(0.7)
            }
            .foregroundStyle(Self.slotGreen.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 140)
            .padding(16)
            .background(Color.white.opacity(0.04))
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Self.slotGreen.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            .overlay(alignment: .topTrailing) {
                Text("\(number)")
                    .font(.caption2.bold())
                    .foregroundStyle(Self.slotGreen.opacity(0.45))
                    .padding(8)
            }
        }
        .buttonStyle(TilePressStyle())
    }
    
    private func dateLabel(_ date: Date?) -> String {
        guard let date = date else { return "NEW" }
        let df = DateFormatter()
        df.dateFormat = "EEE dd-MM"
        return df.string(from: date).uppercased()
    }
    
    // MARK: - REST tile
    private var restTile: some View {
        TileButton(
            background: .yellow,
            foreground: .black,
            action: {
                if restTimer.isActive || restTimer.isFinished {
                    showRestTimer = true
                } else {
                    restTimer.start(duration: 60)
                    showRestTimer = true
                }
            }
        ) {
            VStack(alignment: .leading) {
                Image(systemName: "stopwatch")
                    .font(.title2)
                Spacer()
                if restTimer.isActive || restTimer.isFinished {
                    Text(restTimer.isFinished ? "DONE" : restTimer.formattedTime)
                        .font(.system(size: 26, weight: .black))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.linear(duration: 0.1), value: restTimer.formattedTime)
                } else {
                    Text("REST")
                        .font(.system(size: 26, weight: .black))
                }
            }
        }
    }
    
    // MARK: - SESSIONS tile → abre histórico
    private var sessionsTile: some View {
        TileButton(
            background: .red,
            foreground: .white,
            action: {
                onShowHistory()
            }
        ) {
            VStack(alignment: .leading) {
                Image(systemName: "flame.fill")
                    .font(.title2)
                Spacer()
                Text("THIS WEEK")
                    .font(.caption.bold())
                    .opacity(0.9)
                Text(sessionsLabel)
                    .font(.system(size: 22, weight: .black))
            }
        }
    }
}
// MARK: - TileButton (reutilizável)

struct TileButton<Content: View>: View {
    let background: Color
    let foreground: Color
    var height: CGFloat = 140
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            content()
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .padding(16)
                .background(background)
                .overlay(alignment: .bottom) {
                    Color.black.opacity(0.25)
                        .frame(height: 6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(TilePressStyle())
    }
}

// MARK: - TilePressStyle (animação de tap)

struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Preview

#Preview {
    HomeViewNew(
        store: WorkoutStore(),
        onStart: { _ in },
        onOpen: { _ in },
        onShowHistory: {}
    )
    .environmentObject(HealthKitManager())
}
