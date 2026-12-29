import SwiftUI
import UIKit

struct HistoryView: View {
  /// Leaves for the tab where workouts start.
  var onPickWorkout: () -> Void = {}

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var selectedSession: WorkoutSession?
  @State private var sessionPendingDelete: WorkoutSession?
  @State private var selectedMonth: HistoryMonth?
  /// How far the room photo is drawn up under the large title. Offset only, so the title stays full size.
  @State private var historyTopPull: CGFloat = 0
  @State private var didLockHistoryTopPull = false

  private var availableMonths: [HistoryMonth] {
    HistoryMonth.months(from: store.sessions)
  }

  private var activeMonth: HistoryMonth {
    if let selectedMonth, availableMonths.contains(selectedMonth) {
      return selectedMonth
    }
    return availableMonths.first ?? HistoryMonth.current
  }

  private var filteredSessions: [WorkoutSession] {
    let month = activeMonth
    return store.sessions
      .filter { month.contains($0.startDate) }
      .sorted { $0.startDate > $1.startDate }
  }

  private func laundry(for month: HistoryMonth, in sessionsByMonth: [HistoryMonth: [WorkoutSession]]) -> LaundryMonth {
    LaundryMonth(
      name: month.name,
      tag: month.tag,
      dayCount: month.dayCount,
      isCurrent: month.isCurrent,
      sessions: sessionsByMonth[month] ?? []
    )
  }

  @ViewBuilder
  private func characterCard(months: [HistoryMonth]) -> some View {
    let sessionsByMonth = Dictionary(grouping: store.sessions) { HistoryMonth(containing: $0.startDate) }
    let laundries = months.map { laundry(for: $0, in: sessionsByMonth) }
    let index = months.firstIndex(of: activeMonth) ?? 0
    CharacterHistoryCard(
      month: laundries[index],
      previous: laundries.dropFirst(index + 1).first,
      scale: LaundryScale(
        bestLiters: laundries.map(\.liters).max() ?? 0,
        bestPairs: laundries.map(\.pairs).max() ?? 0
      ),
      roomLift: historyTopPull,
      isCovered: selectedSession != nil,
      onOpenSession: { selectedSession = $0 }
    )
  }

