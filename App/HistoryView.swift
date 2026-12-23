import CoreMotion
import SwiftUI
import UIKit

struct HistoryView: View {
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

  var body: some View {
    NavigationStack {
      let months = availableMonths
      let monthSessions = filteredSessions
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          if characterEnabled {
            CharacterHistoryCard(
              sessionCount: monthSessions.count,
              roomLift: historyTopPull
            )
            .padding(.bottom, 20)
          }

          LazyVStack(alignment: .leading, spacing: 0) {
            if !months.isEmpty {
              monthFilter
                .padding(.bottom, 12)
            }

            if store.sessions.isEmpty {
              emptyState
                .padding(.top, 24)
            } else if monthSessions.isEmpty {
              emptyMonthState
                .padding(.top, 24)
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

  private var emptyState: some View {
    VStack(spacing: 10) {
      Image(systemName: "clock")
        .qsFont(36, weight: .bold)
        .foregroundStyle(.white.opacity(0.35))
      Text("NO SESSIONS YET")
        .font(.headline.bold())
        .foregroundStyle(.white)
      Text("Completed workouts show up here.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
  }

  private var emptyMonthState: some View {
    VStack(spacing: 10) {
      Image(systemName: "calendar")
        .qsFont(36, weight: .bold)
        .foregroundStyle(.white.opacity(0.35))
      Text("NO SESSIONS IN \(activeMonth.title)")
        .font(.headline.bold())
        .foregroundStyle(.white)
      Text("Pick another month above.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
  }
}

private struct HistoryMonth: Hashable, Identifiable {
  var year: Int
  var month: Int

  var id: String { "\(year)-\(month)" }

  static var current: HistoryMonth {
    let comps = Calendar.current.dateComponents([.year, .month], from: Date())
    return HistoryMonth(year: comps.year ?? 0, month: comps.month ?? 1)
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
      let comps = Calendar.current.dateComponents([.year, .month], from: session.startDate)
      let month = HistoryMonth(year: comps.year ?? 0, month: comps.month ?? 1)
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
  /// Workouts logged in the month on screen. One session is one pair and five liters.
  var sessionCount: Int
  /// Draws the room up under the large title without moving the scroll content.
  var roomLift: CGFloat = 0

  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var tilt = TiltMotionManager()
  @State private var sweatShine: CGFloat = 0
  @State private var socksShine: CGFloat = 0
  @State private var shineTask: Task<Void, Never>?

  private static let statGold = Color(red: 0.79, green: 0.62, blue: 0.16)
  /// Same weekly target as the home marks.
  private static let weeklyGoal = 3
  /// 3 sessions a week, across the month, fills both tubes.
  private static let weeksInMonth = 4
  private static let litersPerSession = 5

  var body: some View {
    VStack(spacing: 0) {
      Image("HistoryRoom")
        .resizable()
        .scaledToFit()
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { topScrim }
        .overlay(alignment: .bottom) {
          ZStack(alignment: .bottom) {
            VStack(spacing: 2) {
              CharacterGIFArt(name: "CharacterHome", fit: true)
                .frame(height: 180)
                .offset(y: -4)
                .accessibilityLabel("Character")
            }
            .frame(maxWidth: .infinity)
            .zIndex(1)

            HStack(spacing: 6) {
              HistoryLiquidTube(goo: tilt.sweat, fill: tubeFill)
                .frame(width: 52, height: 196)
                .overlay { TubeShine(amount: sweatShine) }
              HistorySocksTube(goo: tilt.socks, fill: tubeFill)
                .frame(width: 52, height: 196)
                .overlay { TubeShine(amount: socksShine) }
              Spacer(minLength: 0)
            }
            .padding(.leading, 14)
            .offset(y: -16)
          }
          .offset(y: 16)
          .padding(.bottom, 16)
            
        }
        .clipped()
        .offset(y: -roomLift)
        .padding(.bottom, -roomLift)

      HStack(spacing: 10) {
        statPill(symbol: "drop.fill", title: "Sweat", value: sweatLiters, unit: sweatLiters == 1 ? "liter" : "liters") {
          pulseTube(\.sweatShine)
        }
        statPill(symbol: "allergens.fill", title: "Dirty Socks", value: sockPairs, unit: sockPairs == 1 ? "pair" : "pairs") {
          pulseTube(\.socksShine)
        }
      }
      .padding(.horizontal, 12)
      .padding(.top, -12)
      .zIndex(1)
    }
    .onAppear {
      tilt.start()
    }
    .onDisappear {
      tilt.stop()
      shineTask?.cancel()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { tilt.start() } else { tilt.stop() }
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

  private func pulseTube(_ shine: ReferenceWritableKeyPath<CharacterHistoryCard, CGFloat>) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      let impact = UIImpactFeedbackGenerator(style: .soft)
      impact.prepare()
      impact.impactOccurred(intensity: 0.85)
    }
    shineTask?.cancel()
    withAnimation(.smooth(duration: 0.55)) {
      sweatShine = shine == \.sweatShine ? 1 : 0
      socksShine = shine == \.socksShine ? 1 : 0
    }
    shineTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(650))
      guard !Task.isCancelled else { return }
      withAnimation(.smooth(duration: 0.95)) {
        sweatShine = 0
        socksShine = 0
      }
    }
  }

  private func statPill(symbol: String, title: String, value: Int, unit: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      pillLabel(symbol: symbol, title: title, value: value, unit: unit)
    }
    .buttonStyle(.plain)
  }

  private func pillLabel(symbol: String, title: String, value: Int, unit: String) -> some View {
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
        Text("\(value)")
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

  /// 3× a week for a month is 12. That height is a full tube.
  private var monthSessionTarget: Int {
    Self.weeklyGoal * Self.weeksInMonth
  }

  private var sockPairs: Int { sessionCount }

  private var sweatLiters: Int { sessionCount * Self.litersPerSession }

  private var tubeFill: Double {
    guard monthSessionTarget > 0 else { return 0 }
    return min(1, Double(sessionCount) / Double(monthSessionTarget))
  }
}

#Preview("History card") {
  CharacterHistoryCard(sessionCount: 4)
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
  @State private var zoneBreakdown: HeartRateZoneBreakdown?
  @State private var isLoadingZones = false
  @State private var sharePhrase = ""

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
      averageHeartRate: zoneBreakdown?.averageBPM,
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

  private var exercises: [(id: String, name: String, sets: [SetEntry])] {
    var order: [String] = []
    var buckets: [String: [SetEntry]] = [:]
    var ids: [String: String] = [:]
    for entry in session.entries.sorted(by: { $0.timestamp < $1.timestamp }) {
      let key = entry.exerciseId.uuidString
      if buckets[key] == nil {
        order.append(key)
        buckets[key] = []
        ids[key] = entry.exerciseName
      }
      buckets[key]?.append(entry)
    }
    return order.map { ($0, ids[$0] ?? "Exercise", buckets[$0] ?? []) }
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 20) {
          header

          statsGrid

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

          if let zoneBreakdown {
            HistoryHeartRateZonesSection(breakdown: zoneBreakdown)
          } else if isLoadingZones {
            ProgressView()
              .tint(.white)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 8)
          }

          if exercises.isEmpty {
            importedNote
          } else {
            setsSection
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
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
            .foregroundStyle(.white)
        }
      }
      .preferredColorScheme(.dark)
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
        await loadHeartRateZones()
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

  private var statsGrid: some View {
    HStack(spacing: 10) {
      statTile(title: "DURATION", value: durationLabel, tint: .white)
      statTile(title: "ACTIVE", value: caloriesLabel, tint: Color.routineGreen)
      statTile(title: "SETS", value: "\(session.entries.count)", tint: Color.brandYellow)
    }
  }

  private func statTile(title: String, value: String, tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .qsFont(10, weight: .black)
        .foregroundStyle(.secondary)
      Text(value)
        .qsNumberFont(20)
        .foregroundStyle(tint)
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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

  private var setsSection: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("SETS")
        .qsFont(11, weight: .black)
        .foregroundStyle(.secondary)

      ForEach(Array(exercises.enumerated()), id: \.element.id) { _, group in
        VStack(alignment: .leading, spacing: 10) {
          Text(group.name.uppercased())
            .qsFont(18, weight: .black)
            .foregroundStyle(.white)

          ForEach(group.sets) { entry in
            HStack {
              Group {
                if entry.kind == .warmup {
                  Label("Warmup", systemImage: "flame.fill")
                } else {
                  Text("SET \(entry.setNumber)")
                }
              }
              .font(.caption.bold())
              .foregroundStyle(.secondary)
              .frame(width: 72, alignment: .leading)
              Text("\(entry.reps) REPS")
                .qsNumberFont(16)
                .foregroundStyle(.white)
              Spacer()
              Text("\(WeightFormatting.displayText(kg: entry.weightKg, system: measurementSystem)) \(measurementSystem.weightLabel)")
                .qsNumberFont(16)
                .foregroundStyle(Color.brandYellow)
            }
            .padding(.vertical, 6)
          }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
    }
  }

  private func loadHeartRateZones() async {
    isLoadingZones = true
    defer { isLoadingZones = false }

    let end = session.endDate
      ?? session.entries.map(\.timestamp).max()
      ?? session.startDate.addingTimeInterval(60)
    let start = session.startDate
    zoneBreakdown = await hkManager.heartRateZoneBreakdown(
      from: start,
      to: max(end, start.addingTimeInterval(60))
    )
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

  private var durationLabel: String {
    guard let end = session.endDate else { return "--" }
    let total = max(0, Int(end.timeIntervalSince(session.startDate)))
    let h = total / 3600
    let m = (total % 3600) / 60
    if h > 0 { return "\(h)h \(m)m" }
    return "\(m) min"
  }

  private var caloriesLabel: String {
    guard let cal = session.activeCalories, cal.isFinite, cal > 0 else { return "--" }
    return "\(Int(min(cal, 9_999))) kcal"
  }
}

/// Fitness-like heart-rate zone rows for History workout detail.
private struct HistoryHeartRateZonesSection: View {
  let breakdown: HeartRateZoneBreakdown

  private var avgTint: Color {
    HeartRateZone.estimated(from: breakdown.averageBPM).badgeColor
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Avg. Heart Rate")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
        Text("\(Int(breakdown.averageBPM.rounded())) BPM")
          .qsFont(34, weight: .bold)
          .foregroundStyle(avgTint)
          .monospacedDigit()
      }

      VStack(alignment: .leading, spacing: 12) {
        ForEach(breakdown.rows) { row in
          zoneRow(row)
        }
      }

      Text("Estimated time in each heart rate zone.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private func zoneRow(_ row: HeartRateZoneBreakdown.Row) -> some View {
    let maxDuration = max(breakdown.maxDuration, 1)
    let fraction = min(1, row.duration / maxDuration)

    return HStack(spacing: 10) {
      Text(row.zone.title)
        .qsFont(15, weight: .semibold)
        .foregroundStyle(row.zone.badgeColor)
        .frame(width: 58, alignment: .leading)

      GeometryReader { geo in
        ZStack(alignment: .leading) {
          if row.duration <= 0.5 {
            Circle()
              .fill(row.zone.badgeColor)
              .frame(width: 8, height: 8)
          } else {
            Capsule()
              .fill(row.zone.badgeColor)
              .frame(width: max(10, geo.size.width * fraction), height: 8)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      }
      .frame(height: 10)

      Text(row.durationLabel)
        .qsFont(14, weight: .semibold)
        .monospacedDigit()
        .foregroundStyle(.white)
        .frame(width: 48, alignment: .trailing)

      Text(row.rangeLabel)
        .qsFont(12, weight: .medium)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .frame(width: 84, alignment: .trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
  }
}

#Preview {
  HistoryView()
    .environment(WorkoutStore())
    .environmentObject(HealthKitManager())
}

/// Knobs for the sweat goo. Socks uses a lighter preset and ignores these.
struct LiquidPhysics: Equatable {
  /// How hard the surface chases gravity. Slider: Inclinação.
  var stiffness: Double = 8
  /// Higher settles slower and swings past the level, like beer. Slider: Lentidão.
  var slowness: Double = 1.8
  /// Resting ripple, in points. Slider: Gosma. Real waves come from the slosh, not from this.
  var goo: Double = 0.35
  /// How far the surface travels past level before it comes back. Slider: Escorrega.
  var slip: Double = 1

  static let sweat = LiquidPhysics(stiffness: 18.9, slowness: 1.8, goo: 1.5, slip: 1.8)
  static let socks = LiquidPhysics(stiffness: 12, slowness: 2.4, goo: 0.15, slip: 0.9)
}

struct GooSample: Equatable {
  var tilt: CGFloat = 0
  var phase: CGFloat = 0
  var energy: CGFloat = 0
}

/// One tube's integrator. Publishes on its own so the rest of History does not redraw every frame.
@MainActor
final class GooSimulator: ObservableObject {
  @Published private(set) var sample = GooSample()
  /// Angle of "down" on the screen, from gravity. The liquid chases this.
  var screenTilt: CGFloat = 0
  var physics = LiquidPhysics.sweat

  private var tilt: CGFloat = 0
  private var angularVelocity: CGFloat = 0
  private var phase: CGFloat = 0
  private var lastTime: CFTimeInterval?
  private var timer: Timer?

  func start() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.tick()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    lastTime = nil
  }

  private func tick() {
    let now = CACurrentMediaTime()
    let dt = CGFloat(min(0.05, max(1.0 / 120.0, now - (lastTime ?? now))))
    lastTime = now

    // Underdamped pendulum: it swings past level, then settles. Still liquid stays flat.
    let target = min(1.15, max(-1.15, screenTilt))
    let stiffness = CGFloat(max(1, physics.stiffness))
    let damping = CGFloat(4 / max(0.4, physics.slowness))
    let slip = CGFloat(max(0.4, physics.slip))
    let accel = (target - tilt) * stiffness - angularVelocity * damping
    angularVelocity += accel * dt
    tilt += angularVelocity * dt * slip
    let energy = abs(angularVelocity)
    phase += angularVelocity * 3 * dt

    let next = GooSample(tilt: tilt, phase: phase, energy: energy)
    if abs(next.tilt - sample.tilt) > 0.0008
      || abs(next.energy - sample.energy) > 0.0015
      || abs(next.phase - sample.phase) > 0.01 {
      sample = next
    }
  }
}

/// Raw gyro only. Each tube integrates that into goo on its own clock.
@MainActor
final class TiltMotionManager: ObservableObject {
  let sweat = GooSimulator()
  let socks = GooSimulator()
  @Published var sweatPhysics = LiquidPhysics.sweat {
    didSet { sweat.physics = sweatPhysics }
  }

  private let motion = CMMotionManager()

  init() {
    sweat.physics = LiquidPhysics.sweat
    socks.physics = LiquidPhysics.socks
  }

  func start() {
    sweat.start()
    socks.start()
    guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
    motion.deviceMotionUpdateInterval = 1.0 / 60.0
    motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
      guard let data else { return }
      let gravity = data.gravity
      let screenTilt = CGFloat(atan2(gravity.x, -gravity.y))
      MainActor.assumeIsolated {
        self?.sweat.screenTilt = screenTilt
        self?.socks.screenTilt = screenTilt
      }
    }
  }

  func stop() {
    sweat.stop()
    socks.stop()
    guard motion.isDeviceMotionActive else { return }
    motion.stopDeviceMotionUpdates()
  }
}

struct HistoryLiquidTube: View {
  @ObservedObject var goo: GooSimulator
  var fill: Double

  var body: some View {
    GooTube(
      sample: goo.sample,
      fill: fill,
      amplitude: goo.physics.goo,
      colors: [
        Color(red: 0.78, green: 0.62, blue: 0.14),
        Color(red: 0.50, green: 0.36, blue: 0.05),
        Color(red: 0.36, green: 0.25, blue: 0.03),
      ],
      icon: "TubeSweatDrop",
      bubbles: 0
    )
    .accessibilityLabel("Sweat tube")
  }
}

struct HistorySocksTube: View {
  @ObservedObject var goo: GooSimulator
  var fill: Double

  var body: some View {
    GooTube(
      sample: goo.sample,
      fill: fill,
      amplitude: goo.physics.goo,
      colors: [
        Color.white.opacity(0.62),
        Color(white: 0.82).opacity(0.42),
      ],
      icon: "TubeSocksPair",
      bubbles: 4
    )
    .accessibilityLabel("Socks tube")
  }
}

/// Wavy fill. The icon sits above this and does not move.
private struct GooTube: View {
  var sample: GooSample
  var fill: Double
  var amplitude: Double
  var colors: [Color]
  var icon: String
  var bubbles: Int

  var body: some View {
    TubeVessel {
      GeometryReader { geo in
        let shape = GooLiquidShape(
          levelFraction: fill,
          tiltAngle: sample.tilt,
          wavePhase: sample.phase,
          sloshEnergy: sample.energy,
          baseAmplitude: CGFloat(amplitude)
        )
        ZStack {
          shape.fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
          shape.surfacePath(in: CGRect(origin: .zero, size: geo.size))
            .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            .blur(radius: 1.2)
          TestTubeShape()
            .strokeBorder(Color.black.opacity(0.35), lineWidth: 12)
            .blur(radius: 8)
          if bubbles > 0 {
            GooBubbles(count: bubbles, phase: sample.phase)
          }
        }
        .offset(x: sample.tilt * 5)
        .clipShape(shape)
        .clipShape(TestTubeShape())
        .drawingGroup()
      }
    }
    .overlay(alignment: .bottom) {
      Image(icon)
        .resizable()
        .scaledToFit()
        .frame(width: 324, height: 32)
        .padding(.bottom, 16)
        .allowsHitTesting(false)
    }
  }
}

private struct GooBubbles: View {
  var count: Int
  var phase: CGFloat

  var body: some View {
    GeometryReader { geo in
      ForEach(0..<count, id: \.self) { index in
        let t = CGFloat(index)
        let cycle = (phase * 0.25 + t * 0.37).truncatingRemainder(dividingBy: 1)
        let wrapped = cycle < 0 ? cycle + 1 : cycle
        let fade = sin(Double(wrapped) * Double.pi)
        Circle()
          .fill(Color.white.opacity(0.35 * fade))
          .blur(radius: 0.5)
          .frame(width: 2.5 + t, height: 2.5 + t)
          .position(
            x: geo.size.width * (0.3 + 0.13 * t),
            y: geo.size.height * (0.95 - wrapped * 0.6)
          )
      }
    }
    .allowsHitTesting(false)
  }
}

/// Smooth half-wave pinned to the walls, with a little meniscus at the edges.
private struct GooLiquidShape: Shape {
  var levelFraction: CGFloat
  var tiltAngle: CGFloat
  var wavePhase: CGFloat
  var sloshEnergy: CGFloat
  var baseAmplitude: CGFloat

  static let tiltGain: CGFloat = 34
  var meniscus: CGFloat = 2.5

  func surfacePath(in rect: CGRect) -> Path {
    Self.smooth(through: surfacePoints(in: rect))
  }

  func path(in rect: CGRect) -> Path {
    var path = surfacePath(in: rect)
    path.addLine(to: CGPoint(x: rect.width, y: rect.height))
    path.addLine(to: CGPoint(x: 0, y: rect.height))
    path.closeSubpath()
    return path
  }

  private func surfacePoints(in rect: CGRect) -> [CGPoint] {
    let w = rect.width
    let h = rect.height
    let baseY = h * (1 - min(1, max(0, levelFraction)))
    let tilt = min(1.05, max(-1.05, tiltAngle))
    let tiltShift = tilt * Self.tiltGain
    let amplitude = baseAmplitude + min(sloshEnergy * 22, 6)
    return stride(from: 0.0, through: 1.0, by: 1.0 / 14.0).map { t in
      let tt = CGFloat(t)
      let tiltC = (0.5 - tt) * 2 * tiltShift
      let wave = sin(tt * .pi) * cos(wavePhase) * amplitude
      let edge = -pow(abs(tt - 0.5) * 2, 3) * meniscus
      return CGPoint(x: tt * w, y: baseY + tiltC + wave + edge)
    }
  }

  /// Catmull-Rom turned into cubics, so the surface isn't a jagged polyline.
  private static func smooth(through pts: [CGPoint]) -> Path {
    var path = Path()
    guard pts.count > 1 else { return path }
    path.move(to: pts[0])
    for i in 0..<pts.count - 1 {
      let p0 = pts[max(i - 1, 0)]
      let p1 = pts[i]
      let p2 = pts[i + 1]
      let p3 = pts[min(i + 2, pts.count - 1)]
      path.addCurve(
        to: p2,
        control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
        control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
      )
    }
    return path
  }
}

/// Soft wash that fades across the glass. `amount` runs from 0 to 1.
private struct TubeShine: View {
  var amount: CGFloat
  /// #8EFAFC
  private static let glow = Color(red: 142 / 255, green: 250 / 255, blue: 252 / 255)

  var body: some View {
    TestTubeShape()
      .fill(
        LinearGradient(
          colors: [
            Self.glow.opacity(0.78 * amount),
            Self.glow.opacity(0.34 * amount),
            Self.glow.opacity(0.06 * amount),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      )
      .overlay {
        TestTubeShape()
          .stroke(Self.glow.opacity(0.9 * amount), lineWidth: 1.5)
          .blur(radius: 1.5)
      }
      .allowsHitTesting(false)
  }
}

/// Open flat lip, round bottom. A test tube, not a pill.
private struct TestTubeShape: InsettableShape {
  var insetAmount: CGFloat = 0

  func path(in rect: CGRect) -> Path {
    let rect = rect.insetBy(dx: insetAmount, dy: insetAmount)
    let radius = max(0, min(rect.width, rect.height) / 2)
    return UnevenRoundedRectangle(
      topLeadingRadius: 1.5,
      bottomLeadingRadius: radius,
      bottomTrailingRadius: radius,
      topTrailingRadius: 1.5
    ).path(in: rect)
  }

  func inset(by amount: CGFloat) -> TestTubeShape {
    var copy = self
    copy.insetAmount += amount
    return copy
  }
}

/// Tube body plus the rolled lip at the mouth. Glass only. Liquid stays on TestTubeShape.
private struct TestTubeGlassShape: InsettableShape {
  var insetAmount: CGFloat = 0
  var lipHeight: CGFloat = 9
  var flare: CGFloat = 2.5

  func path(in rect: CGRect) -> Path {
    let r = rect.insetBy(dx: insetAmount + flare, dy: insetAmount)
    let w = r.width
    let lipR = lipHeight / 2
    let bottomR = w / 2
    let lipRect = CGRect(x: r.minX - flare, y: r.minY, width: w + flare * 2, height: lipHeight)

    var path = Path()
    path.move(to: CGPoint(x: lipRect.minX + lipR, y: lipRect.minY))
    path.addLine(to: CGPoint(x: lipRect.maxX - lipR, y: lipRect.minY))
    path.addArc(
      center: CGPoint(x: lipRect.maxX - lipR, y: lipRect.midY),
      radius: lipR,
      startAngle: .degrees(-90),
      endAngle: .degrees(90),
      clockwise: false
    )
    path.addQuadCurve(
      to: CGPoint(x: r.maxX, y: lipRect.maxY + 4),
      control: CGPoint(x: r.maxX, y: lipRect.maxY)
    )
    path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomR))
    path.addArc(
      center: CGPoint(x: r.midX, y: r.maxY - bottomR),
      radius: bottomR,
      startAngle: .degrees(0),
      endAngle: .degrees(180),
      clockwise: false
    )
    path.addLine(to: CGPoint(x: r.minX, y: lipRect.maxY + 4))
    path.addQuadCurve(
      to: CGPoint(x: lipRect.minX, y: lipRect.maxY),
      control: CGPoint(x: r.minX, y: lipRect.maxY)
    )
    path.addArc(
      center: CGPoint(x: lipRect.minX + lipR, y: lipRect.midY),
      radius: lipR,
      startAngle: .degrees(90),
      endAngle: .degrees(270),
      clockwise: false
    )
    path.closeSubpath()
    return path
  }

  func inset(by amount: CGFloat) -> TestTubeGlassShape {
    var copy = self
    copy.insetAmount += amount
    return copy
  }
}

private struct TubeVessel<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    TestTubeGlassShape()
      .fill(Color(red: 0.96, green: 0.93, blue: 0.82).opacity(0.28))
      .overlay {
        content
          .clipShape(TestTubeShape())
      }
      .overlay { TubeGlassChrome() }
      .shadow(color: .black.opacity(0.28), radius: 8, y: 5)
  }
}

/// Static rim and highlight. Stays put while the inside sloshes.
private struct TubeGlassChrome: View {
  var body: some View {
    TestTubeGlassShape()
      .strokeBorder(
        LinearGradient(
          colors: [
            Color.white.opacity(0.85),
            Color(red: 0.62, green: 0.52, blue: 0.16).opacity(0.7),
            Color.white.opacity(0.2),
            Color(red: 0.28, green: 0.24, blue: 0.08).opacity(0.85),
          ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        ),
        lineWidth: 2.5
      )
      .overlay(alignment: .leading) {
        TestTubeShape()
          .fill(
            LinearGradient(
              colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
              startPoint: .leading,
              endPoint: .trailing
            )
          )
          .frame(width: 6)
          .padding(.top, 22)
          .padding(.bottom, 16)
          .padding(.leading, 4)
      }
      .overlay(alignment: .top) {
        Capsule()
          .stroke(Color.black.opacity(0.25), lineWidth: 1)
          .frame(height: 9)
          .padding(.top, 2)
          .blur(radius: 0.6)
          .mask {
            Rectangle().padding(.top, 5)
          }
      }
      .allowsHitTesting(false)
  }
}
