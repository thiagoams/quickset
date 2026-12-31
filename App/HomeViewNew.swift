import SwiftUI
import UIKit

/// Post-onboarding setup that takes the place of the routine tiles.
enum HomeSetupStage {
    case choose(onChoose: (RoutineChoice) -> Void)
    case connectHealth(onContinue: () -> Void)
}

struct HomeViewNew: View {
    // MARK: - Deps
    @Bindable var store: WorkoutStore
    /// Play on a routine card — starts that routine immediately.
    var onStart: (WorkoutRoutine) -> Void
    /// Character week card — switches to the History tab.
    var onShowHistory: () -> Void
    var morphingRoutineID: UUID? = nil
    var morphProgress: CGFloat = 0
    /// False while a workout cover is up, so the week-mark fill plays on return.
    var isVisible: Bool = true
    /// Goes up when a finished workout comes back here: closes what is open and scrolls to the top.
    var landings = 0
    /// Replaces the speech bubble line without touching the stored onboarding speech.
    var speechOverride: String? = nil
    /// Hides the week score and swaps the routine tiles for a setup step.
    var setupStage: HomeSetupStage? = nil

    // MARK: - State
    @State private var previewRoutine: WorkoutRoutine?
    @State private var showAddRoutine = false
    @State private var showCharacterEditor = false
    @State private var editingRoutine: WorkoutRoutine?
    @State private var routinePendingDelete: WorkoutRoutine?
    @State private var revealedWeekCount: Int?
    @State private var weekMarkTask: Task<Void, Never>?
    /// Workouts already celebrated by the week marks. Goes past the goal.
    @State private var revealedSessions = 0
    /// One more hop for the whole row, for a workout beyond the goal.
    @State private var extraHops = 0
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var topSafeArea: CGFloat = StatusBarAppearance.windowTopInset
    @State private var didPlayOnboardingSpeechHaptic = false
    @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
    @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
    @AppStorage(AppPreferenceKey.onboardingSpeech) private var onboardingSpeech = ""
    @AppStorage(AppPreferenceKey.onboardingSpeechRoutineCount) private var onboardingSpeechRoutineCount = 0
    @AppStorage(AppPreferenceKey.weeklyGoal) private var weeklyGoal = CharacterDefaults.weeklyGoal

    static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
    static let homeYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
    static let checkerHeight: CGFloat = 28
    /// Entrances run per tile on appear, so swaps only need the exit.
    private static let stageSwap = AsymmetricTransition(insertion: .identity, removal: GlassExitTransition())

    private var usesGlassEntrance: Bool { speechOverride != nil }

