import SwiftUI
import UIKit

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

    // MARK: - State
    @State private var previewRoutine: WorkoutRoutine?
    @State private var showButtonLab = false
    @State private var showAddRoutine = false
    @State private var showCharacterEditor = false
    @State private var editingRoutine: WorkoutRoutine?
    @State private var revealedWeekCount: Int?
    @State private var weekMarkTask: Task<Void, Never>?
    @State private var topSafeArea: CGFloat = StatusBarAppearance.windowTopInset
    @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
    @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
    @AppStorage(AppPreferenceKey.characterCategory) private var characterCategory = CharacterDefaults.category
    @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0

    private static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
    private static let homeYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
    private static let weekMark = Color(red: 0, green: 1, blue: 161 / 255)
    private static let weeklyGoal = 3
    private static let emptyPhrases = ["CHOOSE YOUR PAIN", "SHOW UP", "KEEP ON TRUCKIN'"]
    private static let cardRadius: CGFloat = 26
    private static let checkerHeight: CGFloat = 28

    // MARK: - Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 0) {
                        scrollingTopChrome

                        VStack(spacing: -24) {
                            HomeTitleMark(onTitleTap: { showButtonLab = true })
                                .padding(.horizontal, 24)
                                .padding(.top, 12)
                                .padding(.bottom, 10)
                                .zIndex(1)

                            HomeCheckerStripe(square: 14)
                                .frame(height: Self.checkerHeight)
                                .frame(width: 360, height: Self.checkerHeight)
                                .accessibilityHidden(true)
                        }
                    }
                    .tileEntrance(delay: 0.04)

                    characterWeekSection
                        .padding(.horizontal, 24)
                        .tileEntrance(delay: 0.08)

                    routinesList
                        .padding(.horizontal, 24)

                    addRoutineBubble
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .tileEntrance(delay: 0.28)
                }
                .padding(.bottom, 32)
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
            .toolbar(showButtonLab ? .visible : .hidden, for: .navigationBar)
            .onAppear {
                topSafeArea = StatusBarAppearance.windowTopInset
                StatusBarAppearance.setHomeChromeVisible(showsHomeChrome)
                syncWeekMarks(animated: false)
            }
            .onChange(of: sessionsThisWeek) { _, _ in
                if isVisible { syncWeekMarks(animated: true) }
            }
            .onChange(of: isVisible) { _, visible in
                if visible { syncWeekMarks(animated: true) }
            }
            .onChange(of: previewRoutine) { _, _ in StatusBarAppearance.setHomeChromeVisible(showsHomeChrome) }
            .onChange(of: showButtonLab) { _, _ in StatusBarAppearance.setHomeChromeVisible(showsHomeChrome) }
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

    private var shownWeekCount: Int {
        revealedWeekCount ?? min(sessionsThisWeek, Self.weeklyGoal)
    }

    private var displayCharacterName: String {
        let trimmed = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
    }

    /// Black status-bar items while the yellow home chrome is on screen.
    private var showsHomeChrome: Bool { previewRoutine == nil && !showButtonLab }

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

    private var isCharacterEmpty: Bool { store.routines.isEmpty }

    private var characterWeekSection: some View {
        VStack(spacing: 0) {
            Text("Going strong, ahn?")
                .font(.title2.weight(.black))
                .fontWidth(.expanded)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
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
            if isCharacterEmpty {
                showCharacterEditor = true
            } else {
                onShowHistory()
            }
        } label: {
            HStack(alignment: .bottom, spacing: 16) {
                characterAvatar
                VStack(alignment: .leading, spacing: 3) {
                    Text(isCharacterEmpty ? "SET NAME HERE" : displayCharacterName)
                        .font(.system(size: 18, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if isCharacterEmpty {
                        Text("SET YOUR WEEKLY GOAL")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.white.opacity(0.6))
                    } else {
                        HStack(spacing: 8) {
                            Text("\(min(shownWeekCount, Self.weeklyGoal)) / \(Self.weeklyGoal)")
                                .font(.qsNumber(28, weight: .black))
                                .tracking(-1)
                                .foregroundStyle(Self.weekMark)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .contentTransition(.numericText())
                            Text("THIS\nWEEK")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .multilineTextAlignment(.leading)
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.8))
                                .fixedSize(horizontal: true, vertical: true)
                        }
                    }
                }
                .frame(minWidth: 105, alignment: .leading)
                if isCharacterEmpty {
                    Spacer(minLength: 0)
                    Image(systemName: "pencil")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                } else {
                    weekMarks
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        Button(action: onTitleTap) {
            Image("HomeWordmark")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("QuickSet")
        .accessibilityHint("Opens the button lab")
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
