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
  /// The month's name has scrolled under the bar, so the bar shows it.
  @State private var isMonthInBar = false
  /// What the list has to fill so the strip can stay under the bar, even in a month with one workout.
  @State private var minListHeight: CGFloat = 0

  @State private var stripShade = StripShade()

  private static let stripTop = "stripTop"

  private var availableMonths: [HistoryMonth] {
    HistoryMonth.months(from: store.sessions)
  }

  private var activeMonth: HistoryMonth {
    if let selectedMonth, availableMonths.contains(selectedMonth) {
      return selectedMonth
    }
    return HistoryMonth.current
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

  private func characterCard(months: [LaundryMonth], index: Int, scale: LaundryScale) -> some View {
    CharacterHistoryCard(
      month: months[index],
      previous: months[..<index].last { $0.pairs > 0 },
      scale: scale,
      roomLift: historyTopPull,
      isCovered: selectedSession != nil,
      onOpenSession: { selectedSession = $0 }
    )
  }

  var body: some View {
    NavigationStack {
      let months = availableMonths
      let sessionsByMonth = Dictionary(grouping: store.sessions) { HistoryMonth(containing: $0.startDate) }
      let laundries = months.map { laundry(for: $0, in: sessionsByMonth) }
      let scale = LaundryScale(
        bestLiters: laundries.map(\.liters).max() ?? 0,
        bestPairs: laundries.map(\.pairs).max() ?? 0
      )
      let index = months.firstIndex(of: activeMonth) ?? months.count - 1
      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            if characterEnabled {
              characterCard(months: laundries, index: index, scale: scale)
                .padding(.bottom, 12)
            }

            if store.sessions.isEmpty {
              emptyHistory
                .padding(.horizontal, 16)
                .padding(.top, characterEnabled ? 0 : 32)
            } else {
              monthTitle
                .padding(.top, characterEnabled ? 0 : 32)

              Color.clear
                .frame(height: 1)
                .id(Self.stripTop)

              Section {
                workouts(before: months[..<index])
                  .padding(.horizontal, 16)
                  .padding(.top, 8)
                  .frame(minHeight: minListHeight, alignment: .top)
                  .onGeometryChange(for: CGFloat.self) { geo in
                    // How much of the list is behind the strip, up to a full fade.
                    guard let visible = geo.bounds(of: .scrollView) else { return 0 }
                    return min(1, max(0, (visible.minY + HistoryMonthStrip.height) / StripBackdrop.fade))
                  } action: { [stripShade] amount in
                    stripShade.amount = amount
                  }
              } header: {
                HistoryMonthStrip(
                  months: months,
                  fills: laundries.map { scale.sweatFill($0) },
                  selected: months[index],
                  onPick: { pick($0, scroll) }
                )
                // Rows pass behind the bar too, so the black goes up under it.
                .background {
                  StripBackdrop(shade: stripShade)
                    .padding(.top, isMonthInBar ? -160 : 0)
                }
              }
            }
          }
          .padding(.bottom, 24)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geo in
          // The container leaves the bars out. The top one comes and goes, so put it back.
          geo.containerSize.height + geo.contentInsets.top
        } action: { _, height in
          // The bar at its smallest and the strip stay on screen above the list.
          minListHeight = max(0, height - StatusBarAppearance.windowTopInset - 44 - HistoryMonthStrip.height)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("History")
        .qsLargeTitle()
        .toolbar {
          ToolbarItem(placement: .largeTitle) {
            PageTitle("History")
          }
          // Once the page scrolls, the bar names the month instead of the page.
          ToolbarItem(placement: .principal) {
            monthName(size: 24)
              .opacity(isMonthInBar ? 1 : 0)
              .accessibilityHidden(!isMonthInBar)
          }
        }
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
      }
      .task(id: store.sessions.map(\.id)) {
        syncSelectedMonth()
        await backfillCalories()
      }
    }
  }

  /// Scrolls away. The bar picks the name up from here.
  private var monthTitle: some View {
    monthName(size: 40)
      .accessibilityAddTraits(.isHeader)
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: Bool.self) { geo in
        // Under the bar, whose bottom edge is the top of the scroll view's safe area.
        guard let visible = geo.bounds(of: .scrollView) else { return false }
        return visible.minY > geo.size.height * 0.6
      } action: { isUnder in
        withAnimation(.easeOut(duration: 0.15)) { isMonthInBar = isUnder }
      }
  }

  private func monthName(size: CGFloat) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
      Text(activeMonth.name.uppercased())
        .qsFont(size, weight: .black)
        .fontWidth(.compressed)
        .foregroundStyle(.white)
      Text(String(activeMonth.year))
        .qsNumberFont(size)
        .foregroundStyle(Color(white: 0.57))
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private func workouts(before earlier: ArraySlice<HistoryMonth>) -> some View {
    let sessions = filteredSessions
    if sessions.isEmpty {
      let previous = earlier.last { month in store.sessions.contains { month.contains($0.startDate) } }
      emptyMonth(previous: previous)
        .padding(.top, 8)
    } else {
      VStack(spacing: 14) {
        ForEach(HistoryWeek.weeks(from: sessions)) { week in
          HistoryWeekCard(
            week: week,
            onOpen: { selectedSession = $0 },
            onDelete: { sessionPendingDelete = $0 }
          )
        }
      }
    }
  }

  private func pick(_ month: HistoryMonth, _ scroll: ScrollViewProxy) {
    guard month != activeMonth else { return }
    if UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true {
      UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }
    selectedMonth = month
    // Deep in another month's list: start this one from its first week.
    if isMonthInBar { scroll.scrollTo(Self.stripTop, anchor: .top) }
  }

  private func syncSelectedMonth() {
    let months = availableMonths
    guard !months.isEmpty else {
      selectedMonth = nil
      return
    }
    if let selectedMonth, months.contains(selectedMonth) { return }
    selectedMonth = .current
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

  /// Workouts in other months, none in this one.
  @ViewBuilder
  private func emptyMonth(previous: HistoryMonth?) -> some View {
    if activeMonth.isCurrent {
      emptyCurrentMonth(previous: previous)
    } else {
      EmptyHistoryReceipt(
        title: "Bone dry",
        lines: [
          characterEnabled
            ? .init(label: "Clean socks", value: "All of them")
            : .init(label: "Workouts", value: "0")
        ]
      )
    }
  }

  private func emptyCurrentMonth(previous: HistoryMonth?) -> some View {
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

  /// "Nov"
  var shortName: String { String(name.prefix(3)) }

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

  private var date: Date? {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: 1))
  }

  func contains(_ date: Date) -> Bool {
    let comps = Calendar.current.dateComponents([.year, .month], from: date)
    return comps.year == year && comps.month == month
  }

  /// Oldest first, up to the current month. Months without workouts stay in, as empty kettlebells.
  static func months(from sessions: [WorkoutSession]) -> [HistoryMonth] {
    var found = Set(sessions.map { HistoryMonth(containing: $0.startDate) })
    found.insert(.current)
    // A workout saved with a wrong date would otherwise drag in decades of empty months.
    if let first = found.map(\.ordinal).min(), HistoryMonth.current.ordinal - first <= longestFilledSpan {
      for ordinal in first...max(first, HistoryMonth.current.ordinal) {
        found.insert(HistoryMonth(ordinal: ordinal))
      }
    }
    return found.sorted { $0.ordinal < $1.ordinal }
  }

  private static let longestFilledSpan = 60

  /// Months since year zero.
  private var ordinal: Int { year * 12 + month - 1 }

  private init(ordinal: Int) {
    year = ordinal / 12
    month = ordinal % 12 + 1
  }
}

