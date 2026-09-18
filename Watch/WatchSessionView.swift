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
  @State private var isCelebrating = false
  @State private var finishStats: WorkoutFinishStats?
  @State private var startSpeechToken = 0
  @State private var speechText = CharacterSpeechLine.start
  @State private var didAnnounceStart = false
  @State private var pagerPage = 0
  @State private var confirmEndSession = false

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
    Group {
      if isStarted {
        sessionPager
      } else {
        previewPage
      }
    }
    .background(Color.black)
    .navigationTitle(isStarted ? routine.name : "")
    .navigationBarTitleDisplayMode(.inline)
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
        nextExerciseName: nextExerciseName(after: exercise),
        onRest: { startRest(exercise: exercise) },
        onSkip: {
          restTimer.skip()
          pushLocalSession()
        },
        onGoLift: {
          restTimer.reset()
          activeExerciseId = nil
          pushLocalSession()
          if let partner = routine.supersetPartner(of: exercise),
            (completedSets[partner.id] ?? 0) < partner.targetSets
          {
            restSheetExercise = partner
            if let idx = routine.exercises.firstIndex(where: { $0.id == partner.id }) {
              pagerPage = idx
            }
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
        pagerPage = firstIncompleteIndex
      }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: initiallyStarted) { _, started in
      guard started, !isStarted else { return }
      isStarted = true
      beginTrackingClock()
      speakStart()
      pagerPage = firstIncompleteIndex
    }
    .onChange(of: firstIncompleteExerciseId) { oldId, newId in
      guard isStarted, let newId, oldId != nil,
            let idx = routine.exercises.firstIndex(where: { $0.id == newId }) else { return }
      withAnimation(.easeInOut(duration: 0.35)) {
        pagerPage = idx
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
      if isStarted, restTimer.isActive { pushLocalSession() }
    }
    .onChange(of: allSetsComplete) { _, done in
      if done { clearRestForCompletion() }
    }
    .overlay {
      if isCelebrating, let finishStats {
        WorkoutFinishCelebrationView(stats: finishStats, onDone: onComplete)
          .ignoresSafeArea()
      }
    }
    .toolbar(isCelebrating ? .hidden : .visible, for: .navigationBar)
    .alert("End workout?", isPresented: $confirmEndSession) {
      Button("End", role: .destructive) { endSession() }
      Button("Cancel", role: .cancel) {}
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      guard isStarted else { return }
      guard let p = note.object as? SessionSyncPayload else { return }
      applyRemote(p)
    }
  }

  // MARK: - Preview (not started)

  private var previewPage: some View {
    ScrollView {
      VStack(spacing: 10) {
        Text(routine.name.uppercased())
          .font(.system(size: 24, weight: .black))
          .tracking(-0.5)
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .lineLimit(3)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity)

        QSGlassButton(
          title: "Start Workout",
          systemImage: "play.fill",
          tint: Color.routineGreen,
          ink: .black,
          controlSize: .regular
        ) {
          beginSession()
        }

        CharacterProgressCard(
          name: characterName,
          progress: CharacterProgress(
            completedSets: 0,
            totalSets: max(sessionTargetSets, 1)
          ),
          heartRate: nil,
          zone: nil,
          style: .watch,
          showsLiveStats: false
        )
      }
      .padding(.horizontal, 4)
      .padding(.bottom, 8)
    }
  }

  // MARK: - Live session (vertical pages)

  private var sessionPager: some View {
    TabView(selection: $pagerPage) {
      heroPage
        .tag(-1)

      ForEach(Array(routine.exercises.enumerated()), id: \.element.id) { index, exercise in
        exercisePage(exercise, index: index)
          .tag(index)
      }
    }
    .tabViewStyle(.verticalPage)
  }

  private var heroPage: some View {
    ScrollView {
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
        speechText: speechText,
        onEnd: { confirmEndSession = true },
        showsLiveStats: true
      )
      .padding(.horizontal, 2)
    }
  }

  private func exercisePage(_ exercise: ExerciseTemplate, index: Int) -> some View {
    let done = (completedSets[exercise.id] ?? 0) >= exercise.targetSets
    let resting = restTimer.isActive && activeExerciseId == exercise.id
    let completed = completedSets[exercise.id] ?? 0
    let currentNumber = min(completed + 1, max(exercise.targetSets, 1))
    let phase: SessionSetMark.Phase = {
      if done { return .done }
      if resting { return .active }
      return .upcoming
    }()

    return VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 8) {
        pageDots(current: index)

        VStack(alignment: .leading, spacing: 8) {
          Text(exercise.name)
            .font(.system(size: 17, weight: .black))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .fixedSize(horizontal: false, vertical: true)

          HStack(alignment: .center, spacing: 10) {
            SessionSetMark(phase: phase, number: currentNumber, size: 36)

            exerciseMetric(label: "REPS", value: "\(exercise.targetReps)")
            exerciseMetric(label: "KGS", value: kgText(exercise.targetWeightKg))
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      Spacer(minLength: 4)

      if done, allSetsComplete {
        QSGlassButton(
          title: "FINISH IT",
          systemImage: "checkmark",
          tint: Color.routineGreen,
          ink: .black,
          controlSize: .regular,
          action: celebrateCompletion
        )
      } else if done {
        QSGlassButton(
          title: "DONE!",
          systemImage: "checkmark",
          tint: Color.brand,
          ink: .white,
          controlSize: .regular
        ) {
          if firstIncompleteIndex != index {
            pagerPage = firstIncompleteIndex
          }
        }
      } else {
        QSGlassButton(
          title: "Log Set",
          systemImage: "play.fill",
          tint: .white,
          ink: Color.brand,
          controlSize: .regular
        ) {
          requestRest(for: exercise)
        }
      }
    }
    .padding(.horizontal, 2)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private func pageDots(current: Int) -> some View {
    VStack(spacing: 5) {
      ForEach(routine.exercises.indices, id: \.self) { i in
        Circle()
          .fill(i == current ? Color.white : Color.white.opacity(0.28))
          .frame(width: i == current ? 7 : 5, height: i == current ? 7 : 5)
      }
    }
    .padding(.top, 6)
    .accessibilityHidden(true)
  }

  private func exerciseMetric(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(label)
        .font(.system(size: 10, weight: .bold))
        .tracking(0.8)
        .foregroundStyle(.white.opacity(0.55))
      Text(value)
        .font(.qsNumber(22, weight: .black))
        .foregroundStyle(.white)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var firstIncompleteIndex: Int {
    routine.exercises.firstIndex { (completedSets[$0.id] ?? 0) < $0.targetSets } ?? 0
  }

  private func nextExerciseName(after exercise: ExerciseTemplate) -> String? {
    guard let idx = routine.exercises.firstIndex(where: { $0.id == exercise.id }),
          idx + 1 < routine.exercises.count else { return nil }
    return routine.exercises[idx + 1].name
  }

  private func kgText(_ kg: Double) -> String {
    kg.truncatingRemainder(dividingBy: 1) == 0
      ? String(Int(kg))
      : String(format: "%.1f", kg)
  }

  // MARK: - Session controls

  private func beginSession() {
    guard !isStarted else { return }
    playStartHaptic()
    withAnimation(.spring(response: 0.58, dampingFraction: 0.76)) {
      isStarted = true
    }
    sessionStartedAt = Date()
    elapsed = 0
    pagerPage = firstIncompleteIndex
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
    guard isStarted else { return }
    restSheetExercise = exercise
    startRest(exercise: exercise)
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
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      if hapticsOn { WKInterfaceDevice.current().play(.click) }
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
      if let idx = routine.exercises.firstIndex(where: { $0.id == partner.id }) {
        pagerPage = idx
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