  var body: some View {
    NavigationStack {
      let months = availableMonths
      let monthSessions = filteredSessions
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          if characterEnabled {
            characterCard(months: months)
              .padding(.bottom, 20)
          }

          LazyVStack(alignment: .leading, spacing: 0) {
            // One chip with nothing behind it is not a choice.
            if !store.sessions.isEmpty {
              monthFilter
                .padding(.bottom, 12)
            }

            if store.sessions.isEmpty {
              emptyHistory
            } else if monthSessions.isEmpty {
              emptyMonth(previous: months.drop { $0 != activeMonth }.dropFirst().first)
            } else {
              ForEach(Array(monthSessions.enumerated()), id: \.element.id) { index, session in
                if index > 0 {
                  Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 1)
                }
                Button {
                  selectedSession = session
                } label: {
                  HistorySessionRow(session: session)
                }
                .buttonStyle(.plain)
                .contextMenu {
                  Button("Delete workout", systemImage: "trash", role: .destructive) {
                    sessionPendingDelete = session
                  }
                }
              }
            }
          }
          .padding(.horizontal, 16)
        }
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle("History")
      .qsLargeTitle()
      .background { HistoryNavigationBarPassThrough() }
      .background { LightStatusBar() }
      .onScrollGeometryChange(for: CGFloat.self) { geo in
        let atRest = abs(geo.contentOffset.y + geo.contentInsets.top) < 1
        return atRest ? geo.contentInsets.top : -1
      } action: { _, inset in
        guard !didLockHistoryTopPull, inset > StatusBarAppearance.windowTopInset else { return }
        didLockHistoryTopPull = true
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
          historyTopPull = inset
        }
      }
      .preferredColorScheme(.dark)
      .sheet(item: $selectedSession) { session in
        HistorySessionDetailView(session: liveSession(for: session) ?? session) {
          store.deleteSession(id: session.id)
          selectedSession = nil
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
      }
      .alert(
        "Delete this workout?",
        isPresented: Binding(
          get: { sessionPendingDelete != nil },
          set: { if !$0 { sessionPendingDelete = nil } }
        )
      ) {
        Button("Delete", role: .destructive) {
          if let session = sessionPendingDelete {
            if selectedSession?.id == session.id {
              selectedSession = nil
            }
            store.deleteSession(id: session.id)
          }
          sessionPendingDelete = nil
        }
        Button("Cancel", role: .cancel) {
          sessionPendingDelete = nil
        }
      } message: {
        Text("This removes it from History on this iPhone. It stays in Apple Health if it was saved there.")
      }
      .task(id: store.sessions.map(\.id)) {
        syncSelectedMonth()
        await backfillCalories()
      }
    }
  }

  private var monthFilter: some View {
    // UIKit scroller, not a SwiftUI ScrollView. A nested SwiftUI ScrollView makes
    // iOS 26 lock the large title inline before the page has scrolled.
    MonthChipStrip {
      HStack(spacing: 8) {
        ForEach(availableMonths) { month in
          let selected = month == activeMonth
          Button {
            guard month != activeMonth else { return }
            let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
            if hapticsOn {
              UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            selectedMonth = month
          } label: {
            Text(month.shortTitle)
              .qsFont(12, weight: .black)
              .foregroundStyle(selected ? .black : .white)
              .padding(.horizontal, 12)
              .frame(height: 48)
              .background(
                selected ? Color.brandYellow : Color.white.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
              )
          }
          .buttonStyle(.plain)
        }
      }
    }
    .frame(height: 48)
  }

  private func syncSelectedMonth() {
    let months = availableMonths
    guard !months.isEmpty else {
      selectedMonth = nil
      return
    }
    if let selectedMonth, months.contains(selectedMonth) { return }
    selectedMonth = months.first(where: \.isCurrent) ?? months.first
  }

  private func liveSession(for session: WorkoutSession) -> WorkoutSession? {
    store.sessions.first(where: { $0.id == session.id })
  }

  private func backfillCalories() async {
    let missing = store.sessions.filter { $0.activeCalories == nil }
    guard !missing.isEmpty else { return }
    let updates = await hkManager.backfillMissingCalories(for: missing)
    guard !updates.isEmpty else { return }
    await MainActor.run {
      store.applyCaloriesUpdates(updates)
    }
  }

  /// Nothing saved at all.
  private var emptyHistory: some View {
    EmptyHistoryReceipt(
      title: "Nothing to declare",
      lines: [
        characterEnabled
          ? .init(label: "Clean socks", value: "All of them")
          : .init(label: "Workouts", value: "0"),
        .init(label: "Excuses", value: "Plenty"),
      ],
      note: "Finish a workout and this prints a real one.",
      onPickWorkout: onPickWorkout
    )
  }

  /// Workouts in other months, none in this one. Only the current month can be listed without any.
  private func emptyMonth(previous: HistoryMonth?) -> some View {
    var lines: [EmptyHistoryReceipt.Line] = []
    if let last = store.sessions.map(\.startDate).max() {
      lines.append(.init(label: "Last workout", value: Self.daysAgo(last)))
    }
    if let previous {
      let toBeat = store.sessions.count { previous.contains($0.startDate) } + 1
      lines.append(.init(label: "To beat \(previous.name)", value: "\(toBeat) workouts"))
    }
    return EmptyHistoryReceipt(
      title: "\(activeMonth.name) is bone dry",
      lines: lines,
      onPickWorkout: onPickWorkout
    )
  }

  private static func daysAgo(_ date: Date) -> String {
    let calendar = Calendar.current
    let days = calendar.dateComponents(
      [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())
    ).day ?? 0
    switch days {
    case ..<1: return "Today"
    case 1: return "Yesterday"
    default: return "\(days) days ago"
    }
  }
}

private struct HistoryMonth: Hashable, Identifiable {
  var year: Int
  var month: Int

  var id: String { "\(year)-\(month)" }

