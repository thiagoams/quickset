import SwiftUI
import WatchKit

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
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var isStarted: Bool
  @State private var completedSets: [UUID: Int] = [:]
  @State private var restTimer = RestTimerManager()
  @State private var activeExerciseId: UUID?
  @State private var sessionStartedAt: Date?
  @State private var elapsed: TimeInterval = 0
  @State private var elapsedTimer: Timer?
  @Environment(\.scenePhase) private var scenePhase
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var lastAppliedCountsSentAt = Date.distantPast
  @State private var restSheetExercise: ExerciseTemplate?
  @State private var showFreeRest = false
  @State private var showStartWorkoutAlert = false
  @State private var pendingRestExercise: ExerciseTemplate?
  @State private var isCelebrating = false
  @State private var finishStats: WorkoutFinishStats?
  @State private var startSpeechToken = 0
  @State private var speechText = CharacterSpeechLine.start
  @State private var didAnnounceStart = false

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
    ScrollViewReader { proxy in
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if isStarted, characterEnabled {
          CharacterProgressCard(
            name: characterName,
            progress: CharacterProgress(
              completedSets: sessionCompletedSets,
              totalSets: sessionTargetSets
            ),
            heartRate: hkManager.heartRate,
            zone: hkManager.heartRateZone,
            style: .watch,
            elapsed: elapsed,
            activeCalories: hkManager.activeCalories,
            restStartedAt: restTimer.isActive ? restTimer.startedAt : nil,
            startSpeechToken: startSpeechToken,
            speechText: speechText
          )
          .padding(.bottom, 10)
          .transition(.push(from: .top))
        }

        if !allSetsComplete {
          sessionControlButton
            .padding(.bottom, isStarted ? 10 : 12)
        }

        if isStarted, !characterEnabled {
          sessionStats
            .padding(.bottom, 16)
        }

        ForEach(routine.exercises.supersetRows, id: \.first!.id) { row in
          sectionDivider

          if row.count == 2 {
            supersetGroup(row[0], row[1])
          } else {
            exerciseCard(row[0])
          }
        }

        if allSetsComplete, !isCelebrating {
          FinishItButton(action: celebrateCompletion)
            .padding(.top, 12)
            .id("finish-it")
        }
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .animation(.spring(response: 0.58, dampingFraction: 0.76), value: isStarted)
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
        completedSets: $completedSets,
        isActiveExercise: activeExerciseId == exercise.id,
        restTimer: restTimer,
        sessionCompletedSets: sessionCompletedSets,
        sessionTargetSets: sessionTargetSets,
        speechToken: startSpeechToken,
        speechText: speechText,
        onRest: { startRest(exercise: exercise) },
        onSkip: {
          restTimer.skip()
          pushLocalSession()
        },
        onGoLift: {
          restTimer.reset()
          activeExerciseId = nil
          pushLocalSession()
          // Superset: rest ran after the second half of the round — swing back to the partner.
          if let partner = routine.supersetPartner(of: exercise),
            (completedSets[partner.id] ?? 0) < partner.targetSets
          {
            restSheetExercise = partner
          } else if (completedSets[exercise.id] ?? 0) >= exercise.targetSets {
            restSheetExercise = nil
          }
        },
        onUncompleteSet: { index in
          uncompleteSet(exercise: exercise, at: index)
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
      if isStarted {
        beginTrackingClock()
        speakStart()
      }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: initiallyStarted) { _, started in
      guard started, !isStarted else { return }
      isStarted = true
      beginTrackingClock()
      speakStart()
    }
    .onChange(of: firstIncompleteExerciseId) { oldId, newId in
      guard isStarted, let newId, oldId != nil else { return }
      withAnimation(.easeInOut(duration: 0.35)) {
        proxy.scrollTo(newId, anchor: .center)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        if isStarted { refreshElapsed() }
        restTimer.checkOnForeground()
      }
    }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { pushLocalSession() }
    }
    .onChange(of: hkManager.heartRate) { _, _ in
      // Keep iPhone rest sheet zone-colored while Watch owns the optical HR.
      if isStarted, restTimer.isActive { pushLocalSession() }
    }
    .onChange(of: allSetsComplete) { _, done in
      if done {
        clearRestForCompletion()
        withAnimation(.easeInOut(duration: 0.35)) {
          proxy.scrollTo("finish-it", anchor: .bottom)
        }
      }
    }
    .overlay {
      if isCelebrating, let finishStats {
        WorkoutFinishCelebrationView(stats: finishStats, onDone: onComplete)
          .ignoresSafeArea()
      }
    }
    .toolbar(isCelebrating ? .hidden : .visible, for: .navigationBar)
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
  }

  // MARK: - Session controls

  private var sessionControlButton: some View {
    Button(action: isStarted ? endSession : beginSession) {
      HStack(spacing: 4) {
        if isStarted {
          Image(systemName: "xmark")
            .font(.system(size: 11, weight: .black))
          Text("END")
        } else {
          Text("START")
          Image(systemName: "chevron.forward.2")
            .font(.system(size: 11, weight: .black))
        }
      }
      .font(.system(size: 15, weight: .black))
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
      .background(isStarted ? Color.red : Color.routineGreen)
      .overlay(alignment: .bottom) {
        Color.black.opacity(0.25)
          .frame(height: 5)
      }
      .clipShape(RoundedRectangle(cornerRadius: 12))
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
    playStartHaptic()
    withAnimation(.spring(response: 0.58, dampingFraction: 0.76)) {
      isStarted = true
    }
    sessionStartedAt = Date()
    elapsed = 0
    speakStart()
    onBegin()
    beginTrackingClock()
  }

  private func speakStart() {
    guard characterEnabled, !didAnnounceStart else { return }
    didAnnounceStart = true
    speechText = CharacterSpeechLine.start
    Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(180))
      startSpeechToken += 1
    }
  }

  private func playStartHaptic() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    WKInterfaceDevice.current().play(.success)
  }

  private func requestRest(for exercise: ExerciseTemplate) {
    if isStarted {
      // Set navigation first — startRest may redirect it to the superset partner.
      restSheetExercise = exercise
      startRest(exercise: exercise)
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
      restSheetExercise = exercise
      startRest(exercise: exercise)
    }
  }

  private func endSession() {
    guard isStarted else { return }
    elapsedTimer?.invalidate()
    elapsedTimer = nil
    sessionStartedAt = nil
    restTimer.reset()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
    didAnnounceStart = false
    withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
      isStarted = false
    }
    onEnd()
  }

  private func beginTrackingClock() {
    let start = sessionStartedAt
      ?? hkManager.workoutStartDate
      ?? Date()
    sessionStartedAt = start
    elapsed = max(0, Date().timeIntervalSince(start))
    elapsedTimer?.invalidate()
    let timer = Timer(timeInterval: 1, repeats: true) { _ in
      elapsed = max(0, Date().timeIntervalSince(start))
    }
    RunLoop.main.add(timer, forMode: .common)
    elapsedTimer = timer
    pushLocalSession()
  }

  private func refreshElapsed() {
    let start = sessionStartedAt ?? hkManager.workoutStartDate
    guard let start else { return }
    sessionStartedAt = start
    elapsed = max(0, Date().timeIntervalSince(start))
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

  private var firstIncompleteExerciseId: UUID? {
    routine.exercises.first { (completedSets[$0.id] ?? 0) < $0.targetSets }?.id
  }

  private func clearRestForCompletion() {
    restTimer.reset()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
  }

  private func celebrateCompletion() {
    guard allSetsComplete, !isCelebrating else { return }
    finishStats = WorkoutFinishStats(
      duration: elapsed,
      activeCalories: hkManager.activeCalories,
      averageHeartRate: hkManager.heartRate
    )
    isCelebrating = true
  }

  private var sectionDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.15))
      .frame(height: 1)
  }

  private func exerciseCard(_ exercise: ExerciseTemplate) -> some View {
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
    .id(exercise.id)
  }

  private func supersetGroup(_ first: ExerciseTemplate, _ second: ExerciseTemplate) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 4) {
        Image(systemName: "link")
          .font(.system(size: 10, weight: .black))
        Text("SUPERSET")
          .font(.system(size: 11, weight: .bold))
          .tracking(1)
      }
      .foregroundStyle(Color.brand)
      .padding(.top, 10)

      exerciseCard(first)

      Rectangle()
        .fill(Color.brand.opacity(0.35))
        .frame(height: 1)

      exerciseCard(second)
    }
    .padding(.horizontal, 8)
    .background(
      Color.brand.opacity(0.08),
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .strokeBorder(Color.brand.opacity(0.45), lineWidth: 1)
    )
    .padding(.vertical, 6)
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
      restGeneration: restGeneration,
      heartRate: hkManager.heartRate
    )
  }

  private func pushLocalSession() {
    guard isStarted, !isApplyingRemote else { return }
    let payload = makeSessionPayload()
    if let sentAt = payload.sentAt {
      lastAppliedCountsSentAt = max(lastAppliedCountsSentAt, sentAt)
    }
    WatchSyncService.shared.pushSession(payload)
  }

  private func startRest(exercise: ExerciseTemplate) {
    guard isStarted, !isApplyingRemote else { return }
    let already = completedSets[exercise.id] ?? 0
    if already < exercise.targetSets {
      completedSets[exercise.id] = already + 1
      if characterEnabled {
        speechText = CharacterSpeechLine.logSet
        startSpeechToken += 1
      }
    }
    if allSetsComplete {
      clearRestForCompletion()
      pushLocalSession()
      return
    }
    // Superset: first half of the round goes straight to the partner — no rest yet.
    if let partner = routine.supersetPartner(of: exercise),
      (completedSets[partner.id] ?? 0) < partner.targetSets,
      (completedSets[exercise.id] ?? 0) > (completedSets[partner.id] ?? 0)
    {
      restTimer.reset()
      activeExerciseId = nil
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      if hapticsOn { WKInterfaceDevice.current().play(.directionUp) }
      if restSheetExercise != nil {
        restSheetExercise = partner
      }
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

  /// Undo a completed set square (and any after it). Cancels rest if this exercise was resting.
  private func uncompleteSet(exercise: ExerciseTemplate, at index: Int) {
    guard isStarted, !isApplyingRemote else { return }
    let current = completedSets[exercise.id] ?? 0
    guard index < current else { return }
    completedSets[exercise.id] = index

    if activeExerciseId == exercise.id, restTimer.isActive || restTimer.isFinished {
      restTimer.reset()
      activeExerciseId = nil
    }
    pushLocalSession()
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    if sentAt >= lastAppliedCountsSentAt {
      lastAppliedCountsSentAt = sentAt
      for (id, n) in p.completedByExercise {
        completedSets[id] = max(0, n)
      }
    } else {
      for (id, n) in p.completedByExercise {
        completedSets[id] = max(completedSets[id] ?? 0, n)
      }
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
        .id(completedSets)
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

      if allDone {
        HStack(alignment: .center, spacing: 6) {
          Image(systemName: "checkmark")
          Text("Completed")
        }
        .font(.qsNumber(17))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.brand)
        .overlay(alignment: .bottom) {
          Color.black.opacity(0.25)
            .frame(height: 5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
      } else if isActiveRest {
        Button("Skip") { onSkip() }
          .buttonStyle(.bordered)
          .font(.body.bold())
      } else {
        Button(action: onRest) {
          HStack(alignment: .center, spacing: 6) {
            Image(systemName: "dumbbell.fill")
            Text("Log Set")
          }
          .font(.qsNumber(17))
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .background(Color.brand.opacity(canRest ? 1 : 0.35))
          .overlay(alignment: .bottom) {
            Color.black.opacity(0.25)
              .frame(height: 5)
          }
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