@Observable
private final class StripShade {
  /// 0 with the list resting under the strip, 1 once it has slid behind it.
  var amount: CGFloat = 0
}

/// Black behind the months that melts into the list below instead of ending in a line.
private struct StripBackdrop: View {
  static let fade: CGFloat = 72

  var shade: StripShade

  var body: some View {
    Color.black
      .overlay(alignment: .bottom) {
        LinearGradient(
          stops: [
            .init(color: .black, location: 0),
            .init(color: .black.opacity(0.85), location: 0.2),
            .init(color: .black.opacity(0.5), location: 0.45),
            .init(color: .black.opacity(0.14), location: 0.75),
            .init(color: .clear, location: 1),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: Self.fade)
        .offset(y: Self.fade)
        .opacity(shade.amount)
      }
      .allowsHitTesting(false)
  }
}

/// Every month as a small kettlebell, filled with that month's sweat.
private struct HistoryMonthStrip: View {
  var months: [HistoryMonth]
  /// How full each kettlebell is, from 0 to 1.
  var fills: [Double]
  var selected: HistoryMonth
  var onPick: (HistoryMonth) -> Void

  static let height: CGFloat = 92
  private static let cellSize = CGSize(width: 56, height: 80)
  private static let yearWidth: CGFloat = 48
  private static let spacing: CGFloat = 4
  private static let margin: CGFloat = 12
  private static let quietSweat = Color(red: 168 / 255, green: 138 / 255, blue: 36 / 255)

