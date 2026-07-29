import SwiftUI

struct WatchHomeView: View {
  @Bindable var watchStore: WatchStore
  var onStart: (WorkoutRoutine) -> Void
  @State private var syncStatus = WatchSyncService.shared.lastSyncStatus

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

  var body: some View {
    ScrollView {
      VStack(spacing: 8) {
        startWorkoutButton

        ForEach(0..<3, id: \.self) { index in
          if index < watchStore.routines.count {
            filledSlot(watchStore.routines[index])
          } else {
            emptySlot(number: index + 1)
          }
        }

        if watchStore.routines.isEmpty {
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
    .onAppear { syncStatus = WatchSyncService.shared.lastSyncStatus }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetSyncStatusChanged)) { note in
      if let status = note.object as? String { syncStatus = status }
    }
  }

  private var startWorkoutButton: some View {
    Button {
      if let next = nextRoutine { onStart(next) }
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Image(systemName: "dumbbell.fill")
          .font(.caption.bold())
        Text("START")
          .font(.headline.bold())
        Text(hasAnyRoutine
             ? "UP NEXT: \(nextRoutine?.name.uppercased() ?? "—")"
             : "ADD ON iPHONE")
          .font(.caption2.bold())
          .opacity(0.85)
          .lineLimit(1)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background(hasAnyRoutine ? Color.brand : Color.brand.opacity(0.35))
      .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .disabled(!hasAnyRoutine)
  }

  private func filledSlot(_ routine: WorkoutRoutine) -> some View {
    Button { onStart(routine) } label: {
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

struct WatchRoutineCard: View {
  let routine: WorkoutRoutine
  var onStart: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(routine.name).font(.headline)

      if let date = routine.lastSessionDate {
        Text(formatted(date)).font(.caption2).foregroundStyle(.secondary)
      }

      Button(action: onStart) {
        Label("Start", systemImage: "play.fill")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .tint(.brand)
    }
    .padding(10)
    .frame(maxWidth: .infinity)
    .background(Color(white: 0.15))
    .clipShape(.rect(cornerRadius: 12))
  }

  private func formatted(_ date: Date) -> String {
    let df = DateFormatter()
    df.dateFormat = "dd/MM EEE"
    return df.string(from: date)
  }
}

