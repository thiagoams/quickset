import SwiftUI
import WatchKit

struct WatchHomeView: View {
  @Bindable var watchStore: WatchStore
  /// Blue "START" tile — starts the next routine immediately.
  var onStart: (WorkoutRoutine) -> Void
  /// Green routine card — opens the workout screen without starting yet.
  var onOpen: (WorkoutRoutine) -> Void
  /// Live session the user left; nil when nothing is in progress.
  var activeSession: WorkoutRoutine? = nil
  var onResumeSession: () -> Void = {}
  var onEndSession: () -> Void = {}
  var celebrateWeekMark: Bool = false
  var onWeekMarkConsumed: () -> Void = {}
  @State private var syncStatus = WatchSyncService.shared.lastSyncStatus
  @State private var confirmEndSession = false
  @State private var revealedWeekCount: Int?
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.weeklySessionCount) private var syncedWeeklySessions = 0

  private static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
  private static let homeYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  private static let weekMark = Color(red: 0, green: 1, blue: 161 / 255)
  private static let weeklyGoal = 3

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

  /// Blue “up next” only after someone already trained — same rule as iPhone.
  private var upNext: WorkoutRoutine? {
    guard watchStore.routines.contains(where: { $0.lastSessionDate != nil }) else { return nil }
    return nextRoutine
  }

  private var listedRoutines: [WorkoutRoutine] {
    guard let next = upNext else { return watchStore.routines }
    return [next] + watchStore.routines.filter { $0.id != next.id }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {
        watchHeader

        characterWeekSection

        if let session = activeSession {
          activeSessionTile(session)
        }

        ForEach(listedRoutines) { routine in
          let isNext = upNext?.id == routine.id
          WatchRoutineTile(
            title: routine.name,
            dateText: dateLabel(routine.lastSessionDate),
            showsDateIcon: routine.lastSessionDate != nil,
            symbol: routineSymbol(isNext: isNext, index: listedRoutines.firstIndex(where: { $0.id == routine.id }) ?? 0),
            isNext: isNext
          ) {
            playHaptic(isNext ? .success : .click)
            if isNext {
              onStart(routine)
            } else {
              onOpen(routine)
            }
          }
        }

        if watchStore.routines.isEmpty {
          ForEach(1...3, id: \.self) { number in
            emptySlot(number: number)
          }

          Text("Add workouts on iPhone — they appear here.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
        }

        Button("Sync from iPhone") {
          WatchSyncService.shared.syncRoutinesFromPhone()
        }
        .font(.caption2.bold())
        .buttonStyle(.bordered)

        Text(syncStatus)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)

        Text("build 2")
          .font(.caption2)
          .foregroundStyle(.tertiary)
      }
      .padding(.horizontal, 6)
      .padding(.bottom, 8)
    }
    .background(Self.screenBackground)
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .navigationBar)
    .alert("End workout?", isPresented: $confirmEndSession) {
      Button("End", role: .destructive) { onEndSession() }
      Button("Cancel", role: .cancel) {}
    }
    .onAppear { syncStatus = WatchSyncService.shared.lastSyncStatus }
    .onAppear { syncWeekMarks(animated: celebrateWeekMark) }
    .onChange(of: syncedWeeklySessions) { _, _ in
      syncWeekMarks(animated: true)
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetSyncStatusChanged)) { note in
      if let status = note.object as? String { syncStatus = status }
    }
  }

  private var watchHeader: some View {
    VStack(spacing: -1) {
      Image("HomeWordmark")
        .resizable()
        .scaledToFit()
        .frame(width: 164, height: 44)

      WatchCheckerStripe(square: 14)
        .frame(width: 153, height: 28)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 4)
    .padding(.bottom, 4)
  }

  /// Figma Frame 390: quote + overflowing character + 2/3 + week marks.
  private var characterWeekSection: some View {
    VStack(spacing: 0) {
      Text("Going strong, ahn?")
        .font(.system(size: 14, weight: .black))
        .fontWidth(.expanded)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .zIndex(2)

      Image("HomeSpeechTail")
        .resizable()
        .scaledToFit()
        .frame(width: 12, height: 22)
        .offset(x: -32, y: 2)
        .zIndex(2)

      VStack(spacing: 4) {
        HStack(alignment: .bottom, spacing: 12) {
          Color.clear
            .frame(width: 48, height: 41)
          characterStats
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        weekMarks
      }
      .overlay(alignment: .bottomLeading) {
        characterAvatar
          .offset(y: -36)
      }
      .padding(.top, 10)
      .zIndex(1)
    }
    .frame(maxWidth: .infinity)
  }

  private var characterStats: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(displayCharacterName)
        .font(.system(size: 14, weight: .heavy))
        .tracking(1)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)

      HStack(spacing: 8) {
        Text("\(min(shownWeekCount, Self.weeklyGoal)) / \(Self.weeklyGoal)")
          .font(.qsNumber(26, weight: .black))
          .tracking(-1)
          .foregroundStyle(Self.weekMark)
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
          .contentTransition(.numericText())

        Text("THIS\nWEEK")
          .font(.system(size: 10, weight: .bold, design: .rounded))
          .tracking(1.2)
          .foregroundStyle(.white.opacity(0.8))
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: true, vertical: true)
      }
    }
    .padding(.bottom, 2)
  }

  /// Same crop as iPhone, Watch frame 48×134, yellow 48×41.
  private var characterAvatar: some View {
    Color.clear
      .frame(width: 48, height: 134)
      .overlay {
        ZStack(alignment: .top) {
          RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(Self.homeYellow)
            .frame(width: 48, height: 41)
            .overlay {
              RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(Color.black, lineWidth: 1)
            }
            .offset(y: 93)

          CharacterGIFArt(name: "CharacterHome", fit: true)
            .frame(width: 193, height: 193)
        }
        .frame(width: 48, height: 134, alignment: .top)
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
    .padding(.bottom, 4)
    .frame(maxWidth: .infinity)
  }

  private var shownWeekCount: Int {
    revealedWeekCount ?? min(syncedWeeklySessions, Self.weeklyGoal)
  }

  private func weeklyMark(filled: Bool) -> some View {
    ZStack {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color(white: 0.73))
        .frame(width: 30, height: 30)
        .offset(y: 4)

      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(.white)
        .frame(width: 30, height: 30)

      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(Color(white: 0.13))
        .frame(width: 24, height: 24)
        .overlay {
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Self.weekMark)
            .scaleEffect(filled ? 1 : 0.001)
        }
        .overlay {
          Image(systemName: "checkmark")
            .font(.system(size: 16, weight: .black))
            .foregroundStyle(.black)
            .scaleEffect(filled ? 1 : 0.4)
            .opacity(filled ? 1 : 0)
            .rotationEffect(.degrees(filled ? 0 : -16))
            .animation(
              .spring(response: 0.42, dampingFraction: 0.52).delay(filled ? 0.12 : 0),
              value: filled
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
    .frame(width: 30, height: 30, alignment: .top)
  }

  private func syncWeekMarks(animated: Bool) {
    let target = min(syncedWeeklySessions, Self.weeklyGoal)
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

  private func activeSessionTile(_ routine: WorkoutRoutine) -> some View {
    HStack(alignment: .center, spacing: 8) {
      Button {
        playHaptic(.click)
        onResumeSession()
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("SESSION OPEN")
            .font(.caption2.bold())
            .opacity(0.85)
          Text(routine.name.uppercased())
            .font(.headline.bold())
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      Button {
        confirmEndSession = true
      } label: {
        Image(systemName: "xmark")
          .font(.caption.bold())
          .foregroundStyle(.black)
          .frame(width: 28, height: 28)
          .background(Color.black.opacity(0.12))
          .clipShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("End workout")
    }
    .padding(10)
    .background(Color.yellow)
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25)
        .frame(height: 5)
    }
    .clipShape(RoundedRectangle(cornerRadius: 10))
  }

  private func playHaptic(_ type: WKHapticType) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    WKInterfaceDevice.current().play(type)
  }

  private func routineSymbol(isNext: Bool, index: Int) -> String {
    if isNext { return "dumbbell.fill" }
    let alts = ["dumbbell.fill", "figure.strengthtraining.functional", "figure.strengthtraining.traditional"]
    return alts[index % alts.count]
  }

  private func emptySlot(number: Int) -> some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    return VStack(alignment: .leading, spacing: 4) {
      Image(systemName: "plus")
        .font(.system(size: 16, weight: .heavy))
        .frame(height: 20, alignment: .top)
      Text("ADD ROUTINE")
        .font(.system(size: 14, weight: .bold, design: .rounded))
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
    guard let date else { return "NEW" }
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "EEE, d MMM"
    return df.string(from: date).uppercased()
  }
}

/// Figma `start-workout-tile`: 178×130 hug, r26, pad 16/16/20/16, gap 4.
private struct WatchRoutineTile: View {
  let title: String
  let dateText: String
  var showsDateIcon = true
  let symbol: String
  let isNext: Bool
  let action: () -> Void

  private let radius: CGFloat = 26
  private let depth: CGFloat = 5

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: radius, style: .continuous)
  }

  private var fill: Color { isNext ? Color.brand : Color.routineGreen }
  private var ink: Color { isNext ? .white : .black }
  /// Periwinkle / darker mint lips from the home Figma — no Color.mix (watchOS 10).
  private var slab: Color {
    isNext
      ? Color(red: 148 / 255, green: 154 / 255, blue: 235 / 255)
      : Color(red: 12 / 255, green: 158 / 255, blue: 102 / 255)
  }
  private var rim: Color {
    isNext ? Color.white.opacity(0.38) : Color.white.opacity(0.22)
  }

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .top, spacing: 0) {
          Image(systemName: symbol)
            .font(.system(size: 16, weight: .heavy))
            .symbolRenderingMode(.monochrome)
            .frame(height: 16, alignment: .center)
          Spacer(minLength: 0)
        }
        .padding(.vertical, 2)

        VStack(alignment: .leading, spacing: 4) {
          Text(title.uppercased())
            .font(.system(size: 22, weight: .black))
            .tracking(-0.5)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)

          HStack(alignment: .center, spacing: 8) {
            if showsDateIcon {
              Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                .font(.system(size: 14, weight: .bold))
            }
            Text(dateText)
              .font(.system(size: 14, weight: .bold, design: .rounded))
              .tracking(1.2)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .opacity(0.72)
        }
      }
      .foregroundStyle(ink)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 16)
      .padding(.horizontal, 16)
      .padding(.bottom, 20)
      .background(fill, in: shape)
      .overlay {
        shape.strokeBorder(rim, lineWidth: 1.5)
      }
    }
    .buttonStyle(WatchTilePressStyle(depth: depth))
    .background(alignment: .top) {
      shape
        .fill(slab)
        .offset(y: depth)
    }
    .padding(.bottom, depth)
    .accessibilityLabel(title)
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

private struct WatchCheckerStripe: View {
  var square: CGFloat

  private let yellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  private let dark = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)

  var body: some View {
    Canvas { context, size in
      let columns = Int(ceil(size.width / square))
      let rows = Int(ceil(size.height / square))
      for row in 0..<rows {
        for column in 0..<columns {
          let color = (row + column).isMultiple(of: 2) ? dark : yellow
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