  var body: some View {
    // UIKit scroller, not a SwiftUI ScrollView. A nested SwiftUI ScrollView makes
    // iOS 26 lock the large title inline before the page has scrolled.
    MonthScroller(focusX: selectedMidX) {
      HStack(spacing: Self.spacing) {
        ForEach(Array(months.enumerated()), id: \.element) { index, month in
          if startsYear(index) {
            Text(String(month.year))
              .font(.system(size: 15, weight: .bold, design: .rounded))
              .foregroundStyle(Color(white: 0.57))
              .frame(width: Self.yearWidth)
          }
          cell(month, fill: fills[index])
        }
      }
      .padding(.horizontal, Self.margin)
    }
    .frame(height: Self.cellSize.height)
    .frame(height: Self.height)
  }

  private func startsYear(_ index: Int) -> Bool {
    index > 0 && months[index].year != months[index - 1].year
  }

  /// Middle of the selected month, measured along the whole strip.
  private var selectedMidX: CGFloat {
    var x = Self.margin
    for (index, month) in months.enumerated() {
      if startsYear(index) { x += Self.yearWidth + Self.spacing }
      if month == selected { break }
      x += Self.cellSize.width + Self.spacing
    }
    return x + Self.cellSize.width / 2
  }

  private func cell(_ month: HistoryMonth, fill: Double) -> some View {
    let isSelected = month == selected
    return Button {
      onPick(month)
    } label: {
      VStack(spacing: 5) {
        MonthKettlebell(
          fill: fill,
          glass: Color(white: isSelected ? 0.57 : 0.28),
          sweat: isSelected ? .brandYellow : Self.quietSweat
        )
        .frame(width: 36, height: 43)
        Text(month.shortName)
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(isSelected ? .white : Color(white: 0.7))
      }
      .padding(.bottom, 7)
      .frame(width: Self.cellSize.width, height: Self.cellSize.height, alignment: .bottom)
      .background(
        isSelected ? Color(white: 0.17) : .clear,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(month.name) \(String(month.year))")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

private struct MonthKettlebell: View {
  var fill: Double
  var glass: Color
  var sweat: Color

  var body: some View {
    KettlebellHandle()
      .stroke(glass, lineWidth: 4.5)
      .overlay {
        KettlebellBody()
          .fill(glass)
          .overlay {
            GeometryReader { geo in
              // The body is the lower part of the drawing, from 10 to 32 out of 34.
              let bottom = geo.size.height * 32 / 34
              let level = geo.size.height * 22 / 34 * min(1, max(0, fill))
              sweat
                .frame(height: level)
                .offset(y: bottom - level)
            }
            .clipShape(KettlebellBody())
          }
      }
      .accessibilityHidden(true)
  }
}

/// Drawn on a 28 by 34 grid, like the body under it.
private struct KettlebellHandle: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 8.5, y: 13))
    path.addCurve(to: CGPoint(x: 14, y: 3.5), control1: CGPoint(x: 5, y: 4), control2: CGPoint(x: 8, y: 3.5))
    path.addCurve(to: CGPoint(x: 19.5, y: 13), control1: CGPoint(x: 20, y: 3.5), control2: CGPoint(x: 23, y: 4))
    return path.applying(CGAffineTransform(scaleX: rect.width / 28, y: rect.height / 34))
  }
}

private struct KettlebellBody: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 14, y: 10))
    path.addCurve(to: CGPoint(x: 26, y: 21.5), control1: CGPoint(x: 21, y: 10), control2: CGPoint(x: 26, y: 15))
    path.addCurve(to: CGPoint(x: 20, y: 32), control1: CGPoint(x: 26, y: 27), control2: CGPoint(x: 22.5, y: 32))
    path.addLine(to: CGPoint(x: 8, y: 32))
    path.addCurve(to: CGPoint(x: 2, y: 21.5), control1: CGPoint(x: 5.5, y: 32), control2: CGPoint(x: 2, y: 27))
    path.addCurve(to: CGPoint(x: 14, y: 10), control1: CGPoint(x: 2, y: 15), control2: CGPoint(x: 7, y: 10))
    path.closeSubpath()
    return path.applying(CGAffineTransform(scaleX: rect.width / 28, y: rect.height / 34))
  }
}