  static var current: HistoryMonth { HistoryMonth(containing: Date()) }

  init(containing date: Date) {
    let comps = Calendar.current.dateComponents([.year, .month], from: date)
    year = comps.year ?? 0
    month = comps.month ?? 1
  }

  var isCurrent: Bool { self == .current }

  var title: String {
    guard let date else { return id }
    return Self.titleFormatter.string(from: date).uppercased()
  }

  var shortTitle: String {
    guard let date else { return id }
    return Self.shortTitleFormatter.string(from: date).uppercased()
  }

  /// "November"
  var name: String {
    guard let date else { return id }
    return Self.nameFormatter.string(from: date)
  }

  /// "NOV"
  var tag: String { String(name.prefix(3)).uppercased() }

  var dayCount: Int {
    guard let date else { return 31 }
    return Calendar.current.range(of: .day, in: .month, for: date)?.count ?? 31
  }

  private static let nameFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "LLLL"
    return df
  }()

  private static let titleFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMMM yyyy"
    return df
  }()

  private static let shortTitleFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMM yy"
    return df
  }()

  private var date: Date? {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: 1))
  }

  func contains(_ date: Date) -> Bool {
    let comps = Calendar.current.dateComponents([.year, .month], from: date)
    return comps.year == year && comps.month == month
  }

  static func months(from sessions: [WorkoutSession]) -> [HistoryMonth] {
    var seen = Set<HistoryMonth>()
    var result: [HistoryMonth] = []
    let sorted = sessions.sorted { $0.startDate > $1.startDate }
    for session in sorted {
      let month = HistoryMonth(containing: session.startDate)
      if seen.insert(month).inserted {
        result.append(month)
      }
    }
    if result.isEmpty {
      result = [.current]
    } else if !result.contains(.current) {
      // Keep current month reachable even with no sessions yet this month.
      result.insert(.current, at: 0)
    }
    return result
  }
}

/// The History bar is clear and sits on top of the character card. Leave the title
/// in place, but let taps fall through to the card underneath.
/// Horizontal month chips without a SwiftUI `ScrollView`, so the navigation bar
/// keeps tracking the page scroll and the large title can expand.
private struct MonthChipStrip<Content: View>: UIViewRepresentable {
  var content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  func makeUIView(context: Context) -> UIScrollView {
    let scroll = UIScrollView()
    scroll.showsHorizontalScrollIndicator = false
    scroll.alwaysBounceHorizontal = true
    scroll.backgroundColor = .clear
    scroll.contentInsetAdjustmentBehavior = .never

    let host = UIHostingController(rootView: content)
    host.view.backgroundColor = .clear
    host.safeAreaRegions = []
    host.overrideUserInterfaceStyle = .dark
    host.view.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
      host.view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
      host.view.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
    ])
    context.coordinator.host = host
    return scroll
  }

  func updateUIView(_ scroll: UIScrollView, context: Context) {
    context.coordinator.host?.rootView = content
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  final class Coordinator {
    var host: UIHostingController<Content>?
  }
}

private struct HistoryNavigationBarPassThrough: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> Controller { Controller() }
  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.setBarPassThrough(true)
  }

  final class Controller: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      setBarPassThrough(true)
    }

    override func viewDidLayoutSubviews() {
      super.viewDidLayoutSubviews()
      setBarPassThrough(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      setBarPassThrough(false)
    }

    func setBarPassThrough(_ passThrough: Bool) {
      navigationController?.navigationBar.isUserInteractionEnabled = !passThrough
    }
  }
}

struct CharacterHistoryCard: View {
  /// The month on screen. Socks count its workouts, sweat follows its calories.
  var month: LaundryMonth
  /// The month before it that has workouts. Marked on the glass.
  var previous: LaundryMonth?
  var scale: LaundryScale
  /// Draws the room up under the large title without moving the scroll content.
  var roomLift: CGFloat = 0
  /// Something is on top of the screen, so nothing here has to move.
  var isCovered = false
  var onOpenSession: (WorkoutSession) -> Void = { _ in }

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var isOnScreen = false
  /// Each tap on a card shakes its kettlebell once more.
  @State private var sweatShakes = 0
  @State private var socksShakes = 0
  @State private var speech: String?
  /// False while the balloon is on its way back in.
  @State private var isSpeaking = false
  @State private var speechTurn = 0
  @State private var speechTask: Task<Void, Never>?
  /// Next line for each card. Every tap moves on to another one.
  @State private var sweatTurn = 0
  @State private var socksTurn = 0

