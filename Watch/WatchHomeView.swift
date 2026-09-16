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
  @State private var syncStatus = WatchSyncService.shared.lastSyncStatus
  @State private var confirmEndSession = false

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

  private var hasAnyRoutine: Bool { !watchStore.routines.isEmpty }

  private var startWorkoutSubtitle: String {
    if let name = activeSession?.name, !name.isEmpty {
      return "RESUME: \(name.uppercased())"
    }
    if hasAnyRoutine {
      return "UP NEXT: \(nextRoutine?.name.uppercased() ?? "—")"
    }
    return "ADD ON iPHONE"
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 8) {
        if let session = activeSession {
          activeSessionTile(session)
        }

        startWorkoutButton

        ForEach(watchStore.routines) { routine in
          filledSlot(routine)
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
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
    }
    .background(Color.black)
    .navigationTitle("QuickSet")
    .qsLargeTitle()
    .alert("End workout?", isPresented: $confirmEndSession) {
      Button("End", role: .destructive) { onEndSession() }
      Button("Cancel", role: .cancel) {}
    }
    .onAppear { syncStatus = WatchSyncService.shared.lastSyncStatus }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetSyncStatusChanged)) { note in
      if let status = note.object as? String { syncStatus = status }
    }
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

  private var startWorkoutButton: some View {
    Button {
      if activeSession != nil {
        playHaptic(.click)
        onResumeSession()
      } else if let next = nextRoutine {
        playHaptic(.success)
        onStart(next)
      }
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "dumbbell.fill")
          .font(.caption.bold())
        Text("START")
          .font(.headline.bold())
        Text(startWorkoutSubtitle)
          .font(.caption2.bold())
          .opacity(0.85)
          .lineLimit(1)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background(hasAnyRoutine ? Color.brand : Color.brand.opacity(0.35))
      .overlay(alignment: .bottom) {
        Color.black.opacity(0.25)
          .frame(height: 5)
      }
      .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .disabled(!hasAnyRoutine)
  }

  private func filledSlot(_ routine: WorkoutRoutine) -> some View {
    Button {
      playHaptic(.click)
      onOpen(routine)
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "list.bullet")
          .font(.caption2.bold())
        Text(routine.name.uppercased())
          .font(.headline.bold())
          .lineLimit(2)
          .minimumScaleFactor(0.8)
        Text(dateLabel(routine.lastSessionDate))
          .font(.caption2.bold())
          .opacity(0.8)
      }
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background(Color.routineGreen)
      .overlay(alignment: .bottom) {
        Color.black.opacity(0.25)
          .frame(height: 5)
      }
      .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
  }

  private func emptySlot(number: Int) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Image(systemName: "plus")
        .font(.caption.bold())
      Text("ADD")
        .font(.headline.bold())
      Text("ROUTINE")
        .font(.caption2.bold())
        .opacity(0.7)
    }
    .foregroundStyle(Color.routineGreen.opacity(0.55))
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(Color.white.opacity(0.04))
    .overlay {
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(Color.routineGreen.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
    }
    .overlay(alignment: .topTrailing) {
      Text("\(number)")
        .font(.caption2.bold())
        .foregroundStyle(Color.routineGreen.opacity(0.45))
        .padding(8)
    }
  }

  private func dateLabel(_ date: Date?) -> String {
    guard let date else { return "NEW" }
    let df = DateFormatter()
    df.dateFormat = "EEE dd-MM"
    return df.string(from: date).uppercased()
  }
}