/// Horizontal strip without a SwiftUI `ScrollView`, so the navigation bar
/// keeps tracking the page scroll and the large title can expand.
private struct MonthScroller<Content: View>: UIViewRepresentable {
  /// Kept in the middle of the screen when it changes.
  var focusX: CGFloat
  var content: Content

  init(focusX: CGFloat, @ViewBuilder content: () -> Content) {
    self.focusX = focusX
    self.content = content()
  }

  func makeUIView(context: Context) -> FocusScrollView {
    let scroll = FocusScrollView()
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
    scroll.focusX = focusX
    return scroll
  }

  func updateUIView(_ scroll: FocusScrollView, context: Context) {
    context.coordinator.host?.rootView = content
    scroll.focusX = focusX
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  final class Coordinator {
    var host: UIHostingController<Content>?
  }
}

private final class FocusScrollView: UIScrollView {
  var focusX: CGFloat = 0 {
    didSet {
      guard focusX != oldValue else { return }
      needsFocus = true
      setNeedsLayout()
    }
  }
  private var needsFocus = true
  private var hasFocused = false

  override func layoutSubviews() {
    super.layoutSubviews()
    // The strip has no size until its content is laid out.
    guard needsFocus, bounds.width > 0, contentSize.width >= focusX else { return }
    needsFocus = false
    let end = max(0, contentSize.width - bounds.width)
    let x = min(end, max(0, focusX - bounds.width / 2))
    setContentOffset(CGPoint(x: x, y: 0), animated: hasFocused && !UIAccessibility.isReduceMotionEnabled)
    hasFocused = true
  }
}

/// The History bar is clear and sits on top of the character card. Leave the title
/// in place, but let taps fall through to the card underneath.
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
    // The lift is where the title ends. Before it is known, sit where it usually lands.
    let ropeTop = roomLift > 0 ? roomLift : size.height * 0.42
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
    .overlay(alignment: .top) {
      // A second shade right behind the title, so white reads on the wall.
      LinearGradient(
        stops: [
          .init(color: .black.opacity(0), location: 0.28),
          .init(color: .black.opacity(0.6), location: 0.48),
          .init(color: .black.opacity(0.62), location: 0.68),
          .init(color: .black.opacity(0), location: 1),
        ],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 250)
    }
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

/// The big title of a tab, in the navigation bar's own large title slot.
struct PageTitle: View {
  var title: String

  init(_ title: String) { self.title = title }

  var body: some View {
    Text(title.uppercased())
      .font(.system(size: 48, weight: .black))
      .fontWidth(.compressed)
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityLabel(title)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Small sheet over Home or Settings. Nothing changes until it is confirmed.
struct CharacterEditSheet: View {
  @Binding var name: String
  @Binding var catchphrase: String
  @Binding var weeklyGoal: Int
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  @State private var draftName: String
  @State private var draftCatchphrase: String
  @State private var draftGoal: Int
  @FocusState private var isTyping: Bool

  init(name: Binding<String>, catchphrase: Binding<String>, weeklyGoal: Binding<Int>) {
    _name = name
    _catchphrase = catchphrase
    _weeklyGoal = weeklyGoal
    _draftName = State(initialValue: Self.calm(name.wrappedValue, eachWord: true))
    _draftCatchphrase = State(initialValue: Self.calm(catchphrase.wrappedValue))
    _draftGoal = State(initialValue: weeklyGoal.wrappedValue)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          LabeledContent("Name") {
            TextField("Name", text: $draftName, prompt: Text(Self.calm(CharacterDefaults.name, eachWord: true)))
              .textInputAutocapitalization(.words)
          }
          LabeledContent("Phrase") {
            TextField("Phrase", text: $draftCatchphrase, prompt: Text(Self.calm(CharacterDefaults.catchphrase)))
              .textInputAutocapitalization(.sentences)
          }
        }
        .multilineTextAlignment(.trailing)
        .focused($isTyping)

        Section {
          Stepper(value: $draftGoal, in: CharacterDefaults.weeklyGoalRange) {
            LabeledContent("Workouts a week") {
              Text("\(draftGoal)")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(draftGoal)))
            }
          }
          .animation(.snappy, value: draftGoal)
        }
      }
      .navigationTitle("Edit character")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(role: .confirm, action: commitAndSave)
        }
      }
    }
    .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(330)])
    .preferredColorScheme(.dark)
  }

  /// The card shouts everything by itself, and both used to be saved in capitals.
  private static func calm(_ text: String, eachWord: Bool = false) -> String {
    guard text == text.uppercased() else { return text }
    return eachWord ? text.lowercased().capitalized : text.prefix(1) + text.dropFirst().lowercased()
  }

  /// The field is still editing when the checkmark is tapped, so the draft is stale until
  /// focus drops. A sheet binding into `@AppStorage` also drops the write.
  private func commitAndSave() {
    isTyping = false
    DispatchQueue.main.async { save() }
  }

  private func save() {
    let savedName = normalized(draftName, fallback: CharacterDefaults.name)
    let savedPhrase = normalized(draftCatchphrase, fallback: CharacterDefaults.catchphrase)

    let defaults = UserDefaults.standard
    defaults.set(savedName, forKey: AppPreferenceKey.characterName)
    defaults.set(savedPhrase, forKey: AppPreferenceKey.characterCatchphrase)
    defaults.set(draftGoal, forKey: AppPreferenceKey.weeklyGoal)

    name = savedName
    catchphrase = savedPhrase
    weeklyGoal = draftGoal
    CloudPrefsSync.push()
    PhoneSyncService.shared.pushPreferences()
    dismiss()
  }

  private func normalized(_ value: String, fallback: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? fallback : trimmed
  }
}

