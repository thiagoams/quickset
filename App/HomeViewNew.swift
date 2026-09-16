import SwiftUI

struct HomeViewNew: View {
    // MARK: - Deps
    @Bindable var store: WorkoutStore
    /// Play on a routine card — starts that routine immediately.
    var onStart: (WorkoutRoutine) -> Void
    /// Character week card — switches to the History tab.
    var onShowHistory: () -> Void
    var morphingRoutineID: UUID? = nil
    var morphProgress: CGFloat = 0

    // MARK: - State
    @State private var previewRoutine: WorkoutRoutine?
    @State private var showButtonLab = false
    @State private var showAddRoutine = false
    @State private var showCharacterEditor = false
    @State private var editingRoutine: WorkoutRoutine?
    @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
    @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
    @AppStorage(AppPreferenceKey.characterCategory) private var characterCategory = CharacterDefaults.category
    @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0

    private static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
    private static let characterCard = Color(red: 33 / 255, green: 34 / 255, blue: 36 / 255)
    private static let weekMark = Color(red: 20 / 255, green: 235 / 255, blue: 156 / 255)
    private static let weeklyGoal = 3
    private static let emptyPhrases = ["CHOOSE YOUR PAIN", "SHOW UP", "KEEP ON TRUCKIN'"]
    private static let cardRadius: CGFloat = 26

    // MARK: - Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    HomeTitleMark(onTitleTap: { showButtonLab = true })
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                        .tileEntrance(delay: 0.04)

                    characterWeekCard
                        .tileEntrance(delay: 0.08)

                    routinesList