    // MARK: - Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 0) {
                        scrollingTopChrome
                        header
                    }
                    .homeTileEntrance(glass: usesGlassEntrance, delay: 0.04)

                    ZStack(alignment: .top) {
                        switch setupStage {
                        case .choose(let onChoose):
                            setupChoicesList(onChoose: onChoose)
                                .transition(Self.stageSwap)
                        case .connectHealth(let onContinue):
                            HomeHealthPrompt(onContinue: onContinue)
                                .transition(Self.stageSwap)
                        case nil:
                            routinesList
                                .transition(Self.stageSwap)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 32)
                .dynamicTypeSize(.xSmall ... .accessibility1)
            }
            .scrollPosition($scroll)
            // The system's shade under the clock would dirty the yellow.
            .scrollEdgeEffectHidden(true, for: .top)
            .background(Self.screenBackground)
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, offset in
                StatusBarAppearance.setHomeYellowUnderStatusBar(statusBarOverYellow(scrollY: offset))
            }
            .foregroundStyle(.white)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                topSafeArea = StatusBarAppearance.windowTopInset
                StatusBarAppearance.setHomeChromeVisible(showsHomeChrome)
                syncWeekMarks(animated: false)
                playOnboardingSpeechHaptic()
                clearOnboardingSpeechIfResolved()
            }
            .onChange(of: sessionsThisWeek) { _, _ in
                if isVisible { syncWeekMarks(animated: true) }
            }
            .onChange(of: weeklyGoal) { _, _ in syncWeekMarks(animated: false) }
            .onChange(of: isVisible) { _, visible in
                if visible {
                    syncWeekMarks(animated: true)
                    clearOnboardingSpeechIfResolved()
                } else {
                    weekMarkTask?.cancel()
                }
            }
            .onChange(of: landings) { _, _ in
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    previewRoutine = nil
                    showAddRoutine = false
                    scroll.scrollTo(edge: .top)
                }
            }
            .onChange(of: store.routines.count) { _, _ in
                clearOnboardingSpeechIfResolved()
            }
            .onChange(of: characterName) { _, _ in
                clearOnboardingSpeechIfResolved()
            }
            .onChange(of: previewRoutine) { _, _ in StatusBarAppearance.setHomeChromeVisible(showsHomeChrome) }
            .onChange(of: showAddRoutine) { _, _ in StatusBarAppearance.setHomeChromeVisible(showsHomeChrome) }
            .navigationDestination(item: $previewRoutine) { routine in
                RoutinePreviewView(routine: routine) {
                    let live = store.routines.first(where: { $0.id == routine.id }) ?? routine
                    onStart(live)
                }
            }
            .navigationDestination(isPresented: $showAddRoutine) {
                RoutineEditorView(createsRoutine: true)
            }
            .sheet(item: $editingRoutine) { routine in
                NavigationStack { RoutineEditorView(routine: routine) }
            }
            .alert(
                "Delete this routine?",
                isPresented: Binding(
                    get: { routinePendingDelete != nil },
                    set: { if !$0 { routinePendingDelete = nil } }
                )
            ) {
                Button("Delete", role: .destructive) {
                    if let routine = routinePendingDelete {
                        if previewRoutine?.id == routine.id { previewRoutine = nil }
                        if editingRoutine?.id == routine.id { editingRoutine = nil }
                        store.deleteRoutine(id: routine.id)
                    }
                    routinePendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    routinePendingDelete = nil
                }
            } message: {
                Text("This can’t be undone.")
            }
            .sheet(isPresented: $showCharacterEditor) {
                CharacterEditSheet(
                    name: $characterName,
                    catchphrase: $characterCatchphrase,
                    weeklyGoal: $weeklyGoal
                )
            }
        }
        .background(Self.screenBackground)
        .preferredColorScheme(.dark)
    }

    // MARK: - Lógica

    /// The tile to start from: the one whose turn it is or, before anyone has trained, the first.
    private var suggestedNext: WorkoutRoutine? {
        hasTrained ? WorkoutStore.nextRoutine(in: store.routines) : store.routines.first
    }

    private var hasTrained: Bool {
        store.routines.contains { $0.lastSessionDate != nil }
    }

    /// Suggested next first when it exists; otherwise keep list order.
    private var listedRoutines: [WorkoutRoutine] {
        guard let next = suggestedNext else { return store.routines }
        return [next] + store.routines.filter { $0.id != next.id }
    }

    private var sessionsThisWeek: Int { store.workoutsThisWeek }

    private var shownWeekCount: Int {
        revealedWeekCount ?? min(sessionsThisWeek, weeklyGoal)
    }

    private var homeSpeech: String {
        let line = (speechOverride ?? onboardingSpeech).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return "Going strong, ahn?" }
        // The onboarding lines are saved in capitals, too loud at this size.
        guard line == line.uppercased() else { return line }
        return line.prefix(1) + line.dropFirst().lowercased()
    }

    /// Sharp tap when the post-onboarding line first shows.
    private func playOnboardingSpeechHaptic() {
        guard !didPlayOnboardingSpeechHaptic else { return }
        let line = onboardingSpeech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        didPlayOnboardingSpeechHaptic = true
        let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
        guard hapticsOn else { return }
        let impact = UIImpactFeedbackGenerator(style: .rigid)
        impact.prepare()
        impact.impactOccurred(intensity: 1)
    }

    /// Drops the post-onboarding line once the person does what it asks.
    private func clearOnboardingSpeechIfResolved() {
        guard speechOverride == nil else { return }
        let line = onboardingSpeech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        if line == "SET UP A ROUTINE, C'MON!" {
            if store.routines.count > onboardingSpeechRoutineCount { onboardingSpeech = "" }
            return
        }
        let name = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name.caseInsensitiveCompare(CharacterDefaults.name) != .orderedSame {
            onboardingSpeech = ""
        }
    }

    private var displayCharacterName: String {
        let trimmed = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
    }

    /// Black status-bar items while the yellow home chrome is on screen.
    private var showsHomeChrome: Bool { previewRoutine == nil && !showAddRoutine }

    private var scrollingTopChrome: some View {
        HomeCheckerStripe(square: 14)
            .frame(height: Self.checkerHeight)
            .frame(maxWidth: .infinity)
            .padding(.top, topSafeArea)
            .background(alignment: .top) {
                Self.homeYellow
                    .frame(height: topSafeArea + Self.checkerHeight + 500)
                    .offset(y: -500)
            }
            .accessibilityHidden(true)
    }

    /// Black icons while the status bar is still mostly yellow; white once dark content takes over.
    private func statusBarOverYellow(scrollY: CGFloat) -> Bool {
        let y = max(0, scrollY)
        let yellowHeight = topSafeArea + Self.checkerHeight
        let darkInStatusBar = max(0, y + topSafeArea - yellowHeight)
        return darkInStatusBar < topSafeArea * 0.4
    }

    // MARK: - Header

    /// Wordmark, the character's line and the week, beside the character on its yellow banner.
    private var header: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            guard speechOverride == nil else { return }
            let askingForName = onboardingSpeech.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("A NAME & GO LIFT")
            if askingForName {
                showCharacterEditor = true
            } else {
                onShowHistory()
            }
        } label: {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Image("HomeWordmark")
                        .resizable()
                        // Fills the column on purpose: the words stretch a little with the screen.
                        .frame(maxWidth: 290)
                        .frame(height: 96)
                        .padding(.trailing, 12)
                    Text(homeSpeech)
                        .qsFont(19, weight: .bold)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(homeSpeech)
                        .transition(.blurReplace)
                        .padding(.top, 12)
                    if setupStage == nil {
                        weekMarks
                            .padding(.top, 8)
                    }
                }
                .padding(.top, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                HomeCharacterBanner()
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 24)
            .padding(.trailing, 26)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(displayCharacterName): \(homeSpeech)")
        .accessibilityValue(setupStage == nil ? "\(sessionsThisWeek) of \(weeklyGoal) workouts this week" : "")
    }

    private var weekMarks: some View {
        // Seven take the whole width, so the words go under them.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { weekMarksRow }
            VStack(alignment: .leading, spacing: 4) { weekMarksRow }
        }
    }

    @ViewBuilder
    private var weekMarksRow: some View {
        HStack(spacing: 5) {
            ForEach(0..<weeklyGoal, id: \.self) { index in
                HomeWeekMark(
                    filled: index < shownWeekCount,
                    extraHops: extraHops,
                    order: index
                )
            }
        }
        Text("this week")
            .qsFont(14, weight: .semibold)
            .foregroundStyle(Color(red: 166 / 255, green: 166 / 255, blue: 174 / 255))
            .lineLimit(1)
    }

    private func syncWeekMarks(animated: Bool) {
        let sessions = sessionsThisWeek
        let target = min(sessions, weeklyGoal)
        guard let current = revealedWeekCount else {
            revealedWeekCount = target
            revealedSessions = sessions
            return
        }
        guard target != current else {
            // The row was already full: all of it hops.
            guard animated, sessions > revealedSessions else {
                revealedSessions = min(revealedSessions, sessions)
                return
            }
            weekMarkTask?.cancel()
            weekMarkTask = Task { @MainActor in
                try? await Task.sleep(for: Self.weekMarkDelay)
                guard !Task.isCancelled else { return }
                revealedSessions = sessions
                extraHops += 1
                await playHopHaptic()
            }
            return
        }
        if !animated || target < current {
            weekMarkTask?.cancel()
            revealedWeekCount = target
            revealedSessions = sessions
            return
        }
        weekMarkTask?.cancel()
        weekMarkTask = Task { @MainActor in
            try? await Task.sleep(for: Self.weekMarkDelay)
            guard !Task.isCancelled else { return }
            var shown = current
            while shown < target {
                if shown != current {
                    guard !Task.isCancelled else { return }
                }
                shown += 1
                revealedWeekCount = shown
                revealedSessions = shown == target ? sessions : shown
                await playHopHaptic()
            }
        }
    }

    /// Time to see the Home, and the kettlebell still gray.
    private static let weekMarkDelay = Duration.milliseconds(650)

    /// A tick on the way up and a thud on landing. Lasts as long as the hop.
    private func playHopHaptic() async {
        let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
        if hapticsOn { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        try? await Task.sleep(for: .milliseconds(430))
        if hapticsOn { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    }

    // MARK: - Routines
    private var routinesList: some View {
        VStack(spacing: 12) {
            ForEach(Array(listedRoutines.enumerated()), id: \.element.id) { index, routine in
                routineCard(routine, isNext: suggestedNext?.id == routine.id)
                    .homeTileEntrance(glass: usesGlassEntrance, delay: 0.14 + Double(index) * 0.05)
            }
            newRoutineCard
                .homeTileEntrance(glass: usesGlassEntrance, delay: 0.16 + Double(store.routines.count) * 0.05)
        }
    }

    private func setupChoicesList(onChoose: @escaping (RoutineChoice) -> Void) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(RoutineChoice.allCases.enumerated()), id: \.element) { index, choice in
                HomeSetupChoiceCard(
                    choice: choice,
                    symbol: routineSymbol(isNext: false, index: index),
                    style: choice == .abc ? .upNext : .queued
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onChoose(choice)
                }
                .homeTileEntrance(glass: usesGlassEntrance, delay: 0.14 + Double(index) * 0.05)
            }
        }
    }

    private func routineCard(_ routine: WorkoutRoutine, isNext: Bool) -> some View {
        let hideCard = morphingRoutineID == routine.id && morphProgress < 0.5
        return HomeRoutineCard(
            routine: routine,
            eyebrow: isNext ? (hasTrained ? "Up next" : "Start here") : nil
        ) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            previewRoutine = store.routines.first(where: { $0.id == routine.id }) ?? routine
        }
        .reportWorkoutCardFrame(id: routine.id)
        .opacity(hideCard ? 0 : 1)
        .allowsHitTesting(!hideCard)
        .contextMenu {
            Button("Edit", systemImage: "square.and.pencil") {
                editingRoutine = routine
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                routinePendingDelete = routine
            }
        }
    }

    private var newRoutineCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddRoutine = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .fontWeight(.bold)
                Text("New routine")
                    .fontWeight(.semibold)
            }
            .font(.body)
            .foregroundStyle(Color.routineGreen)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 84)
            .overlay {
                RoundedRectangle(cornerRadius: HomeRoutineCard.radius, style: .continuous)
                    .strokeBorder(Color.routineGreen.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            .contentShape(.rect(cornerRadius: HomeRoutineCard.radius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
    }

    private func routineSymbol(isNext: Bool, index: Int) -> String {
        if isNext { return "dumbbell.fill" }
        let alts = ["dumbbell.fill", "figure.strengthtraining.functional", "figure.strengthtraining.traditional"]
        return alts[index % alts.count]
    }
}

/// The character's face coming out of its yellow square.
struct HomeCharacterAvatar: View {
    var body: some View {
        Color.clear
            .frame(width: 92, height: 133)
            .overlay {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(HomeViewNew.homeYellow)
                        .frame(width: 78, height: 68)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.black, lineWidth: 1)
                        }
                        .offset(y: 65)

                    CharacterHomeArt()
                        .frame(width: 289, height: 289)
                }
                .frame(width: 72, height: 133, alignment: .top)
                .clipped()
            }
        .accessibilityLabel("Character")
    }
}