extension WorkoutSession {
  /// Brought in from Apple Health, so it was done outside QuickSet.
  var isFromHealth: Bool { healthKitUUID != nil }

  /// Imports are saved under the name of the app or watch they came from, which is not a workout name.
  var historyTitle: String { isFromHealth ? "Strength Training" : routineName }
}

/// The workouts of one month that fall in the same calendar week, newest first.
private struct HistoryWeek: Identifiable {
  var start: Date
  var sessions: [WorkoutSession]

  var id: Date { start }

  /// `sessions` comes newest first, and so do the weeks.
  static func weeks(from sessions: [WorkoutSession]) -> [HistoryWeek] {
    var weeks: [HistoryWeek] = []
    for session in sessions {
      let start = weekStart(of: session.startDate)
      if weeks.last?.start == start {
        weeks[weeks.count - 1].sessions.append(session)
      } else {
        weeks.append(HistoryWeek(start: start, sessions: [session]))
      }
    }
    return weeks
  }

  /// "This week", "Last week", "Dec 14 – 20" or "Nov 30 – Dec 6".
  var title: String {
    let calendar = Calendar.current
    let thisWeek = Self.weekStart(of: Date())
    if start == thisWeek { return "This week" }
    if let last = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeek), Self.weekStart(of: last) == start {
      return "Last week"
    }
    guard let end = calendar.date(byAdding: .day, value: 6, to: start) else {
      return Self.dayFormatter.string(from: start)
    }
    let endText = calendar.isDate(start, equalTo: end, toGranularity: .month)
      ? String(calendar.component(.day, from: end))
      : Self.dayFormatter.string(from: end)
    return "\(Self.dayFormatter.string(from: start)) – \(endText)"
  }

  private static func weekStart(of date: Date) -> Date {
    Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? Calendar.current.startOfDay(for: date)
  }

  private static let dayFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMM d"
    return df
  }()
}

private struct HistoryWeekCard: View {
  var week: HistoryWeek
  var onOpen: (WorkoutSession) -> Void
  var onDelete: (WorkoutSession) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(week.title)
        .font(.headline)
        .foregroundStyle(BensoletaStyle.secondary)
        .padding(.vertical, 12)
        .accessibilityAddTraits(.isHeader)

      ForEach(week.sessions) { session in
        Rectangle()
          .fill(BensoletaStyle.divider)
          .frame(height: 1)
        Button {
          onOpen(session)
        } label: {
          HistorySessionRow(session: session)
        }
        .buttonStyle(.plain)
        .contextMenu {
          Button("Delete workout", systemImage: "trash", role: .destructive) {
            onDelete(session)
          }
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 4)
    .background(BensoletaStyle.windowFill, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
  }
}

private struct HistorySessionRow: View {
  let session: WorkoutSession

