import SwiftUI
import WatchKit

/// The workout on the wrist. Three pages side by side: controls, the exercise, the list.
/// The exercise page turns into the rest and back on its own, so logging a set never
/// leads anywhere the lifter has to come back from.
struct WatchSessionView: View {
  let workout: WatchWorkout
  /// The workout is over: every set done, or End was tapped.
  var onEnd: (WatchWorkoutLog, _ isFinished: Bool) -> Void
  var onDiscard: (WatchWorkoutLog) -> Void

  private enum Page: Hashable { case controls, exercise, list }

  @Environment(WatchStore.self) private var watchStore
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.intelligentRestEnabled) private var intelligentRestEnabled = false

  @State private var log: WatchWorkoutLog
  @State private var page = Page.exercise
  /// Exercise on screen.
  @State private var current: UUID?
  @State private var editing: WatchSetNumber?
  @State private var confirmsEnd = false

  @State private var restTimer = RestTimerManager()
  /// Exercise of the set that is resting. Nil for a loose rest started on the iPhone.
  @State private var restingExerciseId: UUID?
  /// Exercise the rest screen is about. Also set for a loose rest.
  @State private var restPage: UUID?
  /// The rest on screen while the heart decides: recovering, then "Time to lift".
  @State private var intelligentRound: IntelligentRestRound?
  @State private var cheer = WatchRestCheer()
  @State private var crownTurn = WatchCrownTurn()
  /// Moments that already had the hint about the numbers.
  @State private var hinted: Set<HintMoment> = []
  /// The exercise left a moment ago by hand, with nothing logged since.
  @State private var left: (exercise: UUID, log: WatchWorkoutLog, at: Date)?
  @State private var cameBack = false

  @State private var workoutScene = CharacterArt.randomWorkoutScene()

  // Sync bookkeeping. Messages arrive twice and late.
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var lastAppliedCountsSentAt = Date.distantPast
  /// A round that is not newer than this is an old message.
  @State private var lastRoundStartedAt = Date.distantPast

  /// The last message from the iPhone. Each one comes twice, and says it all, so an older
  /// one has nothing to add.
  @State private var lastReceivedSentAt = Date.distantPast
  /// When a number was last changed here, until the iPhone knows about it.
  @State private var numbersChange: Date?

  private var routine: WorkoutRoutine { log.updated(workout.routine) }

  init(
    workout: WatchWorkout,
    onEnd: @escaping (WatchWorkoutLog, _ isFinished: Bool) -> Void,
    onDiscard: @escaping (WatchWorkoutLog) -> Void
  ) {
    self.workout = workout
    self.onEnd = onEnd
    self.onDiscard = onDiscard
    let routine = workout.log.updated(workout.routine)
    let last = routine.exercises.first { $0.id == workout.log.lastExercise }
    _log = State(initialValue: workout.log)
    // Back from a crash: on with the exercise that was going.
    _current = State(initialValue: (last.flatMap { workout.log.next(after: $0, in: routine) } ?? routine.exercises.first)?.id)
  }

  // MARK: - Screens

  private enum HintMoment: Hashable {
    /// Before the first set, and again in the one after it.
    case first, second
    /// Turned the crown for a number, got another exercise and came straight back.
    case missed
  }

  private var hintMoment: HintMoment? {
    guard !NumberHint.shared.isLearned, scenePhase == .active, page == .exercise, !isResting, editing == nil,
      let currentExercise, !log.isDone(currentExercise)
    else { return nil }
    if cameBack { return .missed }
    let logged = log.totalSets + routine.exercises.reduce(0) { $0 + log.warmupSets($1).count(where: \.isDone) }
    return logged == 0 ? .first : logged == 1 ? .second : nil
  }

  private func hint(at moment: HintMoment?) async {
    guard let moment, !hinted.contains(moment) else { return }
    try? await Task.sleep(for: .seconds(moment == .missed ? 0.6 : 2))
    guard !Task.isCancelled else { return }
    hinted.insert(moment)
    // It says the same and more.
    if moment == .missed { hinted.insert(.first) }
    await NumberHint.shared.show(
      moment == .missed ? "TAP KG, THEN TURN" : "TAP KG",
      in: workout.id,
      reduceMotion: reduceMotion
    )
    if moment == .missed { cameBack = false }
  }

  /// The crown changes exercises until a number is tapped, which is easy to get wrong.
  private func noteMove(from old: UUID?, to new: UUID?) {
    if let left, left.exercise == new, left.log == log, Date().timeIntervalSince(left.at) < 4 {
      cameBack = !hinted.contains(.missed)
      self.left = nil
    } else {
      cameBack = false
      left = old.map { ($0, log, Date()) }
    }
  }

  private var isComplete: Bool { log.isComplete(routine) }
  private var isResting: Bool { restTimer.isActive || intelligentRound != nil }
  private var showsRest: Bool { isResting && page == .exercise && !isComplete }

  private var currentExercise: ExerciseTemplate? {
    exercise(current) ?? routine.exercises.first
  }

  var body: some View {
    Group {
      if isComplete {
        WatchFinishPage(
          exercises: routine.exercises.count,
          startedAt: workout.startedAt,
          onFinish: { onEnd(log, true) }
        )
      } else {
        TabView(selection: $page) {
          controlsPage.tag(Page.controls)
          exercisePage.tag(Page.exercise)
          listPage.tag(Page.list)
        }
        // The system's dots are always white, and vanish over the lighter zones and the button.
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay(alignment: .bottom) {
          WatchPageDots(
            count: 3,
            index: page == .controls ? 0 : page == .exercise ? 1 : 2
          )
        }
        // Nothing to scroll while resting, so the crown goes sideways. The list needs it.
        .background {
          if isResting, page != .list {
            Color.clear
              .crownSteps(onStep: turnPage)
              .accessibilityHidden(true)
          }
        }
      }
    }
    .background(Color.black)
    // The bar takes a second line under the clock. The corner beside the clock is ours.
    .toolbar(.hidden, for: .navigationBar)
    .toolbarColorScheme(showsRest ? restScheme : .dark, for: .navigationBar)
    .overlay(alignment: .topLeading) { corner }
    .alert("End workout early?", isPresented: $confirmsEnd) {
      Button("End and save") { onEnd(log, false) }
      Button("Discard", role: .destructive) { onDiscard(log) }
      Button("Keep going", role: .cancel) { page = .exercise }
    } message: {
      Text("\(log.completedExercises(in: routine)) of \(routine.exercises.count) exercises done")
    }
    .onAppear {
      WatchSyncService.shared.activate()
      pushSession()
    }
    .onChange(of: log) { _, log in watchStore.saveProgress(log) }
    .onChange(of: page) { _, _ in editing = nil }
    .onChange(of: current) { old, new in
      editing = nil
      noteMove(from: old, to: new)
    }
    .task(id: hintMoment) { await hint(at: hintMoment) }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { restTimer.checkOnForeground() }
    }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { endRest() }
    }
    .onChange(of: hkManager.heartRate) { _, _ in
      if isResting { pushSession() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      if let payload = note.object as? SessionSyncPayload { applyRemote(payload) }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetResendWatchSession)) { _ in
      pushSession()
    }
    // Keeps the iPhone's countdown in step.
    .task(id: restTimer.isActive) {
      while restTimer.isActive, !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        if restTimer.isActive { pushSession() }
      }
    }
    // The crown sends a number once it stops.
    .task(id: numbersChange) {
      guard numbersChange != nil else { return }
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled else { return }
      numbersChange = nil
      pushSession()
    }
    .task(id: intelligentRound?.id) { await followIntelligentRound() }
    .task { await prewarmCharacterGIFs([CharacterArt.home, CharacterArt.resting] + CharacterArt.restPoses) }
  }

  /// Beside the clock: the name of the routine. No undo while resting: in that corner it reads as a back
  /// button, and Controls has one. The finish page has no Controls to go to.
  @ViewBuilder
  private var corner: some View {
    if isComplete {
      if !log.isEmpty { WatchUndoButton(action: undoLastSet) }
    } else if page == .exercise {
      WatchCornerLabel(
        text: routine.name,
        ink: showsRest ? (restScheme == .light ? .black : .white) : .white.opacity(0.65)
      )
    }
  }

  private var restScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  private var controlsPage: some View {
    WatchControlsPage(
      startedAt: workout.startedAt,
      progress: CharacterProgress(completedSets: log.totalSets, totalSets: routine.targetSetsPerSession),
      completedExercises: log.completedExercises(in: routine),
      totalExercises: routine.exercises.count,
      scene: workoutScene,
      onUndo: log.isEmpty ? nil : undoLastSet,
      onEnd: askToEnd
    )
  }

  private var listPage: some View {
    WatchExerciseListPage(
      exercises: routine.exercises,
      log: log,
      current: currentExercise?.id,
      onSelect: jump
    )
  }

  @ViewBuilder
  private var exercisePage: some View {
    if isResting {
      WatchRestPage(
        reading: intelligentRound.map(WatchRestPage.Reading.heart)
          ?? .countdown(max(0, Int(restTimer.timeRemaining.rounded(.up)))),
        cheer: cheer,
        exercise: exercise(restPage) ?? currentExercise,
        next: exerciseAfterRest,
        log: log,
        isFront: page == .exercise,
        onEndRest: skipRest
      )
    } else {
      // One page per exercise: the crown, or a swipe up or down, goes through them.
      TabView(selection: $current) {
        ForEach(routine.exercises) { exercise in
          WatchSetPage(
            exercise: exercise,
            log: log,
            isFront: page == .exercise && currentExercise?.id == exercise.id,
            editing: $editing,
            onStep: { number, steps in change(number, of: exercise, by: steps) },
            onLogSet: { logSet(exercise) },
            onNextExercise: { show(log.next(after: exercise, in: routine)) }
          )
          .tag(Optional(exercise.id))
        }
      }
      .tabViewStyle(.verticalPage)
    }
  }

  // MARK: - Moving around

  private func exercise(_ id: UUID?) -> ExerciseTemplate? {
    routine.exercises.first { $0.id == id }
  }

  private func show(_ exercise: ExerciseTemplate?) {
    page = .exercise
    if let exercise { current = exercise.id }
  }

  /// Down goes right and up goes left, one page at a time.
  private func turnPage(by steps: Int) {
    guard let direction = crownTurn.page(for: steps) else { return }
    let pages: [Page] = [.controls, .exercise, .list]
    guard let index = pages.firstIndex(of: page), pages.indices.contains(index + direction) else { return }
    withAnimation { page = pages[index + direction] }
  }

  /// Straight to an exercise from the list. Whoever picks one is done resting.
  private func jump(to exercise: ExerciseTemplate) {
    if isResting {
      clearRest()
      pushSession()
    }
    show(exercise)
  }

  private func askToEnd() {
    if workout.isMistake(log) {
      onEnd(log, false)
    } else {
      confirmsEnd = true
    }
  }

  // MARK: - Sets

  private func change(_ number: WatchSetNumber, of exercise: ExerciseTemplate, by steps: Int) {
    switch number {
    case .reps: log.changeReps(of: exercise, by: steps)
    case .weight: log.changeWeight(of: exercise, by: steps)
    }
    NumberHint.shared.learn()
    numbersChange = Date()
  }

  private func logSet(_ exercise: ExerciseTemplate) {
    guard !log.isDone(exercise) else { return }
    editing = nil
    if let warmup = log.nextWarmup(exercise) {
      logWarmup(warmup, of: exercise)
      return
    }
    let rest = exercise.plannedSet(log.completed(exercise)).restSeconds
    log.add(exercise)
    playHaptic(.click)
    if isComplete {
      clearRest()
      pushSession()
      return
    }
    // Superset: first half of the round goes straight to the partner, no rest yet.
    if let partner = routine.supersetPartner(of: exercise), !log.isDone(partner),
      log.completed(exercise) > log.completed(partner)
    {
      goStraight(to: partner)
      return
    }
    // "No rest" after this set, as in a drop set.
    guard rest > 0 else {
      goStraight(to: log.next(after: exercise, in: routine))
      return
    }
    current = exercise.id
    cheer = .next(after: cheer)
    // Without a heart rate there is nothing to follow: straight to the countdown.
    if intelligentRestEnabled,
      hkManager.hasHeartRateSample(within: IntelligentRestConfig.default.signalTimeout)
    {
      beginIntelligentRest(
        IntelligentRestRound(exerciseId: exercise.id, plannedRest: TimeInterval(min(rest, 3600)))
      )
      return
    }
    startCountdown(for: exercise, seconds: TimeInterval(rest))
  }

  /// A warmup barely moves the heart, so it always gets the countdown, as on the iPhone.
  private func logWarmup(_ warmup: WarmupSet, of exercise: ExerciseTemplate) {
    log.logWarmup(warmup, of: exercise)
    playHaptic(.click)
    let rest = warmup.restSeconds ?? exercise.restSeconds
    guard rest > 0 else {
      goStraight(to: exercise)
      return
    }
    current = exercise.id
    cheer = .next(after: cheer)
    startCountdown(for: exercise, seconds: TimeInterval(rest))
  }

  private func goStraight(to next: ExerciseTemplate?) {
    clearRest()
    playHaptic(.directionUp)
    show(next)
    pushSession()
  }

  private func undoLastSet() {
    guard let id = log.undoLast() else { return }
    playHaptic(.click)
    clearRest()
    show(exercise(id))
    pushSession()
  }

  private func playHaptic(_ type: WKHapticType) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn { WKInterfaceDevice.current().play(type) }
  }

  // MARK: - Rest

  /// Where the next set is, once this rest is over.
  private var exerciseAfterRest: ExerciseTemplate? {
    (exercise(restPage) ?? currentExercise)
      .flatMap { log.next(after: $0, in: routine) }
  }

  private func startCountdown(for exercise: ExerciseTemplate, seconds: TimeInterval) {
    claimRest()
    intelligentRound = nil
    restingExerciseId = exercise.id
    restPage = exercise.id
    restTimer.start(duration: min(seconds, 3600))
    pushSession()
  }

  /// This rest is ours now. Above anything the iPhone has sent, or it takes it for an old one.
  private func claimRest() {
    localRestStartedAt = Date()
    restGeneration = max(restGeneration, lastAppliedRestGeneration) + 1
  }

  private func skipRest() {
    if intelligentRound != nil {
      endRest()
    } else {
      // Finishing is what ends it, the same way as running out.
      restTimer.skip()
    }
  }

  /// Rest over: on to the next set, wherever it is.
  private func endRest() {
    moveToNextSet()
    pushSession()
  }

  /// Leaves the list and the controls alone. Whoever is there could be about to tap
  /// something, and would log a set instead.
  private func moveToNextSet() {
    let next = exerciseAfterRest
    clearRest()
    if let next { current = next.id }
  }

  private func clearRest() {
    restTimer.reset()
    restingExerciseId = nil
    restPage = nil
    intelligentRound = nil
  }

  // MARK: - Intelligent rest

  /// Puts a rest with no countdown on screen. Log Set starts it, here or on the iPhone.
  private func beginIntelligentRest(_ round: IntelligentRestRound) {
    lastRoundStartedAt = round.startedAt
    clearRest()
    show(exercise(round.exerciseId))
    restPage = round.exerciseId
    intelligentRound = round
  }

  /// Follows the heart for as long as the round is on screen.
  private func followIntelligentRound() async {
    guard let round = intelligentRound else { return }
    if round.stage == .recovering {
      // The iPhone may have started this one. It waits to hear that the Watch has it.
      pushSession()
      var detector = IntelligentRestDetector(round: round)
      resting: while true {
        // `heartRateZone` keeps its last value when the sensor goes quiet.
        let zone = hkManager.hasHeartRateSample(within: detector.config.readingLifetime)
          ? hkManager.heartRateZone?.rawValue
          : nil
        switch detector.update(zone: zone, at: Date()) {
        case .resting:
          try? await Task.sleep(for: .seconds(1))
          guard !Task.isCancelled else { return }
        case .ready:
          intelligentRound?.stage = .done
          page = .exercise
          current = restPage
          IntelligentRestAlert.playReady()
          pushSession()
          break resting
        case let .countdown(remaining):
          fallBackToCountdown(from: round, remaining: remaining)
          return
        }
      }
    }
    try? await Task.sleep(for: .seconds(IntelligentRestRound.doneDuration))
    guard !Task.isCancelled else { return }
    endRest()
  }

  /// The heart cannot tell when this rest is over, so the clock finishes it.
  private func fallBackToCountdown(from round: IntelligentRestRound, remaining: TimeInterval) {
    intelligentRound = nil
    guard let exercise = exercise(round.exerciseId) else { return }
    startCountdown(for: exercise, seconds: remaining)
  }

  // MARK: - Sync

  private func pushSession() {
    guard !isApplyingRemote else { return }
    var counts = log.counts
    for exercise in routine.exercises {
      counts[exercise.id] = log.completed(exercise)
    }
    let sentAt = Date()
    lastAppliedCountsSentAt = max(lastAppliedCountsSentAt, sentAt)
    WatchSyncService.shared.pushSession(
      SessionSyncPayload(
        routineId: routine.id,
        completedByExercise: counts,
        restRemaining: restTimer.restRemainingForSync,
        restExerciseId: restTimer.isActive ? restingExerciseId : nil,
        sentAt: sentAt,
        restGeneration: restGeneration,
        heartRate: hkManager.heartRate,
        heartRateZone: hkManager.heartRateZone?.rawValue,
        workoutScene: workoutScene,
        intelligentRest: intelligentRound,
        loggedSets: log.loggedSets(in: routine),
        setNumbers: log.setNumbers(in: routine),
        warmups: log.warmups ?? [:]
      )
    )
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    if let sentAt = p.sentAt {
      guard sentAt > lastReceivedSentAt else { return }
      lastReceivedSentAt = sentAt
    }
    if let scene = p.workoutScene, !scene.isEmpty { workoutScene = scene }
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }

    let before = log
    let isFresh = sentAt >= lastAppliedCountsSentAt
    if isFresh { lastAppliedCountsSentAt = sentAt }
    log.merge(counts: p.completedByExercise, numbers: p.loggedSets, known: p.setNumbers, isFresh: isFresh, in: routine)
    if let numbers = p.setNumbers { log.take(numbers, in: routine) }
    let countedWarmup = p.warmups.map { log.take(warmups: $0) } ?? false
    // The iPhone was not listening when this changed, so it goes again.
    if let warmups = p.warmups, log.isAhead(of: p.setNumbers ?? [:], warmups: warmups) { numbersChange = Date() }
    let countedSet = countedWarmup || log.counts.contains { $0.value > (before.counts[$0.key] ?? 0) }

    applyRemoteRound(p, countedSet: countedSet)
    applyRemoteRest(p, sentAt: sentAt)

    if isComplete {
      clearRest()
    } else if countedSet, !isResting, let exercise = currentExercise, log.isDone(exercise) {
      // Finished over there with no rest after it.
      current = log.next(after: exercise, in: routine)?.id ?? current
    }
  }

  /// The rest with no countdown, as the iPhone sees it.
  private func applyRemoteRound(_ p: SessionSyncPayload, countedSet: Bool) {
    if let round = intelligentRound, round.id == p.settledRestId {
      moveToNextSet()
    }
    if let round = p.intelligentRest, round.startedAt > lastRoundStartedAt,
      round.remainingLifetime() > 0, exercise(round.exerciseId) != nil
    {
      cheer = .next(after: cheer)
      beginIntelligentRest(round)
    } else if countedSet {
      // Logged over there with no rest after it: a drop, or half of a superset.
      intelligentRound = nil
    }
  }

  private func applyRemoteRest(_ p: SessionSyncPayload, sentAt: Date) {
    let generation = p.restGeneration ?? 0
    if p.restRemaining == nil {
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, generation)
    }
    if let remaining = p.restLeft() {
      if generation < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      if let intelligentRound, sentAt < intelligentRound.startedAt { return }
      if restTimer.alreadyRanOut(remaining: remaining) { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, generation)
      intelligentRound = nil
      if restPage == nil || p.restExerciseId != nil {
        restPage = exercise(p.restExerciseId)?.id ?? currentExercise?.id
      }
      if !restTimer.isActive {
        cheer = .next(after: cheer)
        page = .exercise
        current = restPage
      }
      restingExerciseId = p.restExerciseId
      restTimer.follow(remaining: min(max(remaining, 1), 3600))
    } else if restTimer.isActive {
      if sentAt < localRestStartedAt { return }
      // iPhone opened mid-rest and sent generation 0 with no countdown.
      // That is not "rest ended": send the real remaining time back.
      if generation < restGeneration {
        Task { @MainActor in pushSession() }
        return
      }
      // Ran out over there a moment earlier. It still has to buzz here.
      if restTimer.isAboutToEnd { return }
      moveToNextSet()
    }
  }
}

#if DEBUG
#Preview("Workout") {
  NavigationStack {
    WatchSessionView(workout: WatchWorkout(routine: WatchPreviewData.chest), onEnd: { _, _ in }, onDiscard: { _ in })
  }
  .environment(WatchPreviewData.store)
  .environmentObject(HealthKitManager())
}
#endif