  private static let statGold = Color(red: 0.79, green: 0.62, blue: 0.16)
  private static let characterHeight: CGFloat = 180
  private static let characterLift: CGFloat = 4
  /// From the character's head up to the balloon.
  private static let speechGap: CGFloat = 32
  /// `qsLargeTitle` adds this under the title.
  private static let titleMargin: CGFloat = 32

  var body: some View {
    VStack(spacing: 0) {
      Image("HistoryRoom")
        .resizable()
        .scaledToFit()
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { topScrim }
        .overlay {
          GeometryReader { geo in
            room(size: geo.size)
          }
        }
        .clipped()
        .offset(y: -roomLift)
        .padding(.bottom, -roomLift)

      HStack(spacing: 10) {
        statPill(
          symbol: "drop.fill",
          title: "Sweat",
          value: LaundryMonth.text(month.liters),
          unit: month.liters == 1 ? "liter" : "liters"
        ) {
          thump()
          sweatShakes += 1
          let lines = LaundryLine.sweat(month, previous: previous)
          say(lines[sweatTurn % lines.count])
          sweatTurn += 1
        }
        statPill(
          symbol: "allergens.fill",
          title: "Dirty Socks",
          value: "\(month.pairs)",
          unit: month.pairs == 1 ? "pair" : "pairs"
        ) {
          thump()
          socksShakes += 1
          let lines = LaundryLine.socks(month, previous: previous)
          say(lines[socksTurn % lines.count])
          socksTurn += 1
        }
      }
      .padding(.horizontal, 12)
      .padding(.top, -12)
      .zIndex(1)
    }
    .onAppear { greet() }
    .onDisappear {
      speechTask?.cancel()
      speech = nil
    }
    .onChange(of: month.name) {
      speechTask?.cancel()
      speech = nil
      sweatTurn = 0
      socksTurn = 0
    }
  }

