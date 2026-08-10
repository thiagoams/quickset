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
  @State private var restSheetExercise: ExerciseTemplate?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        titleBlock

        sessionStats
          .padding(.top, 12)
          .padding(.bottom, 16)

        ForEach(routine.exercises) { exercise in
          sectionDivider

          WatchExerciseCard(
            exercise: exercise,
            completedSets: completedSets[exercise.id] ?? 0,
            isActiveRest: restTimer.isActive && activeExerciseId == exercise.id,
            timeDisplay: timeDisplay(for: exercise),
            onOpen: {
              restSheetExercise = exercise
            },
            onRest: {
              startRest(exercise: exercise)
              restSheetExercise = exercise
            },
            onSkip: {
              restTimer.skip()
              activeExerciseId = nil
              pushLocalSession()
            }
          )
        }
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(Color.black)
    .navigationBarBackButtonHidden(true)
    .navigationDestination(item: $restSheetExercise) { exercise in
      WatchRestView(
        exercise: exercise,
        completed: completedSets[exercise.id] ?? 0,
        isActiveExercise: activeExerciseId == exercise.id,
        restTimer: restTimer,
        onRest: { startRest(exercise: exercise) },
        onSkip: {
          // Keeps activeExerciseId so the rest screen lands on the "GO LIFT" state.
          restTimer.skip()
          pushLocalSession()
        },
        onGoLift: {
          restTimer.reset()
          activeExerciseId = nil
          pushLocalSession()
          if (completedSets[exercise.id] ?? 0) >= exercise.targetSets {
            restSheetExercise = nil
          }
        }
      )
    }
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

  // MARK: - Header

  private var titleBlock: some View {
    Text(routine.name.uppercased())
      .font(.system(size: 30, weight: .black))
      .fontWidth(.compressed)
      .foregroundStyle(.white)
      .lineLimit(2)
      .minimumScaleFactor(0.6)
  }

  private var sessionStats: some View {
    HStack(alignment: .center, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text("This session")
          .font(.headline.bold())
          .foregroundStyle(.white)

        Text("\(formattedElapsed) elapsed")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(.white.opacity(0.85))

        HStack(spacing: 2) {
          Image(systemName: "flame.fill")
            .font(.caption.bold())
            .foregroundStyle(.orange)
          Text(calText)
            .font(.body.bold())
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white)
          Text("CAL")
            .font(.caption2.bold())
            .foregroundStyle(.white)
        }
        .lineLimit(1)

        HStack(spacing: 2) {
          Image(systemName: "heart.fill")
            .font(.caption.bold())
            .foregroundStyle(.red)
          Text(bpmText)
            .font(.body.bold())
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white)
          Text("BPM")
            .font(.caption2.bold())
            .foregroundStyle(.white)
        }
        .lineLimit(1)
      }

      Spacer()

      Button {
        onFinish()
      } label: {
        Image(systemName: "xmark")
          .font(.system(.body, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 36, height: 36)
          .background(Color(white: 0.22))
          .clipShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("End session")
    }
  }

  private var sectionDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.15))
      .frame(height: 1)
  }

  // MARK: - Session logic (unchanged)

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
  var onOpen: () -> Void
  var onRest: () -> Void
  var onSkip: () -> Void

  var allDone: Bool { completedSets >= exercise.targetSets }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 8) {
        VStack(alignment: .leading, spacing: 6) {
          Text(exercise.name)
            .font(.headline.bold())
            .foregroundStyle(.white)
            .lineLimit(2)

          HStack(alignment: .top, spacing: 20) {
            metric(label: "REPS", value: "\(exercise.targetReps)")
            metric(label: "KGS", value: kgText)
          }
        }

        Spacer(minLength: 4)

        VStack(spacing: 5) {
          ForEach(0..<exercise.targetSets, id: \.self) { i in
            setSquare(number: i + 1, done: i < completedSets)
          }
        }
      }

      if let time = timeDisplay {
        Text(time)
          .font(.system(size: 44, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
          .contentTransition(.numericText(countsDown: true))
          .animation(.linear(duration: 0.1), value: time)
      }

      if isActiveRest {
        Button("Skip") { onSkip() }
          .buttonStyle(.bordered)
          .font(.body.bold())
      } else {
        Button(action: onRest) {
          Label("Rest \(exercise.restSeconds)s", systemImage: "play.fill")
            .font(.body.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.brand.opacity(allDone ? 0.35 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(allDone)
      }
    }
    .padding(.vertical, 12)
    .contentShape(Rectangle())
    .onTapGesture(perform: onOpen)
  }

  private func metric(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(label)
        .font(.caption2.bold())
        .tracking(1)
        .foregroundStyle(.secondary)
      Text(value)
        .font(.system(size: 26, weight: .medium))
        .foregroundStyle(.white)
        .monospacedDigit()
    }
  }

  private func setSquare(number: Int, done: Bool) -> some View {
    Text("\(number)")
      .font(.caption2.bold())
      .foregroundStyle(done ? .white : .black)
      .frame(width: 18, height: 18)
      .background(done ? Color.brand : .white)
      .clipShape(RoundedRectangle(cornerRadius: 4))
  }

  private var kgText: String {
    exercise.targetWeightKg.truncatingRemainder(dividingBy: 1) == 0
      ? String(Int(exercise.targetWeightKg))
      : String(format: "%.1f", exercise.targetWeightKg)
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
