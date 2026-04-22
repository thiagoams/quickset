import SwiftUI

struct SetEntryView: View {
  @Environment(WorkoutStore.self) private var store
  @Environment(RestTimerManager.self) private var timerManager
  @Binding var path: [AppRoute]

  @State private var reps: Int = 8
  @State private var weightKg: Double = 60.0
  @State private var useKg: Bool = true

  private var displayWeight: Double {
    useKg ? weightKg : weightKg * 2.20462
  }

  private var weightStep: Double { useKg ? 2.5 : 5.0 }

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {

        // Weight row
        HStack(spacing: 6) {
          Button {
            adjustWeight(by: -weightStep)
          } label: {
            Image(systemName: "minus")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .accessibilityLabel("Decrease weight")

          VStack(spacing: 1) {
            Text(formatNumber(displayWeight))
              .font(.title2).bold()
              .monospacedDigit()
            Text(useKg ? "kg" : "lb")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
          .frame(minWidth: 56)

          Button {
            adjustWeight(by: weightStep)
          } label: {
            Image(systemName: "plus")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .accessibilityLabel("Increase weight")
        }

        // Reps row
        HStack(spacing: 6) {
          Button {
            reps = max(1, reps - 1)
          } label: {
            Image(systemName: "minus")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .accessibilityLabel("Decrease reps")

          VStack(spacing: 1) {
            Text("\(reps)")
              .font(.title2).bold()
              .monospacedDigit()
            Text("reps")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
          .frame(minWidth: 56)

          Button {
            reps += 1
          } label: {
            Image(systemName: "plus")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .accessibilityLabel("Increase reps")
        }

        // Unit toggle
        Button {
          useKg.toggle()
        } label: {
          Text(useKg ? "Using kg" : "Using lb")
            .font(.caption)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(useKg ? .orange : .blue)

        // Log button
        Button("Log Set & Start Rest") {
          logAndStartRest()
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
      }
      .padding()
      .frame(maxWidth: .infinity)
    }
    .navigationTitle("Set \(store.setsForCurrentExercise.count + 1)")
    .onAppear { prefill() }
  }

  private func prefill() {
    if let last = store.lastSet {
      reps = last.reps
      weightKg = last.weightKg
    }
  }

  private func adjustWeight(by delta: Double) {
    if useKg {
      weightKg = max(0, weightKg + delta)
    } else {
      let lb = weightKg * 2.20462 + delta
      weightKg = max(0, lb / 2.20462)
    }
  }

  private func formatNumber(_ value: Double) -> String {
    value.truncatingRemainder(dividingBy: 1) == 0
      ? "\(Int(value))"
      : String(format: "%.1f", value)
  }

  private func logAndStartRest() {
    store.logSet(reps: reps, weightKg: weightKg)
    timerManager.start(duration: store.restDuration)
    path = [.restTimer]
  }
}
