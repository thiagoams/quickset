import SwiftUI

struct WatchSessionView: View {
  let routine: WorkoutRoutine
  var onFinish: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var completedSets: [UUID: Int] = [:]
  @State private var restTimer = RestTimerManager()
  @State private var activeExerciseId: UUID?
  @State private var elapsed: TimeInterval = 0
  @State private var elapsedTimer: Timer?
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ScrollView {
      VStack(spacing: 8) {
        sessionHeader

        ForEach(routine.exercises) { exercise in
          WatchExerciseCard(
            exercise: exercise,
            completedSets: completedSets[exercise.id] ?? 0,
            isActiveRest: restTimer.isActive && activeExerciseId == exercise.id,
            timeDisplay: timeDisplay(for: exercise),
            onRest: { startRest(exercise: exercise) },
            onSkip: { restTimer.skip() }
          )
        }

        Button("End Session") { onFinish() }
          .buttonStyle(.bordered)
          .foregroundStyle(.red)
          .font(.caption)
          .padding(.top, 4)
      }
      .padding(.horizontal, 6)
      .frame(maxWidth: .infinity)
    }
    .navigationBarBackButtonHidden(true)
    .onAppear {
      elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in elapsed += 1 }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { restTimer.checkOnForeground() }
    }
  }

  private var sessionHeader: some View {
    HStack(spacing: 4) {
      VStack(alignment: .leading, spacing: 1) {
        Text("This session").font(.system(size: 9)).foregroundStyle(.secondary)
        Text(formattedElapsed).font(.system(size: 11, weight: .medium))
      }
      Spacer(minLength: 4)
      if let cal = hkManager.activeCalories {
        Label("\(Int(cal))", systemImage: "flame.fill")
          .font(.system(size: 9)).foregroundStyle(.orange)
      }
      if let bpm = hkManager.heartRate {
        Label("\(Int(bpm))", systemImage: "heart.fill")
          .font(.system(size: 9)).foregroundStyle(.red)
      }
      Button("", systemImage: "xmark") { onFinish() }
        .font(.system(size: 10)).foregroundStyle(.secondary)
        .accessibilityLabel("End session")
    }
    .padding(.horizontal, 4).padding(.vertical, 4)
  }

  private func timeDisplay(for exercise: ExerciseTemplate) -> String? {
    guard activeExerciseId == exercise.id else { return nil }
    if restTimer.isActive { return restTimer.watchFormattedTime }
    if restTimer.isFinished { return "00" }
    return nil
  }

  private func startRest(exercise: ExerciseTemplate) {
    completedSets[exercise.id] = (completedSets[exercise.id] ?? 0) + 1
    activeExerciseId = exercise.id
    restTimer.start(duration: TimeInterval(exercise.restSeconds))
  }

  private var formattedElapsed: String {
    let m = Int(elapsed) / 60
    let s = Int(elapsed) % 60
    return String(format: "%d:%02d elapsed", m, s)
  }
}

struct WatchExerciseCard: View {
  let exercise: ExerciseTemplate
  let completedSets: Int
  let isActiveRest: Bool
  let timeDisplay: String?
  var onRest: () -> Void
  var onSkip: () -> Void

  var allDone: Bool { completedSets >= exercise.targetSets }

  var body: some View {
    VStack(spacing: 6) {
      Text(exercise.name)
        .font(.headline)
        .lineLimit(2)
        .multilineTextAlignment(.center)

      HStack(spacing: 6) {
        ForEach(0..<exercise.targetSets, id: \.self) { i in
          ZStack {
            Circle()
              .fill(i < completedSets ? Color.blue : Color(white: 0.3))
              .frame(width: 24, height: 24)
            Text("\(i + 1)")
              .font(.system(size: 10)).bold()
              .foregroundStyle(i < completedSets ? .white : .secondary)
          }
        }
      }

      if let time = timeDisplay {
        Text(time)
          .font(.system(size: 44, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.white)
          .contentTransition(.numericText(countsDown: true))
          .animation(.linear(duration: 0.1), value: time)
      }

      if isActiveRest {
        Button("Skip") { onSkip() }
          .buttonStyle(.bordered)
          .font(.caption)
      } else if allDone {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(.blue)
          .font(.title3)
      } else {
        Button { onRest() } label: {
          Label("Rest", systemImage: "play.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity)
    .background(timeDisplay != nil ? Color.blue.opacity(0.2) : Color(white: 0.15))
    .clipShape(.rect(cornerRadius: 12))
  }
}