// MARK: - Header pieces

/// The yellow of the stripe running down behind the character.
private struct HomeCharacterBanner: View {
    var body: some View {
        HomeViewNew.homeYellow
            .frame(width: 98)
            .frame(minHeight: 180, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                CharacterHomeArt()
                    .frame(width: 233, height: 233)
                    .offset(x: -3)
                    .frame(width: 98, height: 116, alignment: .top)
            }
            .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16, style: .continuous))
    }
}

/// One workout of the week. Crouches, jumps and lands when it turns green.
private struct HomeWeekMark: View {
    var filled: Bool
    var extraHops: Int
    var order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Hop: CaseIterable {
        case rest, crouch, air, land
    }

    private struct Trigger: Equatable {
        var filled: Bool
        var extraHops: Int
    }

    var body: some View {
        HomeKettlebell()
            .fill(filled ? Color(red: 0, green: 1, blue: 161 / 255) : Color(red: 52 / 255, green: 52 / 255, blue: 59 / 255))
            .animation(.easeOut(duration: 0.16).delay(reduceMotion ? 0 : 0.1), value: filled)
            .frame(width: 25, height: 30)
            .phaseAnimator(Hop.allCases, trigger: Trigger(filled: filled, extraHops: extraHops)) { mark, hop in
                let isStill = reduceMotion || !filled
                mark
                    .scaleEffect(isStill ? CGSize(width: 1, height: 1) : stretch(hop), anchor: .bottom)
                    .rotationEffect(.degrees(!isStill && hop == .air ? -12 : 0))
                    .offset(y: !isStill && hop == .air ? -13 : 0)
            } animation: { hop in
                switch hop {
                case .crouch: .easeOut(duration: 0.1).delay(extraHops > 0 ? Double(order) * 0.08 : 0)
                case .air: .easeOut(duration: 0.18)
                case .land: .easeIn(duration: 0.15)
                case .rest: .spring(duration: 0.45, bounce: 0.55)
                }
            }
            .zIndex(filled ? 1 : 0)
    }