  /// Rope under the title, a kettlebell on each side, character in the middle.
  private func room(size: CGSize) -> some View {
    // The lift is the title plus the screen's top margin. Before it is known, sit where it usually lands.
    let ropeTop = roomLift > 0 ? roomLift - Self.titleMargin : size.height * 0.42
    let design = KettlebellsView.designSize
    let glassHeight = min(design.height * min(1.1, size.width / design.width), max(140, size.height - ropeTop - 50))
    // A narrow screen has a shorter room. Shrink a little there, so the socks don't cover the face.
    let characterHeight = min(Self.characterHeight, max(140, size.height - ropeTop - 60))
    let headTop = size.height - Self.characterLift - characterHeight

    return ZStack(alignment: .bottom) {
      GlassKettlebells(
        contents: kettlebells,
        roomHeight: size.height,
        sweatShakes: sweatShakes,
        socksShakes: socksShakes,
        isRunning: isOnScreen && !isCovered && scenePhase == .active
      )
      .frame(height: glassHeight)
      .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
      .onDisappear { isOnScreen = false }
      .accessibilityElement()
      .accessibilityLabel(kettlebellsLabel)

      CharacterHomeArt()
        .frame(height: characterHeight)
        .offset(y: -Self.characterLift)
        .accessibilityLabel("Character")
        .allowsHitTesting(false)

      SockRope(month: month, onOpen: onOpenSession)
        .frame(maxHeight: .infinity, alignment: .top)
        .offset(y: ropeTop)

      if let speech {
        // Hangs over the head by the tip of its tail. A longer line grows up and to the right.
        // Very large titles need the whole width, so then the line spreads out instead of up.
        Color.clear
          .frame(width: 1, height: 1)
          .overlay(alignment: .bottomLeading) {
            CharacterSpeechBalloon(
              line: speech,
              turn: speechTurn,
              isOut: isSpeaking,
              tailLength: Self.speechGap - 6,
              textWidth: typeSize.isAccessibilitySize ? 200 : 150
            )
            .alignmentGuide(.leading) { $0.width * SpeechBalloonTail.below.spot }
          }
          .position(x: size.width / 2 + 2, y: headTop - Self.speechGap)
        .allowsHitTesting(false)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .bottom)
  }

  private var kettlebells: KettlebellContents {
    KettlebellContents(
      sweat: scale.sweatFill(month),
      socks: month.sessions.map { SockFilth(session: $0) },
      socksWhenFull: scale.pairs,
      mark: markedMonth.map {
        KettlebellContents.Mark(tag: $0.tag, sweat: scale.sweatFill($0), socks: scale.socksFill($0))
      }
    )
  }

  private var markedMonth: LaundryMonth? {
    previous.flatMap { $0.pairs > 0 ? $0 : nil }
  }

  private var kettlebellsLabel: String {
    let now = "Two glass kettlebells. One holds \(LaundryMonth.text(month.liters)) liters of sweat, the other \(pairs(month)) of dirty socks."
    guard let markedMonth else { return now }
    return now + " Marked with \(markedMonth.name): \(LaundryMonth.text(markedMonth.liters)) liters, \(pairs(markedMonth))."
  }

  private func pairs(_ month: LaundryMonth) -> String {
    "\(month.pairs) \(month.pairs == 1 ? "pair" : "pairs")"
  }

  /// First line on the way in, so the number means something before any tap.
  /// It waits for the room to be there, or it plays while the tab is still changing.
  private func greet() {
    let line: String
    if month.pairs > 0 {
      guard let first = LaundryLine.sweat(month, previous: previous).first else { return }
      line = first
      sweatTurn = 1
    } else {
      line = LaundryLine.emptyRoom
    }
    speechTask?.cancel()
    // Mounted right away, still out of sight: drawing the first words takes a moment.
    speech = line
    isSpeaking = false
    speechTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.5))
      guard !Task.isCancelled else { return }
      say(line, announce: false)
    }
  }

  private func say(_ line: String, announce: Bool = true) {
    speechTask?.cancel()
    speech = line
    speechTurn += 1
    isSpeaking = true
    if announce {
      AccessibilityNotification.Announcement(line).post()
    }
    speechTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      isSpeaking = false
      try? await Task.sleep(for: .seconds(0.35))
      guard !Task.isCancelled else { return }
      speech = nil
    }
  }

  /// Black fading out over the top of the room, blurred so the edge doesn't cut.
  private var topScrim: some View {
    LinearGradient(
      colors: [Color.black.opacity(0.95), Color.black.opacity(0)],
      startPoint: .top,
      endPoint: .bottom
    )
    .frame(height: 228)
    .blur(radius: 24)
    .padding(.top, -24)
    .allowsHitTesting(false)
  }

  private func thump() {
    guard UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true else { return }
    let impact = UIImpactFeedbackGenerator(style: .soft)
    impact.prepare()
    impact.impactOccurred(intensity: 0.85)
  }

  private func statPill(symbol: String, title: String, value: String, unit: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      pillLabel(symbol: symbol, title: title, value: value, unit: unit)
    }
    .buttonStyle(.plain)
  }

  private func pillLabel(symbol: String, title: String, value: String, unit: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: symbol)
          .font(.system(size: 13, weight: .bold))
        Text(title)
          .font(.system(size: 15, weight: .semibold, design: .rounded))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .foregroundStyle(Self.statGold)
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(value)
          .font(.system(size: 34, weight: .bold, design: .rounded))
        Text(unit)
          .font(.system(size: 17, weight: .regular, design: .rounded))
      }
      .foregroundStyle(.white)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .environment(\.colorScheme, .dark)
  }
}

