import SwiftUI

struct HomeView: View {
  @Environment(WorkoutStore.self) private var store
  var onStart: (WorkoutRoutine) -> Void

  @State private var showAddRoutine = false
  @State private var editingRoutine: WorkoutRoutine?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 12) {
          ForEach(store.routines) { routine in
            RoutineCard(
              routine: routine,
              onStart: { onStart(routine) },
              onEdit: { editingRoutine = routine }
            )
          }
        }
        .padding()
      }
      .background(Color(.systemGroupedBackground))
      .navigationTitle("QuickSet")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("", systemImage: "plus") { showAddRoutine = true }
            .font(.title2)
        }
      }
      .sheet(isPresented: $showAddRoutine) {
        RoutineFormView()
      }
      .sheet(item: $editingRoutine) { routine in
        RoutineFormView(editing: routine)
      }
    }
  }
}

struct RoutineCard: View {
  let routine: WorkoutRoutine
  var onStart: () -> Void
  var onEdit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top) {
        Text(routine.name)
          .font(.title3).bold()
        Spacer()
        Button("", systemImage: "square.and.pencil") { onEdit() }
          .foregroundStyle(.secondary)
      }

      if let date = routine.lastSessionDate {
        Text("Last session: \(formatted(date))")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else {
        Text("No sessions yet")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Button(action: onStart) {
        Label("Start", systemImage: "play.fill")
          .frame(maxWidth: .infinity)
          .padding(.vertical, 2)
      }
      .buttonStyle(.borderedProminent)
      .tint(.brand)
    }
    .padding()
    .background(.background)
    .clipShape(.rect(cornerRadius: 16))
    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
  }

  private func formatted(_ date: Date) -> String {
    let df = DateFormatter()
    df.dateFormat = "dd/MM EEE"
    return df.string(from: date)
  }
}


