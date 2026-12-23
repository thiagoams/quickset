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
    @State private var topSafeArea: CGFloat = StatusBarAppearance.windowTopInset
    @State private var didPlayOnboardingSpeechHaptic = false
    @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
    @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
    @AppStorage(AppPreferenceKey.onboardingSpeech) private var onboardingSpeech = ""
    @AppStorage(AppPreferenceKey.onboardingSpeechRoutineCount) private var onboardingSpeechRoutineCount = 0
    @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0

    private static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
    private static let homeYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
    private static let weekMark = Color(red: 0, green: 1, blue: 161 / 255)
    private static let weeklyGoal = 3
    private static let emptyPhrases = ["CHOOSE YOUR PAIN", "SHOW UP", "KEEP ON TRUCKIN'"]
    private static let cardRadius: CGFloat = 26
    private static let checkerHeight: CGFloat = 28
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

                        HomeTitleMark()
                            .padding(.horizontal, 48)
                            .padding(.top, 12)
                            .padding(.bottom, -10)
                    }
                    .homeTileEntrance(glass: usesGlassEntrance, delay: 0.04)

                    characterWeekSection
                        .padding(.horizontal, 24)
                        .homeTileEntrance(glass: usesGlassEntrance, delay: 0.08)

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
                    .padding(.horizontal, 24)

                    if setupStage == nil, !store.routines.isEmpty {
                        addRoutineBubble
                            .padding(.horizontal, 24)
                            .padding(.top, 8)
                            .homeTileEntrance(glass: usesGlassEntrance, delay: 0.28)
                    }
                }
                .padding(.bottom, 32)
                .dynamicTypeSize(.xSmall ... .accessibility1)
            }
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
            .onChange(of: isVisible) { _, visible in
                if visible {
                    syncWeekMarks(animated: true)
                    clearOnboardingSpeechIfResolved()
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

    private var shownWeekCount: Int {
        revealedWeekCount ?? min(sessionsThisWeek, Self.weeklyGoal)
    }

    private var homeSpeech: String {
        if let speechOverride { return speechOverride }
        let line = onboardingSpeech.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? "Going strong, ahn?" : line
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

    // MARK: - Title + character

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Larger type drops the week squares and lets the name, score and cards grow.
    private var usesLargeType: Bool { dynamicTypeSize >= .xxLarge }

    private var characterWeekSection: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(homeSpeech)
                    .font(.title2.weight(.black))
                    .fontWidth(.expanded)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity)
                    .id(homeSpeech)
                    .transition(.blurReplace)
            }
            .zIndex(2)

            Image("HomeSpeechTail")
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 37)
                .offset(x: -72, y: 4)
                .zIndex(2)

            characterWeekCard
                .padding(.top, -28)
                .zIndex(1)
        }
    }

    private var characterWeekCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            guard speechOverride == nil else { return }
            let askingForName = onboardingSpeech.trimmingCharacters(in: .whitespacesAndNewlines) == "GIMME ME A NAME & GO LIFT"
            if askingForName {
                showCharacterEditor = true
            } else {
                onShowHistory()
            }
        } label: {
            HStack(alignment: setupStage == nil ? .bottom : .center, spacing: 16) {
                characterAvatar
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayCharacterName)
                        .qsFont(usesLargeType ? 26 : 18, weight: .heavy)
                        .tracking(1)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if setupStage == nil {
                        weekScore
                    }
                }
                .frame(minWidth: 105, alignment: .leading)
                .offset(y: setupStage == nil ? 0 : 32)
                if setupStage == nil, !usesLargeType {
                    weekMarks
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(setupStage == nil ? "\(displayCharacterName), \(sessionsThisWeek) of \(Self.weeklyGoal) this week" : displayCharacterName)
    }

    private var weekScore: some View {
        HStack(spacing: 8) {
            Text("\(min(shownWeekCount, Self.weeklyGoal)) / \(Self.weeklyGoal)")
                .qsNumberFont(usesLargeType ? 40 : 28, weight: .black)
                .tracking(-1)
                .foregroundStyle(Self.weekMark)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text("THIS\nWEEK")
                .qsFont(usesLargeType ? 14 : 11, weight: .bold, design: .rounded)
                .multilineTextAlignment(.leading)
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: true, vertical: true)
        }
    }

    private var characterAvatar: some View {
        Color.clear
            .frame(width: 92, height: 133)
            .overlay {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Self.homeYellow)
                        .frame(width: 78, height: 68)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.black, lineWidth: 1)
                        }
                        .offset(y: 65)

                    CharacterGIFArt(name: "CharacterHome", fit: true)
                        .frame(width: 289, height: 289)
                }
                .frame(width: 72, height: 133, alignment: .top)
                .clipped()
            }
        .accessibilityLabel("Character")
    }

    private var weekMarks: some View {
        HStack(spacing: 10) {
            ForEach(0..<Self.weeklyGoal, id: \.self) { index in
                weeklyMark(filled: index < shownWeekCount)
            }
        }
    }

    private func weeklyMark(filled: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(white: 0.73))
                .frame(width: 38, height: 38)
                .offset(y: 5)

            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white)
                .frame(width: 38, height: 38)

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(white: 0.13))
                .frame(width: 30, height: 30)
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Self.weekMark)
                        .scaleEffect(filled ? 1 : 0.001)
                }
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .black))
                        .foregroundStyle(.black)
                        .scaleEffect(filled ? 1 : 0.4)
                        .opacity(filled ? 1 : 0)
                        .rotationEffect(.degrees(filled ? 0 : -16))
                        .animation(
                            .spring(response: 0.42, dampingFraction: 0.52).delay(filled ? 0.16 : 0),
                            value: filled
                        )
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .frame(width: 38, height: 38, alignment: .top)
        .padding(.bottom, 4)
    }

    private func syncWeekMarks(animated: Bool) {
        let target = min(sessionsThisWeek, Self.weeklyGoal)
        if revealedWeekCount == nil {
            revealedWeekCount = target
            return
        }
        let current = revealedWeekCount ?? 0
        guard target != current else { return }
        if !animated || target < current {
            weekMarkTask?.cancel()
            revealedWeekCount = target
            return
        }
        weekMarkTask?.cancel()
        weekMarkTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, isVisible else { return }
            var shown = current
            while shown < target {
                if shown != current {
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled, isVisible else { return }
                }
                withAnimation(.smooth(duration: 0.52)) {
                    shown += 1
                    revealedWeekCount = shown
                }
                let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
                if hapticsOn {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                }
            }
        }
    }

    // MARK: - Routines
    private var routinesList: some View {
        VStack(spacing: 16) {
            ForEach(Array(listedRoutines.enumerated()), id: \.element.id) { index, routine in
                routineCard(routine, isNext: suggestedNext?.id == routine.id)
                    .homeTileEntrance(glass: usesGlassEntrance, delay: 0.14 + Double(index) * 0.05)
            }
            ForEach(0..<emptySlotCount, id: \.self) { slot in
                emptyRoutineCard(phrase: Self.emptyPhrases[min(store.routines.count + slot, Self.emptyPhrases.count - 1)])
                    .homeTileEntrance(glass: usesGlassEntrance, delay: 0.16 + Double(store.routines.count + slot) * 0.05)
            }
        }
    }

    private func setupChoicesList(onChoose: @escaping (RoutineChoice) -> Void) -> some View {
        VStack(spacing: 16) {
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
        .preferredColorScheme(.dark)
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
            }
        )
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

    private func emptyRoutineCard(phrase: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddRoutine = true
        } label: {
            HStack(spacing: 24) {
                Image(systemName: "plus")
                    .qsFont(30, weight: .heavy)
                    .foregroundStyle(Color.routineGreen)
                    .frame(width: 64, height: 64)
                Text(phrase)
                    .qsFont(20, weight: .bold, design: .rounded)
                    .tracking(1.2)
                    .foregroundStyle(Color.routineGreen)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 100)
            .background(Color.routineGreen.opacity(0.15))
            .overlay {
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                    .strokeBorder(Color.routineGreen, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .padding(.horizontal, 16)
        .accessibilityLabel(phrase)
    }

    private func routineSymbol(isNext: Bool, index: Int) -> String {
        if isNext { return "dumbbell.fill" }
        let alts = ["dumbbell.fill", "figure.strengthtraining.functional", "figure.strengthtraining.traditional"]
        return alts[index % alts.count]
    }

    private func dateLabel(_ date: Date?) -> String {
        guard let date else { return "NEW" }
        return Self.dateFormatter.string(from: date).uppercased()
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, d MMM"
        return df
    }()
}

// MARK: - Title SVG (wordmark + ribbon)

private struct HomeTitleMark: View {
    var body: some View {
        Image("HomeWordmark")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .frame(height: 156)
            .accessibilityLabel("QuickSet")
    }
}

private struct HomeCheckerStripe: View {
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

private struct HomeRoutineCardLabel: View {
    let title: String
    let dateText: String
    var showsDateIcon = true
    let symbol: String
    let style: HomeRoutineStyle
    var onOpen: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var usesLargeType: Bool { dynamicTypeSize >= .xxLarge }

    private let iconBox: CGFloat = 64
    private let figureSize: CGFloat = 30
    private let playSize: CGFloat = 40
    private let tileMinHeight: CGFloat = 108
    private let inset: CGFloat = 16
    private let playHit: CGFloat = 72

    private let radius: CGFloat = 26
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 16) {
                routineIconBox(symbol: symbol, foreground: foreground, size: iconBox, figureSize: figureSize)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title.uppercased())
                        .font((usesLargeType ? Font.title : Font.title2).weight(.black))
                        .foregroundStyle(foreground)
                        .multilineTextAlignment(.leading)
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
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(foreground.opacity(0.7))
                }
                Spacer(minLength: 0)
                VStack(spacing: 2) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: playSize, weight: .regular))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(foreground, foreground.opacity(0.10))
                    if style == .upNext, !usesLargeType {
                        Text("UP NEXT")
                            .font(.caption.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(foreground.opacity(0.7))
                    }
                }
                .frame(minWidth: playHit)
                .accessibilityHidden(true)
            }
            .foregroundStyle(foreground)
            .padding(inset)
            .frame(maxWidth: .infinity, minHeight: usesLargeType ? 132 : tileMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: radius))
        .buttonSizing(.flexible)
        .controlSize(.small)
        .tint(background)
        .foregroundStyle(foreground)
        .accessibilityLabel(title)
        .overlay {
            shape
                .strokeBorder(border, lineWidth: 3)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .containerShape(shape)
        .padding(.horizontal, 16)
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
private struct HomeHealthPrompt: View {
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