#Preview("History card") {
  let calendar = Calendar.current
  let today = Date()
  let sessions = [(1, 312.0), (3, 598), (5, 168), (9, 410)].map { day, kcal in
    let start = calendar.date(bySetting: .day, value: day, of: today) ?? today
    return WorkoutSession(
      routineId: UUID(),
      routineName: "Leg Day",
      startDate: start,
      endDate: start.addingTimeInterval(50 * 60),
      activeCalories: kcal
    )
  }
  let month = LaundryMonth(name: "December", tag: "DEC", dayCount: 31, isCurrent: true, sessions: sessions)
  CharacterHistoryCard(month: month, scale: LaundryScale(bestLiters: month.liters, bestPairs: month.pairs))
    .background(Color.black)
    .preferredColorScheme(.dark)
}

struct CharacterEditSheet: View {
  @Binding var name: String
  @Binding var catchphrase: String
  @Binding var monthlySetGoalOverride: Int
  var suggestedGoal: Int
  var suggestedRoutineName: String?
  var suggestedSetsPerSession: Int
  @Environment(\.dismiss) private var dismiss

  @State private var draftName = ""
  @State private var draftCatchphrase = ""
  @State private var useAutomaticGoal = true
  @State private var draftGoal = CharacterDefaults.monthlySetGoal
  @FocusState private var focusedField: Field?

  private enum Field: Hashable {
    case name, phrase
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField(CharacterDefaults.name, text: $draftName)
            .textInputAutocapitalization(.characters)
            .focused($focusedField, equals: .name)
        }
        Section("Phrase") {
          TextField(CharacterDefaults.catchphrase, text: $draftCatchphrase)
            .textInputAutocapitalization(.characters)
            .focused($focusedField, equals: .phrase)
        }
        Section {
          Toggle("Automatic goal", isOn: $useAutomaticGoal)
            .tint(.green)
          if !useAutomaticGoal {
            Stepper(value: $draftGoal, in: 12...2_000, step: 12) {
              Text("\(draftGoal) sets / month")
                .font(.body.weight(.semibold))
            }
          }
        } header: {
          Text("Monthly level")
        } footer: {
          Text(goalFooter)
        }
      }
      .navigationTitle("Edit character")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(.white)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { commitAndSave() }
            .foregroundStyle(.white)
        }
      }
      .tint(.white)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .preferredColorScheme(.dark)
      .onAppear {
        draftName = name
        draftCatchphrase = catchphrase
        useAutomaticGoal = monthlySetGoalOverride <= 0
        draftGoal = monthlySetGoalOverride > 0 ? monthlySetGoalOverride : suggestedGoal
      }
      .onChange(of: useAutomaticGoal) { _, automatic in
        if automatic { draftGoal = suggestedGoal }
      }
    }
  }

  private var goalFooter: String {
    let sessions = CharacterDefaults.expectedSessionsPerMonth
    if let name = suggestedRoutineName, suggestedSetsPerSession > 0 {
      return "Suggested: \(suggestedSetsPerSession) sets from \(name) × \(sessions) sessions = \(suggestedGoal). Automatic keeps this in sync when your routine changes."
    }
    return "Suggested: \(suggestedGoal) sets (\(sessions) sessions this month). Add a routine to size the goal to your volume."
  }

  /// The field is still editing when Save is tapped, so the draft is stale until
  /// focus drops. A sheet binding into `@AppStorage` also drops the write.
  private func commitAndSave() {
    focusedField = nil
    DispatchQueue.main.async { save() }
  }

  private func save() {
    let savedName = normalized(draftName, fallback: CharacterDefaults.name)
    let savedPhrase = normalized(draftCatchphrase, fallback: CharacterDefaults.catchphrase)
    let savedGoal = useAutomaticGoal ? 0 : max(1, draftGoal)

    let defaults = UserDefaults.standard
    defaults.set(savedName, forKey: AppPreferenceKey.characterName)
    defaults.set(savedPhrase, forKey: AppPreferenceKey.characterCatchphrase)
    defaults.set(savedGoal, forKey: AppPreferenceKey.characterMonthlySetGoal)

    name = savedName
    catchphrase = savedPhrase
    monthlySetGoalOverride = savedGoal
    CloudPrefsSync.push()
    PhoneSyncService.shared.pushPreferences()
    dismiss()
  }

  private func normalized(_ value: String, fallback: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
  }
}