    private func stretch(_ hop: Hop) -> CGSize {
        switch hop {
        case .rest: CGSize(width: 1, height: 1)
        case .crouch: CGSize(width: 1.2, height: 0.76)
        case .air: CGSize(width: 1.1, height: 1.2)
        case .land: CGSize(width: 1.28, height: 0.74)
        }
    }
}

/// Drawn on a 25 x 30 grid: a round body with a flat base, and the handle over it.
private struct HomeKettlebell: Shape {
    func path(in rect: CGRect) -> Path {
        var handle = Path()
        handle.move(to: CGPoint(x: 7, y: 14))
        handle.addLine(to: CGPoint(x: 5.6, y: 6.2))
        handle.addCurve(to: CGPoint(x: 9, y: 2), control1: CGPoint(x: 5.2, y: 3.6), control2: CGPoint(x: 6.6, y: 2))
        handle.addLine(to: CGPoint(x: 16, y: 2))
        handle.addCurve(to: CGPoint(x: 19.4, y: 6.2), control1: CGPoint(x: 18.4, y: 2), control2: CGPoint(x: 19.8, y: 3.6))
        handle.addLine(to: CGPoint(x: 18, y: 14))

        var ball = Path()
        ball.move(to: CGPoint(x: 12.5, y: 9))
        ball.addCurve(to: CGPoint(x: 2, y: 19), control1: CGPoint(x: 6.5, y: 9), control2: CGPoint(x: 2, y: 13.3))
        ball.addCurve(to: CGPoint(x: 6.6, y: 28.3), control1: CGPoint(x: 2, y: 23), control2: CGPoint(x: 3.8, y: 26.3))
        ball.addCurve(to: CGPoint(x: 8.8, y: 29), control1: CGPoint(x: 7.3, y: 28.8), control2: CGPoint(x: 7.9, y: 29))
        ball.addLine(to: CGPoint(x: 16.2, y: 29))
        ball.addCurve(to: CGPoint(x: 18.4, y: 28.3), control1: CGPoint(x: 17.1, y: 29), control2: CGPoint(x: 17.7, y: 28.8))
        ball.addCurve(to: CGPoint(x: 23, y: 19), control1: CGPoint(x: 21.2, y: 26.3), control2: CGPoint(x: 23, y: 23))
        ball.addCurve(to: CGPoint(x: 12.5, y: 9), control1: CGPoint(x: 23, y: 13.3), control2: CGPoint(x: 18.5, y: 9))
        ball.closeSubpath()

        return handle.strokedPath(StrokeStyle(lineWidth: 4))
            .union(ball)
            .applying(CGAffineTransform(scaleX: rect.width / 25, y: rect.height / 30))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

struct HomeCheckerStripe: View {
    var square: CGFloat

    private let yellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
    private let dark = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)

    var body: some View {
        Canvas { context, size in
            let columns = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<rows {
                for column in 0..<columns {
                    let color = (row + column).isMultiple(of: 2) ? yellow : dark
                    context.fill(
                        Path(CGRect(
                            x: CGFloat(column) * square,
                            y: CGFloat(row) * square,
                            width: square,
                            height: square
                        )),
                        with: .color(color)
                    )
                }
            }
        }
        .clipped()
    }
}

// MARK: - Routine card

private enum HomeRoutineStyle {
    case upNext
    case queued
}

private struct HomeRoutineCard: View {
    static let radius: CGFloat = 28