  var body: some View {
    HStack(spacing: 14) {
      VStack(spacing: 0) {
        Text(Self.weekdayFormatter.string(from: session.startDate))
          .font(.footnote.weight(.semibold))
          .foregroundStyle(BensoletaStyle.secondary)
        Text(String(Calendar.current.component(.day, from: session.startDate)))
          .qsNumberFont(26)
          .foregroundStyle(.white)
      }
      .fixedSize()
      .frame(minWidth: 40)

      VStack(alignment: .leading, spacing: 3) {
        Text(session.historyTitle.uppercased())
          .qsFont(26, weight: .black)
          .fontWidth(.compressed)
          .foregroundStyle(.white)
          .lineLimit(3)
          .fixedSize(horizontal: false, vertical: true)

        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) { stats }
          VStack(alignment: .leading, spacing: 2) { stats }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      if session.isFromHealth {
        VStack(spacing: 4) {
          Image(systemName: "heart.fill")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.35))
            .frame(width: 30, height: 30)
            .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
          Text("Health")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(BensoletaStyle.secondary)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From Apple Health")
      }
    }
    .padding(.vertical, 12)
    .frame(minHeight: 76)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityHint("Shows workout details")
  }

  /// Only what was recorded. A missing number leaves no dashes behind.
  @ViewBuilder
  private var stats: some View {
    if let minutes { stat(minutes, "min") }
    if let calories { stat(calories, "kcal") }
  }

  private func stat(_ value: Int, _ unit: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text(String(value))
        .font(.system(.subheadline, design: .rounded, weight: .bold))
        .foregroundStyle(.white)
      Text(unit)
        .font(.subheadline)
        .foregroundStyle(BensoletaStyle.secondary)
    }
    .lineLimit(1)
  }

  private var minutes: Int? {
    session.endDate.map { max(0, Int($0.timeIntervalSince(session.startDate) / 60)) }
  }

  private var calories: Int? {
    guard let cal = session.activeCalories, cal.isFinite, cal > 0 else { return nil }
    return Int(min(cal, 9_999))
  }

  private static let weekdayFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE"
    return df
  }()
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
  @State private var news: NewsPiece?
  @State private var newsBreakdown: HeartRateZoneBreakdown?
  @State private var newsExport = NewsExport()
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

  /// Reads the card again from what was kept with the workout.
  private func loadNews() {
    news = NewsPiece(
      session: liveSession,
      history: store.sessions.before(session),
      stats: shareStats,
      breakdown: newsBreakdown
    )
    guard let song = news?.state.song, song.artwork == nil else { return }
    Task {
      guard let cover = await song.lookUpCover(for: session.id), news?.state.song == song else { return }
      news?.state.song?.artwork = cover
    }
  }

  private var shareLabel: some View {
    Group {
      if let progress = newsExport.progress {
        Text("Going to print \(Int(progress * 100))%").monospacedDigit()
      } else {
        Label("Share the pain", systemImage: "square.and.arrow.up")
      }
    }
    .frame(maxWidth: .infinity)
  }

  private var exercises: [LoggedExercise] {
    LoggedExercise.list(in: session)
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 20) {
          header

          NewsPreview(piece: news, isPaused: showsNews || newsExport.progress != nil) { showsNews = true }

          if let news {
            NewsShareButton(piece: news, export: newsExport) { shareLabel }
              .font(.system(size: 17, weight: .semibold, design: .rounded))
              .buttonStyle(.glass)
              .buttonBorderShape(.capsule)
              .buttonSizing(.flexible)
              .controlSize(.large)
              .tint(.white)
              .foregroundStyle(.white)
          }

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
          if let news {
            NewsShareButton(piece: news, export: newsExport) {
              Label("Share the pain", systemImage: "square.and.arrow.up")
            }
            .foregroundStyle(.white)
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
            .foregroundStyle(.white)
        }
      }
      .preferredColorScheme(.dark)
      .fullScreenCover(isPresented: $showsNews) {
        if let news {
          WorkoutNewsScreen(session: liveSession, stats: shareStats, opening: news) {
            loadNews()
            showsNews = false
          }
        }
      }
      .newsExportAlert(newsExport)
      .onDisappear {
        newsExport.cancel()
        NewsArt.shared.drop()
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

      Text(session.historyTitle.uppercased())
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
    newsBreakdown = breakdown.flatMap { $0.samples.count > 1 ? $0 : nil }
    await NewsArt.warmUp()
    loadNews()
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