struct HistorySessionRow: View {
  let session: WorkoutSession

  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          Text(dateLabel)
            .font(.caption.bold())
            .foregroundStyle(.secondary)
          if session.healthKitUUID != nil {
            Text("HEALTH")
              .qsFont(9, weight: .black)
              .foregroundStyle(.black)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Color.routineGreen, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
          }
        }

        Text(session.routineName.uppercased())
          .qsFont(26, weight: .black)
          .fontWidth(.compressed)
          .foregroundStyle(.white)
          .lineLimit(3)
          .fixedSize(horizontal: false, vertical: true)
      }

      Spacer(minLength: 8)

      VStack(alignment: .trailing, spacing: 4) {
        Text(durationLabel)
          .qsNumberFont(18)
          .foregroundStyle(.white)

        Text(caloriesLabel)
          .qsNumberFont(18)
          .foregroundStyle(Color.routineGreen)

        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.white.opacity(0.35))
          .padding(.top, 2)
      }
    }
    .padding(.vertical, 18)
    .contentShape(Rectangle())
    .accessibilityHint("Shows workout details")
  }

  private var dateLabel: String {
    Self.dateFormatter.string(from: session.startDate).uppercased()
  }

  private static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE dd-MM"
    return df
  }()

  private var durationLabel: String {
    guard let end = session.endDate else { return "-- MIN" }
    let minutes = max(0, Int(end.timeIntervalSince(session.startDate) / 60))
    return "\(minutes) MIN"
  }

  private var caloriesLabel: String {
    guard let cal = session.activeCalories, cal.isFinite, cal > 0 else { return "-- KCAL" }
    return "\(Int(min(cal, 9_999))) KCAL"
  }
}

