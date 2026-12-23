import SwiftUI
import WatchKit
import CoreText

struct WatchSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  /// False while the home is on screen. The view stays alive so a resumed
  /// workout keeps its sets, but the pager and GIF are not in the tree.
  var isPresented: Bool = true
  var onBegin: () -> Void
  /// Stops the live session but keeps this routine screen open (idle again).
  var onEnd: (_ completedByExercise: [UUID: Int], _ startedAt: Date?) -> Void
  /// Leaves the routine screen (back to home).
  var onFinish: () -> Void
  /// All sets done — save/end and go home after the U ROCK burst.
  var onComplete: (_ completedByExercise: [UUID: Int], _ startedAt: Date?) -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @AppStorage(AppPreferenceKey.intelligentRestEnabled) private var intelligentRestEnabled = false
  @State private var intelligentRest = IntelligentRestDetector()
  @State private var intelligentRestStatus = IntelligentRestDetector().statusLine
  /// Exercises the current round will log one set for. A superset pair both land
  /// here: one effort covers A and B. Empty once the round is counted.
  @State private var intelligentRoundTargets: [ExerciseTemplate] = []
  /// The rest on screen: recovering, then done until the next effort.
  @State private var intelligentRound: IntelligentRestRound?
  @State private var isStarted: Bool
  @State private var completedSets: [UUID: Int] = [:]
  @State private var restTimer = RestTimerManager()
  @State private var activeExerciseId: UUID?
  @State private var sessionStartedAt: Date?
  @State private var elapsed: TimeInterval = 0
  @State private var elapsedTimer: Timer?
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var lastAppliedCountsSentAt = Date.distantPast
  @State private var restSheetExercise: ExerciseTemplate?
  @State private var showFreeRest = false
  @State private var isCelebrating = false
  @State private var finishStats: WorkoutFinishStats?
  @State private var workoutScene = CharacterArt.randomWorkoutScene()
  @State private var restPose = CharacterArt.rest
  @State private var startSpeechToken = 0
  @State private var speechText = CharacterSpeechLine.start
  @State private var didAnnounceStart = false
  @State private var pagerPage = 0
  /// 0 = character / End above the timer, 1 = the rest timer.
  @State private var restPagerPage = 1
  @State private var confirmEndSession = false

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    isPresented: Bool = true,
    onBegin: @escaping () -> Void,
    onEnd: @escaping (_ completedByExercise: [UUID: Int], _ startedAt: Date?) -> Void,
    onFinish: @escaping () -> Void,
    onComplete: @escaping (_ completedByExercise: [UUID: Int], _ startedAt: Date?) -> Void
  ) {
    self.routine = routine
    self.initiallyStarted = initiallyStarted
    self.isPresented = isPresented
    self.onBegin = onBegin
    self.onEnd = onEnd
    self.onFinish = onFinish
    self.onComplete = onComplete
    _isStarted = State(initialValue: initiallyStarted)
  }

  var body: some View {
    Group {
      if isPresented {
        sessionPages.modifier(
          WatchSessionChrome(
            title: isStarted && intelligentRound == nil ? routine.name : "",
            isStarted: isStarted,
            isCelebrating: isCelebrating,
            barScheme: intelligentRound == nil ? nil : restNavScheme,
            confirmEndSession: $confirmEndSession,
            restSheetExercise: $restSheetExercise,
            showFreeRest: $showFreeRest,
            onBack: onFinish,
            onEnd: endSession,
            restView: { restPage($0) },
            freeRestView: { freeRestPage },
            overlay: { celebrationOverlay },
            life: sessionLife
          )
        )
      } else {
        Color.clear
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetResendWatchSession)) { _ in
      pushLocalSession()
    }
    .onChange(of: isPresented) { _, shown in
      if !shown {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
      }
    }
    .onChange(of: hkManager.heartRateZone) { _, _ in
      ingestIntelligentRest()
    }
    .onChange(of: intelligentRestEnabled) { _, _ in
      resetIntelligentRest()
      pushLocalSession()
    }
  }

  private var sessionLife: WatchSessionLifeInputs {
    WatchSessionLifeInputs(
      isStarted: isStarted,
      initiallyStarted: initiallyStarted,
      firstIncompleteExerciseId: firstIncompleteExerciseId,
      restFinished: restTimer.isFinished,
      heartRate: hkManager.heartRate,
      allSetsComplete: allSetsComplete,
      onAppear: handleAppear,
      onDisappear: {
        // The rest screen is pushed on top of the session, which counts as
        // disappearing. The clock feeds the detector, so it has to outlive that.
        guard restSheetExercise == nil, !showFreeRest else { return }
        elapsedTimer?.invalidate()
      },
      onInitiallyStarted: handleInitiallyStarted,
      onIncompleteChanged: handleIncompleteChanged,
      onForeground: handleForeground,
      onRestFinished: { pushLocalSession() },
      onHeartRate: handleHeartRatePush,
      onAllSetsComplete: { clearRestForCompletion() },
      onRemote: applyRemote
    )
  }

  @ViewBuilder
  private var celebrationOverlay: some View {
    if isCelebrating, let finishStats {
      WorkoutFinishCelebrationView(stats: finishStats, onDone: completeSession)
        .ignoresSafeArea()
    }
  }

  private func handleAppear() {
    WatchSyncService.shared.activate()
    if isStarted {
      beginTrackingClock()
      speakStart()
      pagerPage = firstIncompleteIndex
      pushLocalSession()
    }
  }

  private func handleInitiallyStarted(_ started: Bool) {
    guard started, !isStarted else { return }
    isStarted = true
    beginTrackingClock()
    speakStart()
    pagerPage = firstIncompleteIndex
  }

  private func handleIncompleteChanged(_ oldId: UUID?, _ newId: UUID?) {
    guard isStarted, let newId, oldId != nil,
          let idx = routine.exercises.firstIndex(where: { $0.id == newId }) else { return }
    withAnimation(.easeInOut(duration: 0.35)) {
      pagerPage = idx
    }
  }

  private func handleForeground() {
    if isStarted { refreshElapsed() }
    restTimer.checkOnForeground()
  }

  private func handleHeartRatePush() {
    if restTimer.isActive || intelligentRound?.stage == .recovering {
      pushLocalSession()
    }
    ingestIntelligentRest()
  }

  private var sessionPages: some View {
    Group {
      if isStarted {
        // The recovery screen replaces the pager instead of covering it, so the
        // crown cannot turn pages underneath. ZStack keeps one lifecycle for both.
        ZStack {
          if let intelligentRound, let exercise = roundExercise(intelligentRound) {
            // One page in the same kind of pager: the page dots go away with the others.
            TabView {
              recoveryPage(intelligentRound, exercise: exercise)
                .digitalCrownAccessory(.hidden)
            }
            .tabViewStyle(.verticalPage)
            .scrollIndicators(.hidden)
          } else {
            sessionPager
          }
        }
      } else {
        previewPage
      }
    }
  }

  private func roundExercise(_ round: IntelligentRestRound) -> ExerciseTemplate? {
    routine.exercises.first { $0.id == round.exerciseIds.first }
  }

  private func recoveryPage(_ round: IntelligentRestRound, exercise: ExerciseTemplate) -> some View {
    let completed = completedSets[exercise.id] ?? 0
    let next = routine.exercises.first { (completedSets[$0.id] ?? 0) < $0.targetSets }
    return WatchRecoveryView(
      round: round,
      exercise: exercise,
      completed: completed,
      upNext: completed < exercise.targetSets
        ? "Ready for set \(completed + 1)"
        : "Next: \(next?.name ?? "")",
      onGoNow: skipIntelligentRest,
      onDismiss: dismissIntelligentRound,
      onUncompleteSet: { index in
        uncompleteSet(exercise: exercise, at: index)
        if round.stage == .done { dismissIntelligentRound() }
      }
    )
  }

  private func restPage(_ exercise: ExerciseTemplate) -> some View {
    TabView(selection: $restPagerPage) {
      restSessionPage
        .tag(0)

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
        onGoLift: { finishGoLift(from: exercise) },
        onUncompleteSet: { uncompleteSet(exercise: exercise, at: $0) },
        restPose: restPose
      )
      .tag(1)
    }
    .tabViewStyle(.verticalPage)
    .navigationTitle(exercise.name)
    .navigationBarTitleDisplayMode(.inline)
    .toolbarColorScheme(restNavScheme, for: .navigationBar)
    .tint(restNavInk)
    .modifier(WatchRestRemoteEndPopper(routineId: routine.id))
  }

  private var restZoneColor: Color {
    hkManager.heartRateZone?.restColor ?? .brand
  }

  private var restNavInk: Color {
    hkManager.heartRateZone?.usesDarkForeground == true ? .black : .white
  }

  private var restNavScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  /// Crown / swipe up from the rest timer. Character, HP and stats, End in the name slot.
  private var restSessionPage: some View {
    VStack(spacing: 4) {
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
        showsLiveStats: true,
        showsName: false,
        stageHeight: 78,
        stageBackground: workoutScene,
        restPose: restPose,
        statsInk: restNavInk
      )

      QSGlassButton(
        title: "End",
        systemImage: "xmark",
        tint: .red,
        ink: .white,
        controlSize: .small
      ) {
        confirmEndSession = true
      }
    }
    .padding(.horizontal, 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .containerBackground(restZoneColor, for: .navigation)
  }

  private var freeRestPage: some View {
    WatchFreeRestView(
      restTimer: restTimer,
      sessionCompletedSets: sessionCompletedSets,
      sessionTargetSets: sessionTargetSets,
      stageBackground: workoutScene,
      restPose: restPose,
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
    .modifier(WatchRestRemoteEndPopper(routineId: routine.id))
  }

  private func finishGoLift(from exercise: ExerciseTemplate) {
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
  }

  // MARK: - Preview (not started)

  private var previewPage: some View {
    ScrollView {
      VStack(spacing: 8) {
        Text(routine.name.uppercased())
          .qsFont(26, weight: .black)
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .lineLimit(4)
          .fixedSize(horizontal: false, vertical: true)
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
          showsLiveStats: false,
          stageBackground: workoutScene,
          restPose: restPose
        )
      }
      .padding(.horizontal, 4)
      .frame(maxWidth: .infinity, alignment: .top)
    }
    .scrollIndicators(.automatic)
    .scrollBounceBehavior(.basedOnSize)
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
        showsLiveStats: true,
        stageBackground: workoutScene,
        restPose: restPose
      )
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
    }
  }

  private func exercisePage(_ exercise: ExerciseTemplate, index: Int) -> some View {
    let done = (completedSets[exercise.id] ?? 0) >= exercise.targetSets
    let resting = restTimer.isActive && activeExerciseId == exercise.id
    let completed = completedSets[exercise.id] ?? 0
    let phase: SessionSetMark.Phase = {
      if done { return .done }
      if resting { return .active }
      return .upcoming
    }()
    // While rest is running, keep the set you just logged green — same as the timer.
    // After rest, the square advances to the next one.
    let markNumber = resting
      ? max(completed, 1)
      : min(completed + 1, max(exercise.targetSets, 1))

    return GeometryReader { geo in
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          if resting {
            Button {
              openRestTimer(exercise)
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                exerciseHeader(exercise, width: geo.size.width, phase: phase, number: markNumber)
                Spacer(minLength: 0)
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          } else {
            exerciseHeader(exercise, width: geo.size.width, phase: phase, number: markNumber)
            if intelligentRestEnabled, pagerPage == index {
              Text(intelligentRestStatus)
                .qsFont(11, weight: .bold)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            Spacer(minLength: -8)
          }

          exerciseAction(exercise, index: index, done: done, resting: resting)
        }
        .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .top)
      }
      .contentMargins(.all, 0, for: .scrollContent)
      .scrollBounceBehavior(.basedOnSize)
    }
  }

  private func exerciseHeader(
    _ exercise: ExerciseTemplate,
    width: CGFloat,
    phase: SessionSetMark.Phase,
    number: Int
  ) -> some View {
    let target = exercise.plannedSet(max(number - 1, 0))
    return VStack(alignment: .leading, spacing: 8) {
      WatchExerciseTitle(name: exercise.name, width: width - 20)

      HStack(alignment: .center, spacing: 10) {
        SessionSetMark(phase: phase, number: number, size: 36)

        exerciseMetric(label: "REPS", value: "\(target.reps)")
        exerciseMetric(label: "KGS", value: kgText(target.weightKg))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private func exerciseAction(
    _ exercise: ExerciseTemplate,
    index: Int,
    done: Bool,
    resting: Bool
  ) -> some View {
    if done, allSetsComplete {
      QSGlassButton(
        title: "FINISH IT",
        systemImage: "checkmark",
        tint: Color.routineGreen,
        ink: .black,
        controlSize: .regular,
        action: celebrateCompletion
      )
    } else if resting {
      QSGlassButton(
        title: "\(restTimer.watchFormattedTime)  Skip Rest",
        systemImage: "forward.fill",
        tint: .white,
        ink: .black,
        controlSize: .regular
      ) {
        skipRest(for: exercise)
      }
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

  private func openRestTimer(_ exercise: ExerciseTemplate) {
    restPagerPage = 1
    restSheetExercise = exercise
  }

  private func skipRest(for exercise: ExerciseTemplate) {
    restTimer.skip()
    finishGoLift(from: exercise)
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
        .qsFont(10, weight: .bold)
        .tracking(0.8)
        .foregroundStyle(.white.opacity(0.55))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: true)
      Text(value)
        .qsNumberFont(22, weight: .black)
        .foregroundStyle(.white)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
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
    pushLocalSession()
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
    restPagerPage = 1
    restSheetExercise = exercise
    startRest(exercise: exercise)
  }

  private func endSession() {
    guard isStarted else { return }
    flushIntelligentRound()
    let counts = completedSets
    let startedAt = sessionStartedAt
    elapsedTimer?.invalidate()
    elapsedTimer = nil
    sessionStartedAt = nil
    restTimer.reset()
    resetIntelligentRest()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
    didAnnounceStart = false
    withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
      isStarted = false
    }
    onEnd(counts, startedAt)
  }

  private func completeSession() {
    flushIntelligentRound()
    onComplete(completedSets, sessionStartedAt)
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
      if restTimer.isActive {
        pushLocalSession()
      }
      ingestIntelligentRest()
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
    intelligentRound = nil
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
      heartRate: hkManager.heartRate,
      heartRateZone: hkManager.heartRateZone?.rawValue,
      workoutScene: workoutScene,
      intelligentRest: intelligentRound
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

  private func ingestIntelligentRest() {
    guard intelligentRestEnabled, isStarted, !isApplyingRemote else { return }
    let now = Date()
    var events = intelligentRest.expireRest(at: now)
    // The 1 s clock also lands here. Without a live sensor it would replay the last
    // reading forever and hide the gap from the detector.
    if hkManager.hasHeartRateSample(within: intelligentRest.config.gapTolerance) {
      events += intelligentRest.ingest(
        bpm: hkManager.heartRate,
        zone: hkManager.heartRateZone?.rawValue,
        at: now,
        minimumRest: intelligentRoundTargets.count > 1 ? intelligentRest.config.minRestToCommit : 0
      )
    }
    for event in events {
      switch event {
      case .armed:
        if intelligentRoundTargets.isEmpty {
          intelligentRoundTargets = roundTargets()
        }
        dismissIntelligentRound()
      case .roundEnded:
        beginIntelligentRest()
      case .ready:
        finishIntelligentRest()
      case .roundCommitted:
        // Zone 1 never came, and the next set is already on.
        countIntelligentRound()
        intelligentRoundTargets = roundTargets()
        intelligentRound = nil
        pushLocalSession()
      case .sameRound:
        // A straight into B: no rest between them, same round continues.
        dismissIntelligentRound()
      case .stale:
        break
      }
    }
    intelligentRestStatus = intelligentRest.statusLine
  }

  private var intelligentExercise: ExerciseTemplate? {
    if routine.exercises.indices.contains(pagerPage) {
      let current = routine.exercises[pagerPage]
      if (completedSets[current.id] ?? 0) < current.targetSets {
        return current
      }
    }
    return routine.exercises.first { (completedSets[$0.id] ?? 0) < $0.targetSets }
  }

  /// This round's exercises: the current one, plus its superset partner while the
  /// partner still needs sets.
  private func roundTargets() -> [ExerciseTemplate] {
    guard let exercise = intelligentExercise else { return [] }
    var targets = [exercise]
    if let partner = routine.supersetPartner(of: exercise),
      (completedSets[partner.id] ?? 0) < partner.targetSets
    {
      targets.append(partner)
    }
    return targets
  }

  /// Heart fell off the peak: the effort is over. Follow the heart down; the set
  /// counts when it is back in zone 1.
  private func beginIntelligentRest() {
    guard let exercise = intelligentRoundTargets.first else { return }
    // A countdown left over from an earlier Log Set has nothing to say about this set.
    restTimer.reset()
    activeExerciseId = nil
    restSheetExercise = nil
    showFreeRest = false
    // However this rest ends, here or on the iPhone, the pager comes back on the
    // exercise and not on the stats page.
    if let index = routine.exercises.firstIndex(where: { $0.id == exercise.id }) {
      pagerPage = index
    }
    restPose = CharacterArt.nextRestPose()
    let completed = completedSets[exercise.id] ?? 0
    intelligentRound = IntelligentRestRound(
      exerciseIds: intelligentRoundTargets.map(\.id),
      setNumber: completed + (intelligentRoundTargets.count == 1 ? exercise.setsWithoutRest(from: completed) : 1)
    )
    IntelligentRestAlert.playResting()
    pushLocalSession()
  }

  /// Back in zone 1, or out of patience: count the set and call the lifter back.
  private func finishIntelligentRest() {
    guard countIntelligentRound() else {
      dismissIntelligentRound()
      return
    }
    IntelligentRestAlert.playReady()
    if allSetsComplete {
      clearRestForCompletion()
    } else {
      intelligentRound?.stage = .done
    }
    pushLocalSession()
  }

  /// Go now: count the set without waiting for zone 1.
  private func skipIntelligentRest() {
    intelligentRest.skipRest()
    intelligentRestStatus = intelligentRest.statusLine
    countIntelligentRound()
    intelligentRound = nil
    pushLocalSession()
  }

  private func dismissIntelligentRound() {
    guard intelligentRound != nil else { return }
    intelligentRound = nil
    pushLocalSession()
  }

  /// One set for every exercise the round covered. Safe to call twice: the targets
  /// are spent by the first call.
  @discardableResult
  private func countIntelligentRound() -> Bool {
    let targets = intelligentRoundTargets
    intelligentRoundTargets = []
    guard countSet(for: targets) else { return false }
    if let exercise = targets.first,
       (completedSets[exercise.id] ?? 0) >= exercise.targetSets {
      pagerPage = firstIncompleteIndex
    }
    if characterEnabled {
      speechText = CharacterSpeechLine.nextLogSetLine()
      startSpeechToken += 1
    }
    return true
  }

  /// Adds one set to each exercise that still needs one. False when none did.
  /// Drops done without rest belong to the same effort, so they count along.
  private func countSet(for exercises: [ExerciseTemplate]) -> Bool {
    var counted = false
    for exercise in exercises {
      let done = completedSets[exercise.id] ?? 0
      guard done < exercise.targetSets else { continue }
      completedSets[exercise.id] = done + (exercises.count == 1 ? exercise.setsWithoutRest(from: done) : 1)
      counted = true
    }
    return counted
  }

  /// Log Set was tapped, here or on the iPhone: that effort is already counted, so
  /// whatever the detector had pending is dropped.
  private func standDownIntelligentRest() {
    intelligentRest.noteManualLog(at: Date())
    intelligentRestStatus = intelligentRest.statusLine
    intelligentRoundTargets = []
    intelligentRound = nil
  }

  private func resetIntelligentRest() {
    intelligentRest.reset()
    intelligentRestStatus = intelligentRest.statusLine
    intelligentRoundTargets = []
    intelligentRound = nil
  }

  /// The workout ended mid-round: the effort that just finished still counts.
  private func flushIntelligentRound() {
    guard intelligentRestEnabled else { return }
    countIntelligentRound()
  }

  private func startRest(exercise: ExerciseTemplate) {
    guard isStarted, !isApplyingRemote else { return }
    if intelligentRestEnabled { standDownIntelligentRest() }
    let already = completedSets[exercise.id] ?? 0
    if already < exercise.targetSets {
      completedSets[exercise.id] = already + 1
      if characterEnabled {
        speechText = CharacterSpeechLine.nextLogSetLine()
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
    // "No rest" after this set, as in a drop set: straight to the next one.
    let rest = exercise.plannedSet(already).restSeconds
    guard rest > 0 else {
      restTimer.reset()
      activeExerciseId = nil
      let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
      if hapticsOn { WKInterfaceDevice.current().play(.directionUp) }
      if (completedSets[exercise.id] ?? 0) >= exercise.targetSets { pagerPage = firstIncompleteIndex }
      pushLocalSession()
      return
    }
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    activeExerciseId = exercise.id
    restPose = CharacterArt.nextRestPose()
    restTimer.start(duration: TimeInterval(min(rest, 3600)))
    pushLocalSession()
  }

  /// The iPhone counted a set. If it is the one waiting for zone 1, that was Go now
  /// over there and the round is settled. Otherwise it was Log Set on another
  /// exercise, and the waiting set still counts.
  private func settleIntelligentRest(raised: Set<UUID>) {
    if let round = intelligentRound, round.stage == .recovering {
      if round.exerciseIds.contains(where: raised.contains) {
        intelligentRoundTargets = []
        intelligentRound = nil
        intelligentRest.skipRest()
        intelligentRestStatus = intelligentRest.statusLine
      } else {
        countIntelligentRound()
        standDownIntelligentRest()
      }
    } else {
      standDownIntelligentRest()
    }
    // Still inside `applyRemote`, which does not push.
    Task { @MainActor in
      pushLocalSession()
    }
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
    if let scene = p.workoutScene, !scene.isEmpty {
      workoutScene = scene
    }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast
    let countsBefore = completedSets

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
    let raised = p.completedByExercise.filter { $0.value > (countsBefore[$0.key] ?? 0) }
    if intelligentRestEnabled, !raised.isEmpty {
      settleIntelligentRest(raised: Set(raised.keys))
    }
    if let rem = p.restRemaining, rem >= 1 {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      restPose = CharacterArt.nextRestPose()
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
      // Phone opened mid-rest and sent generation 0 with no countdown.
      // That is not "rest ended" — send the real remaining time back.
      if remoteGen < restGeneration {
        Task { @MainActor in
          pushLocalSession()
        }
        return
      }
      restTimer.reset()
      activeExerciseId = nil
      showFreeRest = false
    }
  }
}

/// SwiftUI's `.lineSpacing` won't go negative on watchOS, so wrap with Core Text
/// and stack lines at -4. Size still tracks Dynamic Type.
private struct WatchExerciseTitle: View {
  var name: String
  var width: CGFloat
  @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 20

  var body: some View {
    let lines = Self.wrappedLines(name, width: max(width, 1), size: size, limit: 3)
    VStack(alignment: .leading, spacing: -4) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
        Text(line)
          .font(.system(size: size, weight: .bold).leading(.tight))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(name)
  }

  private static func wrappedLines(_ text: String, width: CGFloat, size: CGFloat, limit: Int) -> [String] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [""] }
    let base = CTFontCreateUIFontForLanguage(.system, size, nil)
      ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    let font = CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitBold, .traitBold) ?? base
    let attributed = NSAttributedString(string: trimmed, attributes: [.font: font])
    let typesetter = CTTypesetterCreateWithAttributedString(attributed)
    let ns = trimmed as NSString
    var start = 0
    var lines: [String] = []
    while start < ns.length {
      let count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
      guard count > 0 else { break }
      var piece = ns.substring(with: NSRange(location: start, length: count))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      start += count
      if lines.count == limit - 1, start < ns.length {
        piece += "…"
        lines.append(piece)
        break
      }
      if !piece.isEmpty { lines.append(piece) }
    }
    return lines.isEmpty ? [trimmed] : lines
  }
}

#if DEBUG
private struct WatchSessionPreviewHost: View {
  var started: Bool
  @StateObject private var hkManager = HealthKitManager()

  var body: some View {
    NavigationStack {
      WatchSessionView(
        routine: WatchPreviewData.chest,
        initiallyStarted: started,
        onBegin: {},
        onEnd: { _, _ in },
        onFinish: {},
        onComplete: { _, _ in }
      )
    }
    .environmentObject(hkManager)
  }
}

#Preview("Workout · start") {
  WatchSessionPreviewHost(started: false)
}

#Preview("Workout · session") {
  WatchSessionPreviewHost(started: true)
}
#endif
