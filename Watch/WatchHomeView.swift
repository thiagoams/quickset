import SwiftUI
import WatchKit

/// Home. The next workout is one tap away, and so is every other one.
struct WatchHomeView: View {
  @Bindable var watchStore: WatchStore
  var onStart: (WorkoutRoutine) -> Void
  var celebrateWeekMark: Bool = false
  var onWeekMarkConsumed: () -> Void = {}
  @State private var syncStatus = WatchSyncService.shared.lastSyncStatus
  @State private var revealedWeekCount: Int?
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.weeklySessionCount) private var syncedWeeklySessions = 0
  @AppStorage(AppPreferenceKey.weeklyGoal) private var weeklyGoal = CharacterDefaults.weeklyGoal

  private var nextRoutine: WorkoutRoutine? {
    guard !watchStore.routines.isEmpty else { return nil }
    let routines = watchStore.routines
    guard let lastIdx = routines.indices.max(by: {
      (routines[$0].lastSessionDate ?? .distantPast) <
      (routines[$1].lastSessionDate ?? .distantPast)
    }), routines[lastIdx].lastSessionDate != nil else {
      return routines.first
    }
    return routines[(lastIdx + 1) % routines.count]
  }

  private var otherRoutines: [WorkoutRoutine] {
    watchStore.routines.filter { $0.id != nextRoutine?.id }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {
        header

        if let nextRoutine {
          WatchNextRoutineCard(routine: nextRoutine) { start(nextRoutine) }

          ForEach(otherRoutines) { routine in
            WatchRoutineRow(
              title: routine.name,
              detail: routine.exercises.isEmpty ? "No exercises yet" : dateLabel(routine.lastSessionDate)
            ) {
              start(routine)
            }
            .disabled(routine.exercises.isEmpty)
          }
        } else {
          ForEach(1...3, id: \.self) { number in
            emptySlot(number: number)
          }

          Text("Add workouts on iPhone — they appear here.")
            .qsFont(13, weight: .medium)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
        }

        syncButton
      }
      .padding(.horizontal, 6)
      .padding(.bottom, 4)
      .clockShade()
    }
    .ignoresSafeArea(edges: .top)
    .background(Color.black)
    .toolbar(.hidden, for: .navigationBar)
    .onAppear {
      syncStatus = WatchSyncService.shared.lastSyncStatus
      syncWeekMarks(animated: celebrateWeekMark)
    }
    .onChange(of: syncedWeeklySessions) { _, _ in
      syncWeekMarks(animated: true)
    }
    .onChange(of: weeklyGoal) { _, _ in
      syncWeekMarks(animated: false)
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetSyncStatusChanged)) { note in
      if let status = note.object as? String { syncStatus = status }
    }
  }

  private func start(_ routine: WorkoutRoutine) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn { WKInterfaceDevice.current().play(.success) }
    onStart(routine)
  }

  // MARK: Header

  private var header: some View {
    HStack(alignment: .bottom, spacing: 7) {
      avatar

      VStack(alignment: .leading, spacing: -6) {
        Text(displayCharacterName)
          .qsFont(12, weight: .heavy)
          .tracking(0.8)
          .lineLimit(1)

        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(shownWeekCount)/\(weeklyGoal)")
            .qsNumberFont(18, weight: .black)
            .foregroundStyle(Color.watchMint)
            .contentTransition(.numericText())
          Text("THIS WEEK")
            .qsFont(12, weight: .bold)
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.leading, 14)
    .padding(.trailing, -4)
    // Starts beside the clock.
    .padding(.top, 15)
    .accessibilityElement(children: .combine)
  }

  /// Head and shoulders over the yellow square, the rest of him cropped.
  private var avatar: some View {
    let height: CGFloat = 75
    return CharacterHomeArt()
      .frame(
        width: CharacterArt.sessionStageWidth(for: CharacterArt.home, height: height, fallback: height * 0.67),
        height: height
      )
      .frame(width: 36, height: 41, alignment: .top)
      .background(alignment: .bottom) { Color.watchYellow.frame(height: 27) }
    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    .accessibilityHidden(true)
  }

  private var shownWeekCount: Int {
    revealedWeekCount ?? min(syncedWeeklySessions, weeklyGoal)
  }

  private func syncWeekMarks(animated: Bool) {
    let target = min(syncedWeeklySessions, weeklyGoal)
    if revealedWeekCount == nil {
      if animated, celebrateWeekMark, target > 0 {
        revealedWeekCount = target - 1
        onWeekMarkConsumed()
        withAnimation(.smooth(duration: 0.52)) {
          revealedWeekCount = target
        }
      } else {
        revealedWeekCount = target
      }
      return
    }
    let current = revealedWeekCount ?? 0
    guard target != current else { return }
    if !animated || target < current {
      revealedWeekCount = target
      return
    }
    withAnimation(.smooth(duration: 0.52)) {
      revealedWeekCount = target
    }
  }

  private var displayCharacterName: String {
    let trimmed = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed.isEmpty ? CharacterDefaults.name : trimmed).uppercased()
  }

  // MARK: Rows

  private var syncButton: some View {
    Button {
      WatchSyncService.shared.syncRoutinesFromPhone()
    } label: {
      Label(syncStatus, systemImage: "arrow.clockwise")
        .qsFont(12, weight: .medium)
        .foregroundStyle(.white.opacity(0.7))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint("Syncs with iPhone")
  }

  private func emptySlot(number: Int) -> some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    return VStack(alignment: .leading, spacing: 4) {
      Image(systemName: "plus")
        .qsFont(16, weight: .heavy)
        .frame(height: 20, alignment: .top)
      Text("ADD ROUTINE")
        .qsFont(14, weight: .bold, design: .rounded)
        .tracking(1.2)
    }
    .foregroundStyle(Color.routineGreen)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.top, 16)
    .padding(.horizontal, 16)
    .padding(.bottom, 20)
    .background(Color.routineGreen.opacity(0.12), in: shape)
    .overlay {
      shape.strokeBorder(Color.routineGreen, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
    }
    .accessibilityLabel("Add routine \(number)")
  }

  private func dateLabel(_ date: Date?) -> String {
    date.map(Self.dateFormatter.string) ?? "New"
  }

  private static let dateFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE, d MMM"
    return df
  }()
}