struct HistorySessionDetailView: View {
  let session: WorkoutSession
  var onDelete: () -> Void = {}
  @Environment(WorkoutStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var confirmDelete = false
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var heart: WorkoutHeart?
  @State private var isLoadingHeart = true
  @State private var sharePhrase = ""
  @State private var showsNews = false

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  private var shareStats: WorkoutFinishStats {
    let end = session.endDate
      ?? session.entries.map(\.timestamp).max()
      ?? session.startDate.addingTimeInterval(session.duration)
    return WorkoutFinishStats(
      duration: max(0, end.timeIntervalSince(session.startDate)),
      activeCalories: session.activeCalories,
      averageHeartRate: heart?.breakdown.averageBPM,
      maxHeartRate: heart?.peak.bpm,
      sweatLiters: characterEnabled ? SweatEstimate.liters(for: session) : nil,
      startedAt: session.startDate,
      endedAt: end,
      workoutTitle: session.routineName
    )
  }

  private var liveSession: WorkoutSession {
    store.sessions.first { $0.id == session.id } ?? session
  }

  private func shareHistoryCard() {
    let phrase = sharePhrase.isEmpty ? WorkoutTapePhrase.line(seed: liveSession.startDate) : sharePhrase
    let card = WorkoutShareCard(
      title: liveSession.songTitle ?? "",
      artist: liveSession.songArtist ?? "",
      phrase: phrase,
      stats: shareStats
    )
    .frame(width: 360)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 3
    if let image = renderer.uiImage {
      WorkoutSharePresenter.present(
        image: image,
        caption: WorkoutShareCaption.text(
          phrase: phrase,
          title: liveSession.songTitle ?? "",
          artist: liveSession.songArtist ?? ""
        )
      )
    }
  }

  private var exercises: [LoggedExercise] {
    LoggedExercise.list(in: session)
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 20) {
          header

          WorkoutTapeCoupon(
            stats: shareStats,
            songTitle: liveSession.songTitle ?? "",
            songArtist: liveSession.songArtist ?? "",
            onCommit: { title, artist in
              store.setSessionSong(id: session.id, title: title, artist: artist)
            },
            onPhraseChange: { sharePhrase = $0 }
          )

          Button(action: shareHistoryCard) {
            Label("Share the pain", systemImage: "square.and.arrow.up")
          }
          .font(.system(size: 17, weight: .semibold, design: .rounded))
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .buttonSizing(.flexible)
          .controlSize(.large)
          .tint(.white)
          .foregroundStyle(.white)

          Button { showsNews = true } label: {
            Label("Break the news", systemImage: "newspaper")
          }
          .font(.system(size: 17, weight: .semibold, design: .rounded))
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .buttonSizing(.flexible)
          .controlSize(.large)
          .tint(.white)
          .foregroundStyle(.white)
          .padding(.top, -8)

          heartSection
            .padding(.top, 16)

          if exercises.isEmpty {
            importedNote
              .padding(.top, 16)
          } else {
            WorkoutLiftsSection(
              board: LiftBoard(
                session: session,
                exercises: exercises,
                allSessions: store.sessions,
                system: measurementSystem
              ),
              efforts: heart?.efforts,
              system: measurementSystem
            )
            .padding(.top, 20)
          }

          if characterEnabled, SweatEstimate.kcal(for: session) > 0 {
            WorkoutSocksCard(session: session)
          }

          Button("Delete workout", role: .destructive) {
            confirmDelete = true
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle("Workout")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Menu {
            Button("Break the news", systemImage: "newspaper") { showsNews = true }
            Button("Share the receipt", systemImage: "receipt", action: shareHistoryCard)
          } label: {
            Label("Share the pain", systemImage: "square.and.arrow.up")
          }
          .foregroundStyle(.white)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
            .foregroundStyle(.white)
        }
      }
      .preferredColorScheme(.dark)
      .fullScreenCover(isPresented: $showsNews) {
        WorkoutNewsScreen(session: liveSession, stats: shareStats) { showsNews = false }
      }
      .alert("Delete this workout?", isPresented: $confirmDelete) {
        Button("Delete", role: .destructive) {
          onDelete()
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This removes it from History on this iPhone. It stays in Apple Health if it was saved there.")
      }
      .task(id: session.id) {
        await loadHeart()
      }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(dateLabel)
          .font(.caption.bold())
          .foregroundStyle(.secondary)
        if session.healthKitUUID != nil {
          Text("APPLE HEALTH")
            .qsFont(9, weight: .black)
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.routineGreen, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
      }

      Text(session.routineName.uppercased())
        .qsFont(34, weight: .black)
        .fontWidth(.compressed)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      Text(timeRangeLabel)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
    }
  }

  @ViewBuilder
  private var heartSection: some View {
    if let heart {
      WorkoutHeartSection(heart: heart)
    } else if isLoadingHeart {
      ProgressView()
        .tint(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    } else {
      NoPulseSection()
    }
  }

  private var importedNote: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("DETAILS")
        .qsFont(11, weight: .black)
        .foregroundStyle(.secondary)
      Text("Imported from Apple Health as Traditional Strength Training. Individual sets aren’t available for this workout.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private func loadHeart() async {
    isLoadingHeart = true
    defer { isLoadingHeart = false }

    let end = session.endDate
      ?? session.entries.map(\.timestamp).max()
      ?? session.startDate.addingTimeInterval(60)
    let start = session.startDate
    let breakdown = await hkManager.heartRateZoneBreakdown(
      from: start,
      to: max(end, start.addingTimeInterval(60))
    )
    heart = breakdown.flatMap { WorkoutHeart(breakdown: $0, session: session, exercises: exercises) }
  }

  private var dateLabel: String {
    Self.dateFormatter.string(from: session.startDate).uppercased()
  }

  private var timeRangeLabel: String {
    let start = Self.timeFormatter.string(from: session.startDate)
    if let end = session.endDate {
      return "\(start) – \(Self.timeFormatter.string(from: end))"
    }
    return start
  }

  private static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEEE, MMM d"
    return df
  }()

  private static let timeFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "HH:mm"
    return df
  }()
}

#Preview {
  HistoryView()
    .environment(WorkoutStore())
    .environmentObject(HealthKitManager())
}
