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
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0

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
      restExerciseId: restEx,
      sentAt: Date(),
      restGeneration: restGeneration
    )
  }

  private func pushLocalSession() {
    guard !isApplyingRemote else { return }
    WatchSyncService.shared.pushSession(makeSessionPayload())
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    for (id, n) in p.completedByExercise {
      completedSets[id] = max(completedSets[id] ?? 0, n)
    }
    if let rem = p.restRemaining, let exId = p.restExerciseId, rem >= 1 {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      activeExerciseId = exId
      restTimer.start(duration: min(max(rem, 1), 3600))
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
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
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    activeExerciseId = exercise.id
    let rest = min(max(exercise.restSeconds, 1), 3600)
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
    VStack(spacing: 12) {
      Text(exercise.name)
        .font(.title3)
        .fontWeight(.bold)
        .foregroundStyle(.white)
        .fontDesign(.rounded)
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .foregroundStyle(allDone ? .white : .brand)

      HStack(spacing: 6) {
        ForEach(0..<exercise.targetSets, id: \.self) { i in
          ZStack {
            Circle()
                  .fill(setCircleColor(index: i))           // ← usa o helper
              .frame(width: 32, height: 32)
            Text("\(i + 1)")
              .font(.title3)
              .fontWeight(.black)
              .fontDesign(.rounded)
              .foregroundStyle(setTextColor(index: i))  // ← usa o helper
          }
        }
      }

      if let time = timeDisplay {
        Text(time)
          .font(.system(size: 48, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.white)
          .contentTransition(.numericText(countsDown: true))
          .animation(.linear(duration: 0.1), value: time)
      }

      if isActiveRest {
        Button("Skip") { onSkip() }
          .buttonStyle(.bordered)
          .font(.body)
          .fontWeight(.medium)
      } else if allDone {
        Image(systemName: "checkmark.circle.fill")
              .foregroundStyle(.white)
              .font(.title)
      } else {
        Button { onRest() } label: {
          Label("Rest", systemImage: "play.fill")
                .font(.body)
                .fontWeight(.medium)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.brand)
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity)
    .background(cardBackground)
    .clipShape(.rect(cornerRadius: 12))
  }
    // MARK: - Helpers de estilo

    private var cardBackground: Color {
        if isActiveRest || timeDisplay != nil {
            return Color.brand.opacity(0.5)   // ← rest rolando (mesmo se allDone) ganha prioridade
        } else if allDone {
            return .brand                      // ← só vira azul total quando NÃO tem rest ativo
        } else {
            return Color(white: 0.22)
        }
    }

    private func setCircleColor(index: Int) -> Color {
        if index < completedSets {
            return .white      // ← branco semitransparente sempre que completo
        } else {
            return Color(white: 0.4)          // ← cinza pros não completos
        }
    }

    private func setTextColor(index: Int) -> Color {
        if index < completedSets {
            return .black.opacity(0.7)
        } else {
            return .secondary
        }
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