    let routine: WorkoutRoutine
    /// Only on the tile to start from, which is also the blue one.
    let eyebrow: String?
    var onOpen: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 52

    private var isNext: Bool { eyebrow != nil }

    private var lifts: String {
        routine.exercises.map(\.name).joined(separator: ", ")
    }

    private var daysSince: Int? {
        guard let last = routine.lastSessionDate else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: .now)).day
        return max(0, days ?? 0)
    }

    private var unit: String {
        switch daysSince {
        case nil: routine.exercises.count == 1 ? "exercise" : "exercises"
        case 0: "today"
        case 1: "day ago"
        default: "days ago"
        }
    }

    private var spokenCount: String {
        daysSince == 0 ? "Done today" : "\(daysSince ?? routine.exercises.count) \(unit)"
    }

    /// One line at full size; a longer name wraps in tight, slightly smaller lines.
    private var title: some View {
        let name = Text(routine.name.uppercased())
        let small = titleSize * 0.88
        return ViewThatFits(in: .horizontal) {
            name
                .font(.system(size: titleSize, weight: .black).width(.compressed))
                .lineLimit(1)
                // The font brings more room over and under the capitals than they need.
                .padding(.vertical, titleSize * -0.115)
            name
                .font(.system(size: small, weight: .black).width(.compressed))
                .lineHeight(.exact(points: small * 0.94))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                // Tight lines leave the capitals low in their box.
                .offset(y: small * -0.12)
        }
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    if let eyebrow {
                        Text(eyebrow)
                            .font(.subheadline.weight(.bold))
                    }
                    title
                    if !lifts.isEmpty {
                        Text(lifts)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 0) {
                    if daysSince == 0 {
                        Image(systemName: "checkmark")
                            .qsFont(34, weight: .black)
                            .frame(minHeight: 50)
                    } else {
                        Text("\(daysSince ?? routine.exercises.count)")
                            .qsNumberFont(48, weight: .black)
                    }
                    Text(unit)
                        .font(.footnote.weight(.semibold))
                }
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 64)
            }
            .foregroundStyle(isNext ? .white : .black)
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: isNext ? 132 : 112)
            .background(isNext ? Color.brand : Color.routineGreen, in: .rect(cornerRadius: Self.radius, style: .continuous))
            .contentShape([.interaction, .contextMenuPreview], .rect(cornerRadius: Self.radius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel([eyebrow, routine.name].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(spokenCount)
    }
}

private func routineIconBox(symbol: String, foreground: Color, size: CGFloat = 64, figureSize: CGFloat = 30) -> some View {
    Image(systemName: symbol)
        .font(.system(size: figureSize, weight: .heavy))
        .foregroundStyle(foreground)
        .frame(width: size, height: size)
        .background(Color.black.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
}

// MARK: - Setup

/// Routine card chrome carrying an onboarding plan choice instead of a routine.
private struct HomeSetupChoiceCard: View {
    let choice: RoutineChoice
    let symbol: String
    let style: HomeRoutineStyle
    var onChoose: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var usesLargeType: Bool { dynamicTypeSize >= .xxLarge }

    private let radius: CGFloat = 26
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    var body: some View {
        Button(action: onChoose) {
            HStack(alignment: .top, spacing: 16) {
                routineIconBox(symbol: symbol, foreground: foreground)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(choice.title.uppercased())
                            .font((usesLargeType ? Font.title : Font.title2).weight(.black))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        if let cadence = choice.cadence {
                            Text(cadence)
                                .font(.caption.weight(.bold))
                                .fontDesign(.rounded)
                                .tracking(1.2)
                                .lineLimit(1)
                                .foregroundStyle(foreground.opacity(0.7))
                        }
                    }
                    Text(choice.blurb)
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .tracking(1.2)
                        .foregroundStyle(foreground.opacity(0.7))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(foreground)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: usesLargeType ? 132 : 108, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: radius))
        .buttonSizing(.flexible)
        .controlSize(.small)
        .tint(background)
        .foregroundStyle(foreground)
        .overlay {
            shape
                .strokeBorder(border, lineWidth: 3)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .containerShape(shape)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(choice.title)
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

/// Health connect copy from `HealthConnectSheet`, laid out as the home's empty state.
struct HomeHealthPrompt: View {
    var onContinue: () -> Void

    @State private var heartBeat = 0

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "heart.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.35))
                .symbolEffect(.bounce, value: heartBeat)
                .frame(width: 68, height: 68)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .glassEntrance(delay: 0.08, rise: 16, startScale: 0.6)

            Text("Connect to Apple Health to start")
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 24)
                .glassEntrance(delay: 0.16, rise: 20)

            Text("QuickSet needs access to Apple Health to track your gym activity and progress.")
                .font(.body)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .glassEntrance(delay: 0.22, rise: 20)

            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.caption.weight(.semibold))
                Text("Your health data stays on your device.")
                    .font(.subheadline)
            }
            .padding(.top, 40)
            .glassEntrance(delay: 0.3, rise: 16)

            Button(action: onContinue) {
                Text("Continue")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(TilePressStyle())
            .padding(.top, 18)
            .glassEntrance(delay: 0.36, rise: 24)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(520))
            heartBeat += 1
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 24)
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
        onShowHistory: {}
    )
    .environmentObject(HealthKitManager())
}