                    addRoutineBubble
                        .padding(.top, 8)
                        .tileEntrance(delay: 0.28)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .background(Self.screenBackground)
            .foregroundStyle(.white)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(showButtonLab ? .visible : .hidden, for: .navigationBar)
            .navigationDestination(item: $previewRoutine) { routine in
                RoutinePreviewView(routine: routine) {
                    let live = store.routines.first(where: { $0.id == routine.id }) ?? routine
                    onStart(live)
                }
            }
            .navigationDestination(isPresented: $showButtonLab) {
                ButtonCatalogView()
            }
            .sheet(isPresented: $showAddRoutine) {
                RoutineFormView()
            }
            .sheet(item: $editingRoutine) { routine in
                RoutineFormView(editing: routine)
            }
            .sheet(isPresented: $showCharacterEditor) {
                CharacterEditSheet(
                    name: $characterName,
                    catchphrase: $characterCatchphrase,
                    category: $characterCategory,
                    monthlySetGoalOverride: $monthlySetGoalOverride,
                    suggestedGoal: suggestedMonthlySetGoal,
                    suggestedRoutineName: goalRoutine?.name,
                    suggestedSetsPerSession: goalRoutine?.targetSetsPerSession ?? 0
                )
            }
        }
        .background(Self.screenBackground)
        .preferredColorScheme(.dark)
    }

    // MARK: - Lógica

    /// Blue “up next” only after someone already trained — otherwise every card stays green.
    private var suggestedNext: WorkoutRoutine? {
        guard store.routines.contains(where: { $0.lastSessionDate != nil }) else { return nil }
        return WorkoutStore.nextRoutine(in: store.routines)
    }

    /// Suggested next first when it exists; otherwise keep list order.
    private var listedRoutines: [WorkoutRoutine] {
        guard let next = suggestedNext else { return store.routines }
        return [next] + store.routines.filter { $0.id != next.id }
    }

    private var emptySlotCount: Int {
        max(0, Self.weeklyGoal - store.routines.count)
    }

    private var goalRoutine: WorkoutRoutine? {
        store.routines
            .filter { $0.lastSessionDate != nil }
            .max(by: { ($0.lastSessionDate ?? .distantPast) < ($1.lastSessionDate ?? .distantPast) })
            ?? store.routines.first
    }

    private var suggestedMonthlySetGoal: Int {
        CharacterDefaults.suggestedMonthlySetGoal(setsPerSession: goalRoutine?.targetSetsPerSession ?? 0)
    }

    private var sessionsThisWeek: Int {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return store.sessions.filter { ($0.endDate ?? $0.startDate) >= start }.count
    }

    private var displayCharacterName: String {
        let trimmed = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
    }

    // MARK: - Title + character

    private var isCharacterEmpty: Bool { store.routines.isEmpty }

    private var characterWeekCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if isCharacterEmpty {
                showCharacterEditor = true
            } else {
                onShowHistory()
            }
        } label: {
            HStack(spacing: 24) {
                characterAvatar
                VStack(alignment: .leading, spacing: 8) {
                    Text(isCharacterEmpty ? "SET NAME HERE" : displayCharacterName)
                        .font(.system(size: 18, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if isCharacterEmpty {
                        Text("SET YOUR WEEKLY GOAL")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.6))
                    } else {
                        HStack(spacing: 8) {
                            Text("\(min(sessionsThisWeek, Self.weeklyGoal)) / \(Self.weeklyGoal)")
                                .font(.qsNumber(20, weight: .black))
                                .foregroundStyle(Color.routineGreen)
                            Text("THIS WEEK")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
                if isCharacterEmpty {
                    Spacer(minLength: 0)
                    Image(systemName: "pencil")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                } else {
                    weekMarks
                }
            }
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.characterCard)
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isCharacterEmpty
                ? "Set character name and weekly goal"
                : "\(displayCharacterName), \(sessionsThisWeek) of \(Self.weeklyGoal) this week"
        )
    }

    private var characterAvatar: some View {
        Color.clear
            .frame(width: 64, height: 64)
            .overlay {
                CharacterGIFArt(name: "CharacterSession0")
                    .frame(width: 120, height: 120)
                    .offset(y: 10)
            }
            .background(Color.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.black, lineWidth: 1)
            }
    }

    private var weekMarks: some View {
        HStack(spacing: 12) {
            ForEach(0..<Self.weeklyGoal, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(index < sessionsThisWeek ? Self.weekMark : Color.white.opacity(0.2))
                    .frame(height: 28)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Routines
    private var routinesList: some View {
        VStack(spacing: 16) {
            ForEach(Array(listedRoutines.enumerated()), id: \.element.id) { index, routine in
                routineCard(routine, isNext: suggestedNext?.id == routine.id)
                    .tileEntrance(delay: 0.14 + Double(index) * 0.05)
            }
            ForEach(0..<emptySlotCount, id: \.self) { slot in
                emptyRoutineCard(phrase: Self.emptyPhrases[min(store.routines.count + slot, Self.emptyPhrases.count - 1)])
                    .tileEntrance(delay: 0.16 + Double(store.routines.count + slot) * 0.05)
            }
        }
    }

    private var addRoutineBubble: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddRoutine = true
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.routineGreen)
                .frame(minWidth: 56, minHeight: 56)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(Color.routineGreen.opacity(0.35))
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Add routine")
    }

    private func routineCard(_ routine: WorkoutRoutine, isNext: Bool) -> some View {
        let hideCard = morphingRoutineID == routine.id && morphProgress < 0.5
        return HomeRoutineCardLabel(
            title: routine.name,
            dateText: dateLabel(routine.lastSessionDate),
            showsDateIcon: routine.lastSessionDate != nil,
            symbol: routineSymbol(isNext: isNext, index: listedRoutines.firstIndex(where: { $0.id == routine.id }) ?? 0),
            style: isNext ? .upNext : .queued,
            onOpen: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                previewRoutine = store.routines.first(where: { $0.id == routine.id }) ?? routine
            },
            onStart: {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onStart(routine)
            }
        )
        .reportWorkoutCardFrame(id: routine.id)
        .opacity(hideCard ? 0 : 1)
        .allowsHitTesting(!hideCard)
        .contextMenu {
            Button("Edit", systemImage: "square.and.pencil") {
                editingRoutine = routine
            }
        }
    }

    private func emptyRoutineCard(phrase: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddRoutine = true
        } label: {
            HStack(spacing: 24) {
                Image(systemName: "plus")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(Color.routineGreen)
                    .frame(width: 64, height: 64)
                Text(phrase)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(Color.routineGreen)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 100)
            .background(Color.routineGreen.opacity(0.15))
            .overlay {
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                    .strokeBorder(Color.routineGreen, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(phrase)
    }

    private func routineSymbol(isNext: Bool, index: Int) -> String {
        if isNext { return "dumbbell.fill" }
        let alts = ["dumbbell.fill", "figure.strengthtraining.functional", "figure.strengthtraining.traditional"]
        return alts[index % alts.count]
    }

    private func dateLabel(_ date: Date?) -> String {
        guard let date else { return "NEW" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM"
        return df.string(from: date).uppercased()
    }
}

// MARK: - Title SVG (wordmark + ribbon)

private struct HomeTitleMark: View {
    var onTitleTap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTitleTap) {
                Image("HomeWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("QuickSet")
            .accessibilityHint("Opens the button lab")
            Image("HomeRoutineBanner")
                .resizable()
                .scaledToFit()
                .padding(.horizontal, 40)
                .accessibilityLabel("Select your routine")
        }
    }
}

// MARK: - Routine card

private enum HomeRoutineStyle {
    case upNext
    case queued
}

private struct HomeRoutineCardLabel: View {
    let title: String
    let dateText: String
    var showsDateIcon = true
    let symbol: String
    let style: HomeRoutineStyle
    var onOpen: () -> Void
    var onStart: () -> Void

    @ScaledMetric(relativeTo: .title2) private var iconBox: CGFloat = 64
    @ScaledMetric(relativeTo: .title) private var figureSize: CGFloat = 30
    @ScaledMetric(relativeTo: .largeTitle) private var playSize: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var tileMinHeight: CGFloat = 108
    @ScaledMetric(relativeTo: .body) private var inset: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var playHit: CGFloat = 72

    private let radius: CGFloat = 26
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(action: onOpen) {
                HStack(spacing: 16) {
                    routineIconBox(symbol: symbol, foreground: foreground, size: iconBox, figureSize: figureSize)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title.uppercased())
                            .font(.title2.weight(.black))
                            .foregroundStyle(foreground)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 8) {
                            if showsDateIcon {
                                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                                    .font(.caption.weight(.bold))
                            }
                            Text(dateText)
                                .font(.caption.weight(.bold))
                                .fontDesign(.rounded)
                                .tracking(1.2)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(foreground.opacity(0.7))
                    }
                    Spacer(minLength: 0)
                    Color.clear
                        .frame(width: playHit)
                }
                .foregroundStyle(foreground)
                .padding(inset)
                .frame(maxWidth: .infinity, minHeight: tileMinHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.roundedRectangle(radius: radius))
            .buttonSizing(.flexible)
            .controlSize(.small)
            .tint(background)
            .foregroundStyle(foreground)
            .accessibilityLabel(title)

            Button(action: onStart) {
                VStack(spacing: 2) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: playSize, weight: .regular))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(foreground, foreground.opacity(0.10))
                    if style == .upNext {
                        Text("UP NEXT")
                            .font(.caption.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(foreground.opacity(0.7))
                    }
                }
                .frame(minWidth: playHit)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            .padding(.trailing, inset)
            .zIndex(1)
            .accessibilityLabel("Start \(title)")
        }
        .overlay {
            shape
                .strokeBorder(border, lineWidth: 3)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
    }

    private var background: Color {
        style == .upNext ? Color.brand : Color.routineGreen
    }

    private var foreground: Color {
        style == .upNext ? .white : .black
    }

    private var border: Color {
        style == .upNext ? Color.white.opacity(0.5) : Color.black.opacity(0.25)
    }
}

private func routineIconBox(symbol: String, foreground: Color, size: CGFloat = 64, figureSize: CGFloat = 30) -> some View {
    Image(systemName: symbol)
        .font(.system(size: figureSize, weight: .heavy))
        .foregroundStyle(foreground)
        .frame(width: size, height: size)
        .background(Color.black.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        onShowHistory: {}
    )
    .environmentObject(HealthKitManager())
}
