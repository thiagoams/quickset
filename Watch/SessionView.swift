import SwiftUI

struct SessionView: View {
  @Environment(WorkoutStore.self) private var store
  @Binding var path: [AppRoute]

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        Text(store.currentExercise.name)
          .font(.headline)
          .foregroundStyle(.secondary)

        if let last = store.lastSet {
          VStack(spacing: 4) {
            Text("Set \(last.setNumber)")
              .font(.caption)
              .foregroundStyle(.secondary)
            Text("\(last.reps) reps · \(formatKg(last.weightKg))")
              .font(.title3)
              .bold()
          }
          .padding(.vertical, 2)

          let count = store.setsForCurrentExercise.count
          Text("\(count) set\(count == 1 ? "" : "s") logged")
            .font(.caption2)
            .foregroundStyle(.tertiary)
        } else {
          Text("No sets yet")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
        }

        Spacer(minLength: 8)

        Button("Log Set") {
          path.append(.setEntry)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)

        if !store.setsForCurrentExercise.isEmpty {
          Button("New Session") {
            store.startNewSession()
          }
          .buttonStyle(.bordered)
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }
      .padding()
      .frame(maxWidth: .infinity)
    }
    .navigationTitle("QuickSet")
  }

  private func formatKg(_ kg: Double) -> String {
    kg.truncatingRemainder(dividingBy: 1) == 0
      ? "\(Int(kg)) kg"
      : String(format: "%.1f kg", kg)
  }
}
