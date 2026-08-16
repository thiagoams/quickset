import SwiftUI

struct HistoryView: View {
  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
  @AppStorage(AppPreferenceKey.characterCategory) private var characterCategory = CharacterDefaults.category
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0
  @State private var showCharacterEditor = false
  @State private var selectedSession: WorkoutSession?
  @State private var selectedMonth: HistoryMonth?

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

  private var monthSetCount: Int {
    filteredSessions.reduce(0) { $0 + $1.entries.count }
  }

  /// Last-trained routine (or the first one) — drives the automatic monthly set goal.
  private var goalRoutine: WorkoutRoutine? {
    store.routines
      .filter { $0.lastSessionDate != nil }
      .max(by: { ($0.lastSessionDate ?? .distantPast) < ($1.lastSessionDate ?? .distantPast) })
      ?? store.routines.first
  }

  private var suggestedMonthlySetGoal: Int {
    CharacterDefaults.suggestedMonthlySetGoal(setsPerSession: goalRoutine?.targetSetsPerSession ?? 0)
  }

  private var monthlySetGoal: Int {
    monthlySetGoalOverride > 0 ? monthlySetGoalOverride : suggestedMonthlySetGoal
  }

  private var cardDuration: TimeInterval {
    if activeMonth.isCurrent {
      return weekDuration
    }
    return filteredSessions.reduce(0) { sum, session in
      guard let end = session.endDate else { return sum }
      return sum + max(0, end.timeIntervalSince(session.startDate))
    }
  }

  private var weekDuration: TimeInterval {
    let cal = Calendar.current
    let now = Date()
    guard let week = cal.dateInterval(of: .weekOfYear, for: now) else { return 0 }
    return store.sessions.reduce(0) { sum, session in
      guard week.contains(session.startDate), let end = session.endDate else { return sum }
      return sum + max(0, end.timeIntervalSince(session.startDate))
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          if characterEnabled {
            CharacterHistoryCard(
              name: characterName,
              catchphrase: characterCatchphrase,
              category: characterCategory,
              periodLabel: activeMonth.isCurrent ? "THIS WEEK" : activeMonth.title,
              duration: cardDuration,
              completedSets: monthSetCount,
              setGoal: monthlySetGoal,
              onEdit: { showCharacterEditor = true }
            )
            .padding(.bottom, 20)
          }

          if !availableMonths.isEmpty {
            monthFilter
              .padding(.bottom, 12)
          }

          if store.sessions.isEmpty {
            emptyState
              .padding(.top, 24)
          } else if filteredSessions.isEmpty {
            emptyMonthState
              .padding(.top, 24)
          } else {
            ForEach(Array(filteredSessions.enumerated()), id: \.element.id) { index, session in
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
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle("History")
      .qsLargeTitle()
      .preferredColorScheme(.dark)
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
      .sheet(item: $selectedSession) { session in
        HistorySessionDetailView(session: liveSession(for: session) ?? session)
          .presentationDetents([.large])
          .presentationDragIndicator(.visible)
      }
      .task(id: store.sessions.map(\.id)) {
        syncSelectedMonth()
        await backfillCalories()
      }
    }
  }

  private var monthFilter: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(availableMonths) { month in
          let selected = month == activeMonth
          Button {
            selectedMonth = month
          } label: {
            Text(month.shortTitle)
              .font(.system(size: 12, weight: .black))
              .foregroundStyle(selected ? .black : .white)
              .padding(.horizontal, 12)
              .padding(.vertical, 8)
              .background(
                selected ? Color.brandYellow : Color.white.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
              )
          }
          .buttonStyle(.plain)
        }
      }
    }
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
        .font(.system(size: 36, weight: .bold))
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
        .font(.system(size: 36, weight: .bold))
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
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMMM yyyy"
    return df.string(from: date).uppercased()
  }

  var shortTitle: String {
    guard let date else { return id }
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMM yy"
    return df.string(from: date).uppercased()
  }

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

struct CharacterHistoryCard: View {
  var name: String
  var catchphrase: String
  var category: String
  var periodLabel: String
  var duration: TimeInterval
  var completedSets: Int
  var setGoal: Int
  var onEdit: () -> Void

  private var fraction: Double {
    guard setGoal > 0 else { return 0 }
    return min(1, max(0, Double(completedSets) / Double(setGoal)))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(displayName)
            .font(.system(size: 28, weight: .black))
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text("“\(displayCatchphrase)”")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.black)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
        Spacer(minLength: 8)
        Button(action: onEdit) {
          Image(systemName: "pencil")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 36, height: 36)
            .background(Color.white.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit character")
      }

