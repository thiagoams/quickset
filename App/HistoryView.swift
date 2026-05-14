import SwiftUI

struct HistoryView: View {
  @Environment(WorkoutStore.self) private var store

  var body: some View {
    NavigationStack {
      Group {
        if store.sessions.isEmpty {
          ContentUnavailableView(
            "No sessions yet",
            systemImage: "clock",
            description: Text("Your completed workouts will appear here.")
          )
        } else {
          List {
            ForEach(store.sessions.reversed()) { session in
              SessionRow(session: session)
            }
          }
        }
      }
      .navigationTitle("History")
    }
  }
}

struct SessionRow: View {
  let session: WorkoutSession

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(session.routineName).font(.headline)
        Spacer()
        Text(session.startDate, style: .date).font(.caption).foregroundStyle(.secondary)
      }
      HStack(spacing: 12) {
        Label("\(session.entries.count) sets", systemImage: "dumbbell.fill")
        if let end = session.endDate {
          let dur = end.timeIntervalSince(session.startDate)
          Label(formatDuration(dur), systemImage: "timer")
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)
    }
    .padding(.vertical, 4)
  }

  private func formatDuration(_ t: TimeInterval) -> String {
    let m = Int(t) / 60
    let s = Int(t) % 60
    return m > 0 ? "\(m)m \(s)s" : "\(s)s"
  }
}