/// The next workout, with the button that starts it.
private struct WatchNextRoutineCard: View {
  let routine: WorkoutRoutine
  let onStart: () -> Void

  private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Group {
        Text("UP NEXT")
          .qsFont(12, weight: .heavy)
          .tracking(0.8)
        Text(routine.name)
          .qsFont(21, weight: .black)
          .tracking(-0.5)
          .textCase(.uppercase)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, 5)

      if routine.exercises.isEmpty {
        Text("Add exercises on iPhone")
          .qsFont(13, weight: .semibold)
          .padding(.horizontal, 5)
      } else {
        QSGlassButton(
          title: "Start",
          systemImage: "play.fill",
          tint: .white,
          ink: .brand,
          controlSize: .regular,
          action: onStart
        )
        .doubleTapAction()
        .padding(.top, 4)
        .accessibilityLabel("Start \(routine.name)")
      }
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(9)
    .background(Color.brand, in: shape)
    .background(alignment: .top) {
      shape
        .fill(Color(red: 148 / 255, green: 154 / 255, blue: 235 / 255))
        .offset(y: 4)
    }
    .padding(.bottom, 4)
  }
}

/// Any other workout. The whole row starts it.
private struct WatchRoutineRow: View {
  let title: String
  let detail: String
  let onStart: () -> Void

  private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

  var body: some View {
    Button(action: onStart) {
      HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 1) {
          Text(title)
            .qsFont(17, weight: .black)
            .tracking(-0.3)
            .textCase(.uppercase)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
          Text(detail)
            .qsFont(12, weight: .semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Image(systemName: "play.fill")
          .qsFont(16, weight: .black)
      }
      .foregroundStyle(.black)
      .padding(.horizontal, 13)
      .padding(.vertical, 10)
      .background(Color.routineGreen, in: shape)
    }
    .buttonStyle(WatchTilePressStyle(depth: 4))
    .background(alignment: .top) {
      shape
        .fill(Color(red: 12 / 255, green: 158 / 255, blue: 102 / 255))
        .offset(y: 4)
    }
    .padding(.bottom, 4)
    .accessibilityLabel("Start \(title)")
    .accessibilityValue(detail)
  }
}

private struct WatchTilePressStyle: ButtonStyle {
  var depth: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .offset(y: configuration.isPressed ? depth * 0.45 : 0)
      .animation(.spring(duration: 0.18, bounce: 0.12), value: configuration.isPressed)
  }
}

#if DEBUG
#Preview("Home") {
  NavigationStack {
    WatchHomeView(watchStore: WatchPreviewData.store, onStart: { _ in })
  }
  .onAppear {
    UserDefaults.standard.set("BENSINHO", forKey: AppPreferenceKey.characterName)
    UserDefaults.standard.set(2, forKey: AppPreferenceKey.weeklySessionCount)
  }
}
#endif
