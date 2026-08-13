import SwiftUI

struct WatchSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  var onBegin: () -> Void
  /// Stops the live session but keeps this routine screen open (idle again).
  var onEnd: () -> Void
  /// Leaves the routine screen (back to home).
  var onFinish: () -> Void
  /// All sets done — save/end and go home after the U ROCK burst.
  var onComplete: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @State private var isStarted: Bool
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
  @State private var showFreeRest = false
  @State private var showStartWorkoutAlert = false
  @State private var pendingRestExercise: ExerciseTemplate?
  @State private var isCelebrating = false

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    onBegin: @escaping () -> Void,
    onEnd: @escaping () -> Void,
    onFinish: @escaping () -> Void,
    onComplete: @escaping () -> Void
  ) {
    self.routine = routine
    self.initiallyStarted = initiallyStarted
    self.onBegin = onBegin
    self.onEnd = onEnd
    self.onFinish = onFinish
    self.onComplete = onComplete
    _isStarted = State(initialValue: initiallyStarted)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if !allSetsComplete {
          sessionControlButton
            .padding(.bottom, isStarted ? 10 : 12)
        }

        if isStarted {
          CharacterProgressCard(
            name: characterName,
            progress: CharacterProgress(
              completedSets: sessionCompletedSets,
              totalSets: sessionTargetSets
            ),
            heartRate: hkManager.heartRate,
            zone: hkManager.heartRateZone,
            style: .watch,
            restStartedAt: restTimer.isActive ? restTimer.startedAt : nil
          )
          .padding(.bottom, 12)

          sessionStats
            .padding(.bottom, 16)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }

        ForEach(routine.exercises) { exercise in
          sectionDivider

          WatchExerciseCard(
            exercise: exercise,
            completedSets: completedSets[exercise.id] ?? 0,
            isActiveRest: restTimer.isActive && activeExerciseId == exercise.id,
            timeDisplay: timeDisplay(for: exercise),
            onOpen: {
              guard isStarted else { return }
              restSheetExercise = exercise
            },
            onRest: { requestRest(for: exercise) },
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
      .animation(.easeInOut(duration: 0.25), value: isStarted)
    }
    .background(Color.black)
    .navigationTitle(routine.name)
    .qsLargeTitle()
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button(action: onFinish) {
          Image(systemName: "chevron.left")
        }
        .accessibilityLabel("Back")
      }
    }
    .navigationDestination(item: $restSheetExercise) { exercise in
      WatchRestView(
        exercise: exercise,
        completed: completedSets[exercise.id] ?? 0,
        isActiveExercise: activeExerciseId == exercise.id,
        restTimer: restTimer,
        sessionCompletedSets: sessionCompletedSets,
        sessionTargetSets: sessionTargetSets,
        onRest: { startRest(exercise: exercise) },
        onSkip: {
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
    .navigationDestination(isPresented: $showFreeRest) {
      WatchFreeRestView(
        restTimer: restTimer,
        sessionCompletedSets: sessionCompletedSets,
        sessionTargetSets: sessionTargetSets,
        onSkip: {
          restTimer.skip()
          pushLocalSession()
        },
        onDone: {
          restTimer.reset()
          showFreeRest = false
          pushLocalSession()
        }
      )
    }
    .onAppear {
      WatchSyncService.shared.activate()
      if isStarted { beginTrackingClock() }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: initiallyStarted) { _, started in
      guard started, !isStarted else { return }
      isStarted = true
      beginTrackingClock()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { restTimer.checkOnForeground() }
    }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { pushLocalSession() }
    }
    .onChange(of: allSetsComplete) { _, done in
      if done { clearRestForCompletion() }
    }
    .overlay {
      if isCelebrating {
        WorkoutCelebrationOverlay(compact: true)
          .ignoresSafeArea()
      }
    }
    .safeAreaInset(edge: .bottom) {
      if allSetsComplete, !isCelebrating {
        URockButton(compact: true, action: celebrateCompletion)
          .padding(.horizontal, 4)
          .padding(.vertical, 4)
          .background(Color.black)
      }
    }
    .allowsHitTesting(!isCelebrating)
    .alert("Start workout?", isPresented: $showStartWorkoutAlert) {
      Button("Start") { confirmStartAndRest() }
      Button("Cancel", role: .cancel) { pendingRestExercise = nil }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      guard isStarted else { return }
      guard let p = note.object as? SessionSyncPayload else { return }
      applyRemote(p)
    }
  }

  // MARK: - Session controls

  private var sessionControlButton: some View {
    Button(action: isStarted ? endSession : beginSession) {
      Text(isStarted ? "END" : "START WORKOUT")
        .font(.system(size: 15, weight: .black))
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(isStarted ? Color.red : Color.routineGreen)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
  }

  private var sessionStats: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("This session")
        .font(.headline.bold())
        .foregroundStyle(.white)

      Text("\(formattedElapsed) elapsed")
        .font(.qsNumber(13))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.85))

      HStack(spacing: 2) {
        Image(systemName: "flame.fill")
          .font(.caption.bold())
          .foregroundStyle(.orange)
        Text(calText)
          .font(.qsNumber(17))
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
          .font(.qsNumber(17))
          .monospacedDigit()
          .foregroundStyle(.white)
        Text("BPM")
          .font(.caption2.bold())
          .foregroundStyle(.white)
      }
      .lineLimit(1)
    }
  }

  private func beginSession() {
    guard !isStarted else { return }
    isStarted = true
    elapsed = 0
    onBegin()
    beginTrackingClock()
  }

  private func requestRest(for exercise: ExerciseTemplate) {
    if isStarted {
      startRest(exercise: exercise)
      restSheetExercise = exercise
    } else {
      pendingRestExercise = exercise
      showStartWorkoutAlert = true
    }
  }

  private func confirmStartAndRest() {
    let exercise = pendingRestExercise
    pendingRestExercise = nil
    beginSession()
    if let exercise {
      startRest(exercise: exercise)
      restSheetExercise = exercise
    }
  }

  private func endSession() {
    guard isStarted else { return }
    elapsedTimer?.invalidate()
    elapsedTimer = nil
    restTimer.reset()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
    isStarted = false
    onEnd()
  }

  private func beginTrackingClock() {
    elapsedTimer?.invalidate()
    elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in elapsed += 1 }
    pushLocalSession()
  }

  private var sessionCompletedSets: Int {
    routine.exercises.reduce(0) { $0 + (completedSets[$1.id] ?? 0) }
  }

  private var sessionTargetSets: Int {
    routine.exercises.reduce(0) { $0 + $1.targetSets }
  }

  private var allSetsComplete: Bool {
    isStarted && sessionTargetSets > 0 && sessionCompletedSets >= sessionTargetSets
  }

  private func clearRestForCompletion() {
    restTimer.reset()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
  }

  private func celebrateCompletion() {
    guard allSetsComplete, !isCelebrating else { return }
    isCelebrating = true
    WorkoutCelebration.playFeedback()
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(WorkoutCelebration.overlayDuration))
      onComplete()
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
    guard isStarted, !isApplyingRemote else { return }
    WatchSyncService.shared.pushSession(makeSessionPayload())
  }

  private func startRest(exercise: ExerciseTemplate) {
    guard isStarted, !isApplyingRemote else { return }
    completedSets[exercise.id] = (completedSets[exercise.id] ?? 0) + 1
    if allSetsComplete {
      clearRestForCompletion()
      pushLocalSession()
      return
    }
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    activeExerciseId = exercise.id
    let rest = min(max(exercise.restSeconds, 1), 3600)
    restTimer.start(duration: TimeInterval(rest))
    pushLocalSession()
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
    if let rem = p.restRemaining, rem >= 1 {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      restTimer.start(duration: min(max(rem, 1), 3600))

      if let exId = p.restExerciseId {
        // Exercise-bound rest from the other device.
        activeExerciseId = exId
        showFreeRest = false
        if let ex = routine.exercises.first(where: { $0.id == exId }) {
          restSheetExercise = ex
        }
      } else {
        // No exercise id — loose rest (home REST tile, or a payload without a bound set).
        activeExerciseId = nil
        restSheetExercise = nil
        showFreeRest = true
      }
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
      restTimer.reset()
      activeExerciseId = nil
      showFreeRest = false
    }
  }

  private func timeDisplay(for exercise: ExerciseTemplate) -> String? {
    guard activeExerciseId == exercise.id else { return nil }
    if restTimer.isActive { return restTimer.watchFormattedTime }
    if restTimer.isFinished { return "00" }
    return nil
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
  private var canRest: Bool { !isActiveRest && !allDone }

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
          .font(.qsNumber(44))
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
      } else if allDone {
        HStack(spacing: 6) {
          Image(systemName: "checkmark")
          Text("Completed")
            .font(.qsNumber(17))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.brand)
        .clipShape(RoundedRectangle(cornerRadius: 10))
      } else {
        Button(action: onRest) {
          HStack(spacing: 6) {
            Image(systemName: "play.fill")
            Text("Rest \(exercise.restSeconds)s")
              .font(.qsNumber(17))
          }
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .background(Color.brand.opacity(canRest ? 1 : 0.35))
          .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!canRest)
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
        .font(.qsNumber(26))
        .foregroundStyle(.white)
        .monospacedDigit()
    }
  }

  private func setSquare(number: Int, done: Bool) -> some View {
    Text("\(number)")
      .font(.qsNumber(11))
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
        WatchSessionView(
            routine: routine,
            initiallyStarted: false,
            onBegin: {},
            onEnd: {},
            onFinish: {},
            onComplete: {}
        )
    }
    .environmentObject(HealthKitManager())
}