      HStack(spacing: 8) {
        Text(periodLabel)
          .font(.system(size: 11, weight: .black))
          .foregroundStyle(.white)
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(.black, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        Spacer(minLength: 8)
        Text(displayCategory)
          .font(.system(size: 11, weight: .black))
          .foregroundStyle(.black)
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(Color.characterOrange, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
      }

      CharacterGIFArt(name: "CharacterSession0")
        .frame(maxWidth: .infinity)
        .frame(height: 188)
        .clipped()
        .overlay {
          Rectangle()
            .strokeBorder(Color.black, lineWidth: 2)
        }
        .accessibilityLabel("Character")

      Text(sweatLabel)
        .font(.system(size: 16, weight: .black))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)

      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(.black)
        .frame(height: 32)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            let inset: CGFloat = 4
            let innerWidth = max(0, geo.size.width - inset * 2)
            let innerHeight = max(0, geo.size.height - inset * 2)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
              .fill(Color.characterOrange)
              .frame(
                width: max(innerHeight, innerWidth * max(0.04, fraction)),
                height: innerHeight
              )
              .padding(inset)
          }
        }

      Text("\(completedSets)/\(setGoal) SETS TO REACH THE NEXT LEVEL")
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.black)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .padding(16)
    .background(Color.brandYellow, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
  }

  private var displayName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
  }

  private var displayCatchphrase: String {
    let trimmed = catchphrase.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.catchphrase : trimmed).uppercased()
  }

  private var displayCategory: String {
    let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.category : trimmed).uppercased()
  }

  private var sweatLabel: String {
    let total = max(0, Int(duration))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    if hours > 0 {
      return "\(hours)H \(minutes)MIN OF SWEAT AND TEARS"
    }
    return "\(minutes)MIN OF SWEAT AND TEARS"
  }
}

struct CharacterEditSheet: View {
  @Binding var name: String
  @Binding var catchphrase: String
  @Binding var category: String
  @Binding var monthlySetGoalOverride: Int
  var suggestedGoal: Int
  var suggestedRoutineName: String?
  var suggestedSetsPerSession: Int
  @Environment(\.dismiss) private var dismiss

  @State private var draftName = ""
  @State private var draftCatchphrase = ""
  @State private var draftCategory = ""
  @State private var useAutomaticGoal = true
  @State private var draftGoal = CharacterDefaults.monthlySetGoal

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField(CharacterDefaults.name, text: $draftName)
            .textInputAutocapitalization(.characters)
        }
        Section("Phrase") {
          TextField(CharacterDefaults.catchphrase, text: $draftCatchphrase)
            .textInputAutocapitalization(.characters)
        }
        Section("Category") {
          TextField(CharacterDefaults.category, text: $draftCategory)
            .textInputAutocapitalization(.characters)
        }
        Section {
          Toggle("Automatic goal", isOn: $useAutomaticGoal)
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
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
        }
      }
      .preferredColorScheme(.dark)
      .onAppear {
        draftName = name
        draftCatchphrase = catchphrase
        draftCategory = category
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

  private func save() {
    name = normalized(draftName, fallback: CharacterDefaults.name)
    catchphrase = normalized(draftCatchphrase, fallback: CharacterDefaults.catchphrase)
    category = normalized(draftCategory, fallback: CharacterDefaults.category)
    monthlySetGoalOverride = useAutomaticGoal ? 0 : max(1, draftGoal)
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
              .font(.system(size: 9, weight: .black))
              .foregroundStyle(.black)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Color.routineGreen, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
          }
        }

        Text(session.routineName.uppercased())
          .font(.system(size: 26, weight: .black))
          .fontWidth(.compressed)
          .foregroundStyle(.white)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
      }

      Spacer(minLength: 8)

      VStack(alignment: .trailing, spacing: 4) {
        Text(durationLabel)
          .font(.qsNumber(18))
          .foregroundStyle(.white)

        Text(caloriesLabel)
          .font(.qsNumber(18))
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
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE dd-MM"
    return df.string(from: session.startDate).uppercased()
  }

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
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var zoneBreakdown: HeartRateZoneBreakdown?
  @State private var isLoadingZones = false

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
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
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          header

          statsGrid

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
        }
        .padding(20)
        .padding(.bottom, 24)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle("Workout")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
        }
      }
      .preferredColorScheme(.dark)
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
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.routineGreen, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
      }

      Text(session.routineName.uppercased())
        .font(.system(size: 34, weight: .black))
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
        .font(.system(size: 10, weight: .black))
        .foregroundStyle(.secondary)
      Text(value)
        .font(.qsNumber(20))
        .foregroundStyle(tint)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private var importedNote: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("DETAILS")
        .font(.system(size: 11, weight: .black))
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
        .font(.system(size: 11, weight: .black))
        .foregroundStyle(.secondary)

      ForEach(Array(exercises.enumerated()), id: \.element.id) { _, group in
        VStack(alignment: .leading, spacing: 10) {
          Text(group.name.uppercased())
            .font(.system(size: 18, weight: .black))
            .foregroundStyle(.white)

          ForEach(group.sets) { entry in
            HStack {
              Text("SET \(entry.setNumber)")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
              Text("\(entry.reps) REPS")
                .font(.qsNumber(16))
                .foregroundStyle(.white)
              Spacer()
              Text("\(WeightFormatting.displayText(kg: entry.weightKg, system: measurementSystem)) \(measurementSystem.weightLabel)")
                .font(.qsNumber(16))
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
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEEE, MMM d"
    return df.string(from: session.startDate).uppercased()
  }

  private var timeRangeLabel: String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "HH:mm"
    let start = df.string(from: session.startDate)
    if let end = session.endDate {
      return "\(start) – \(df.string(from: end))"
    }
    return start
  }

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
          .font(.system(size: 34, weight: .bold))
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
        .font(.system(size: 15, weight: .semibold))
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
        .font(.system(size: 14, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(.white)
        .frame(width: 48, alignment: .trailing)

      Text(row.rangeLabel)
        .font(.system(size: 12, weight: .medium))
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
