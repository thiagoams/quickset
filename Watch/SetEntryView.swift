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
  @State private var isApplyingRemote = false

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
            onSkip: {
              restTimer.skip()
              activeExerciseId = nil
              pushLocalSession()
            }
          )
        }

        Button("End Session") { onFinish() }
          .buttonStyle(.bordered)
          .foregroundStyle(.red)
          .font(.body .bold())
          .padding(.top, 8)
      }
      .padding(.horizontal, 4)
      .frame(maxWidth: .infinity)
    }
    .navigationBarBackButtonHidden(true)
    .onAppear {
      WatchSyncService.shared.activate()
      elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in elapsed += 1 }
      pushLocalSession()
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { restTimer.checkOnForeground() }
    }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { pushLocalSession() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      guard let p = note.object as? SessionSyncPayload else { return }
      applyRemote(p)
    }
  }

  private func makeSessionPayload() -> SessionSyncPayload {
    var counts = completedSets
    for ex in routine.exercises {
      counts[ex.id] = counts[ex.id] ?? 0
    }
    let restRem = restTimer.restRemainingForSync
    let restEx = restTimer.isActive ? activeExerciseId : nil
    return SessionSyncPayload(
      routineId: routine.id,
      completedByExercise: counts,
      restRemaining: restRem,
      restExerciseId: restEx
    )
  }

  private func pushLocalSession() {
    guard !isApplyingRemote else { return }
    WatchSyncService.shared.pushSession(makeSessionPayload())
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    isApplyingRemote = true
    defer { isApplyingRemote = false }
    for (id, n) in p.completedByExercise {
      completedSets[id] = max(completedSets[id] ?? 0, n)
    }
    if let rem = p.restRemaining, let exId = p.restExerciseId, rem > 0 {
      activeExerciseId = exId
      restTimer.start(duration: min(max(rem, 0), 3600))
    } else {
        restTimer.reset()
      activeExerciseId = nil
    }
  }

    private var sessionHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    // 🕐 elapsed
                    Label(formattedElapsed, systemImage: "timer")
                        .font(.body)
                        .fontDesign(.rounded)
                        .fontWeight(.black)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    
                    // 🔥 CAL — sempre aparece
                    Label("\(calText) CAL", systemImage: "flame.fill")
                        .font(.body)
                        .fontDesign(.rounded)
                        .fontWeight(.black)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    
                    // ❤️ BPM — sempre aparece
                    Label("\(bpmText) BPM", systemImage: "heart.fill")
                        .font(.body)
                        .fontDesign(.rounded)
                        .fontWeight(.black)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                
                Spacer()
                
                // Botão xmark
                VStack {
                    Button {
                        onFinish()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color(white: 0.25))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("End session")
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

  private func timeDisplay(for exercise: ExerciseTemplate) -> String? {
    guard activeExerciseId == exercise.id else { return nil }
    if restTimer.isActive { return restTimer.watchFormattedTime }
    if restTimer.isFinished { return "00" }
    return nil
  }

  private func startRest(exercise: ExerciseTemplate) {
    guard !isApplyingRemote else { return }
    completedSets[exercise.id] = (completedSets[exercise.id] ?? 0) + 1
    activeExerciseId = exercise.id
    let rest = min(max(exercise.restSeconds, 0), 3600)
    restTimer.start(duration: TimeInterval(rest))
    pushLocalSession()
  }

  private var formattedElapsed: String {
    let (m, s) = elapsed.safeElapsedComponents
    return String(format: "%d:%02d", m, s)
  }
    
    private var calText: String {
        hkManager.activeCalories?.safeDisplayInt(cap: 9_999).map(String.init) ?? "--"
    }

    private var bpmText: String {
        hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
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

#Preview {
    let benchPress = ExerciseTemplate(
        id: UUID(),
        name: "Bench Press",
        targetSets: 4,
        targetReps: 8,
        targetWeightKg: 60,
        restSeconds: 90
    )
    
    let squat = ExerciseTemplate(
        id: UUID(),
        name: "Squat",
        targetSets: 5,
        targetReps: 5,
        targetWeightKg: 80,
        restSeconds: 120
    )
    
    let routine = WorkoutRoutine(
        id: UUID(),
        name: "Push Day",
        exercises: [benchPress, squat],
        lastSessionDate: nil
    )
    
    return NavigationStack {
        WatchSessionView(routine: routine, onFinish: {})
    }
    .environmentObject(HealthKitManager())
}
