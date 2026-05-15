import SwiftUI

struct WatchHomeView: View {
  @Environment(WatchStore.self) private var watchStore
  var onStart: (WorkoutRoutine) -> Void

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 10) {
          ForEach(watchStore.routines) { routine in
            WatchRoutineCard(routine: routine) { onStart(routine) }
          }
        }
        .padding()
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("QuickSet")
    }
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
      .tint(.blue)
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

