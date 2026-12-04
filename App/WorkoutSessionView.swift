import SwiftUI
import UIKit
import CoreText

struct WorkoutSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  /// Fresh start from Home / Watch — play LET'S LIFT even though the card appears already live.
  var announceStart: Bool = false
  /// False while this screen is kept alive under Home (active session, UI hidden).
  var isForeground: Bool = true
  var onBegin: () -> Void
  var onEnd: () -> Void
  var onFinish: (_ didStart: Bool) -> Void
  var onComplete: () -> Void
  var onInteractiveDismissProgress: (CGFloat) -> Void = { _ in }
  var onInteractiveDismissEnd: (_ shouldDismiss: Bool) -> Void = { _ in }

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @State private var isStarted: Bool
  @State private var restTimer = RestTimerManager()
  @State private var sessionStartedAt: Date?
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var lastAppliedCountsSentAt = Date.distantPast
  @State private var showRoutineForm = false
  @State private var showRestSheet = false
  @State private var showStartWorkoutAlert = false
  @State private var confirmEndSession = false
  @State private var pendingRestExercise: ExerciseTemplate?
  @State private var pendingRestReps: Int?
  @State private var pendingRestWeightKg: Double?
  /// True when this phone started the current rest (sheet dismiss/skip may end it).
  @State private var phoneOwnsRest = false
  /// Exercise that owns the rest, whether started here or mirrored from Watch.
  @State private var activeRestExerciseId: UUID?
  /// Exercise bound to the persistent rest panel (stays after GO LIFT / idle Log Set).
  @State private var restSheetExerciseId: UUID?
  @State private var isCelebrating = false
  @State private var finishStats: WorkoutFinishStats?
  @State private var workoutScene = CharacterArt.randomWorkoutScene()
  @State private var startSpeechToken = 0
  @State private var speechText = CharacterSpeechLine.start
  @State private var restPoseStartedAt: Date?
  @State private var restPose = CharacterArt.rest
  @State private var didAnnounceStart = false
  @State private var exercisePageIndex = 0
  @State private var dockReps = 0
  @State private var dockWeightKg = 0.0
  @Namespace private var characterHero
  @State private var characterCardVisible = true
  @State private var hasWatch = PhoneSyncService.isWatchAvailable
  @State private var sessionHeaderHeight: CGFloat = 110
  @State private var sessionPagerHeight: CGFloat = 280
  @State private var sessionFooterHeight: CGFloat = 190
  @State private var logSetGlobalFrame: CGRect = .zero
  @State private var restKicker = RestTimerCopy.plain
  @State private var restKickerCount = 0
  @State private var nextRestEggAt = Int.random(in: 2...3)
  @State private var lastRestEgg: String?

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    announceStart: Bool = false,
    isForeground: Bool = true,
    onBegin: @escaping () -> Void,
    onEnd: @escaping () -> Void,
    onFinish: @escaping (_ didStart: Bool) -> Void,
    onComplete: @escaping () -> Void,
    onInteractiveDismissProgress: @escaping (CGFloat) -> Void = { _ in },
    onInteractiveDismissEnd: @escaping (_ shouldDismiss: Bool) -> Void = { _ in }
  ) {
    self.routine = routine
    self.initiallyStarted = initiallyStarted
    self.announceStart = announceStart
    self.isForeground = isForeground
    self.onBegin = onBegin
    self.onEnd = onEnd
    self.onFinish = onFinish
    self.onComplete = onComplete
    self.onInteractiveDismissProgress = onInteractiveDismissProgress
    self.onInteractiveDismissEnd = onInteractiveDismissEnd
    _isStarted = State(initialValue: initiallyStarted)
  }

  /// Live copy from the store so inline edits (reps/kg/sets/rest) show up immediately.
  private var currentRoutine: WorkoutRoutine {
    store.routines.first(where: { $0.id == routine.id }) ?? routine
  }

  private var firstIncompleteExerciseId: UUID? {
    currentRoutine.exercises.first { store.completedSets(for: $0) < $0.targetSets }?.id
  }

  /// Stay on the resting exercise until the timer actually finishes (or is skipped).
  private func cardStartsExpanded(_ exercise: ExerciseTemplate) -> Bool {
    guard isStarted else { return false }
    if restTimer.isActive, let restId = activeRestExerciseId {
      return exercise.id == restId
    }
    return exercise.id == firstIncompleteExerciseId
  }

  private var canEdgePop: Bool { false }

  private var pagedExercises: [ExerciseTemplate] { currentRoutine.exercises }

  private var currentPagedExercise: ExerciseTemplate? {
    guard pagedExercises.indices.contains(exercisePageIndex) else {
      return pagedExercises.first
    }
    return pagedExercises[exercisePageIndex]
  }

  private var currentExerciseComplete: Bool {
    guard let exercise = currentPagedExercise else { return false }
    return store.completedSets(for: exercise) >= exercise.targetSets
  }

  private var currentExerciseCanLog: Bool {
    guard !isRestRunning, !allSetsComplete, !currentExerciseComplete else { return false }
    return currentPagedExercise != nil
  }

  private var dockBPM: String {
    guard let bpm = hkManager.heartRate, bpm > 0 else { return "—" }
    return "\(Int(bpm.rounded()))"
  }

  private var dockKCAL: String {
    guard let kcal = hkManager.activeCalories, kcal > 0 else { return "0" }
    return "\(Int(kcal.rounded()))"
  }

  /// Live clock for celebration / speech — computed on demand, not ticked into `@State`.
  private var currentElapsed: TimeInterval {
    guard let start = sessionStartedAt
      ?? hkManager.workoutStartDate
      ?? store.activeSession?.startDate
    else { return 0 }
    return max(0, Date().timeIntervalSince(start))
  }

  var body: some View {
    ZStack {
      // Remove the session entirely while celebrating so its ignoresSafeArea
      // black can't sit under the home indicator.
      if !isCelebrating {
        sessionStack
      }

      if isCelebrating, let finishStats {
        WorkoutFinishCelebrationView(stats: finishStats, onDone: onComplete) { title, artist in
          store.setActiveSessionSong(title: title, artist: artist)
        }
          .transition(.opacity)
      }
    }
    .persistentSystemOverlays(.visible)
    .background {
      ScreenEdgeBackGesture(
        isEnabled: canEdgePop,
        onChanged: { translation, width in
          let p = min(1, max(0, translation / max(width, 1)))
          onInteractiveDismissProgress(p)
        },
        onEnded: { translation, velocity, width in
          let shouldPop = translation > width * 0.2 || velocity > 620
          onInteractiveDismissEnd(shouldPop)
        },
        onCancelled: {
          onInteractiveDismissEnd(false)
        }
      )
    }
  }

  private func goBack() {
    onFinish(isStarted)
  }

  private var sessionStack: some View {
    focusedSession
      .preferredColorScheme(.dark)
      .sheet(isPresented: $showRoutineForm) {
        RoutineFormView(editing: currentRoutine)
          .environment(store)
      }
      .onAppear {
        prewarmWorkoutCharacterGIFs(currentAsset: characterEnabled ? CharacterArt.home : nil)
        PhoneSyncService.shared.activate()
        hasWatch = PhoneSyncService.isWatchAvailable
        jumpToFirstIncompleteExercise()
        seedDockValues()
        if isStarted {
          beginTrackingClock()
          catchUpLiveStartRestIfNeeded()
          WorkoutLiveActivityController.shared.ensureActivity(
            routine: currentRoutine,
            completed: liveCompletedCounts()
          )
          publishLiveActivity()
          pushLocalSession()
          if announceStart { speakStart() }
        }
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active {
          hasWatch = PhoneSyncService.isWatchAvailable
          if isStarted {
            refreshElapsed()
            catchUpLiveStartRestIfNeeded()
            WorkoutLiveActivityController.shared.ensureActivity(
              routine: currentRoutine,
              completed: liveCompletedCounts()
            )
            publishLiveActivity()
          }
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: .quickSetWatchAvailability)) { _ in
        hasWatch = PhoneSyncService.isWatchAvailable
      }
      .onChange(of: restTimer.isFinished) { _, finished in
        if finished {
          pushLocalSession()
          publishLiveActivity()
          Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard restTimer.isFinished else { return }
            finishRestFlash()
          }
        }
      }
      .onChange(of: hkManager.heartRateZone) { _, _ in
        guard isStarted else { return }
        publishLiveActivity()
      }
      .alert("Start workout?", isPresented: $showStartWorkoutAlert) {
        Button("Start") { confirmStartAndRest() }
        Button("Cancel", role: .cancel) {
          pendingRestExercise = nil
          pendingRestReps = nil
          pendingRestWeightKg = nil
        }
      }
      .alert("End workout?", isPresented: $confirmEndSession) {
        Button("End", role: .destructive) { endSession() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This finishes the session that’s in progress.")
      }
      .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
        guard isStarted else { return }
        guard let p = note.object as? SessionSyncPayload else { return }
        applyRemote(p)
      }
      .onReceive(NotificationCenter.default.publisher(for: .quickSetLiveStartRest)) { _ in
        handleLiveStartRest()
      }
      .onReceive(NotificationCenter.default.publisher(for: .quickSetLiveSkipRest)) { _ in
        handleLiveSkipRest()
      }
      .onChange(of: allSetsComplete) { _, done in
        if done { clearRestForCompletion() }
      }
      .onChange(of: pagedExercises.count) { _, count in
        if exercisePageIndex >= count {
          exercisePageIndex = max(count - 1, 0)
        }
      }
      .onChange(of: exercisePageIndex) { _, _ in
        seedDockValues()
      }
      .allowsHitTesting(!isCelebrating)
      .onChange(of: isStarted) { _, started in
        if !started {
          characterCardVisible = true
        }
      }
  }

  private var focusedSession: some View {
    NavigationStack {
      GeometryReader { geo in
        ScrollView {
          ZStack(alignment: .top) {
            FocusedWorkoutChrome.screenBackground
              .ignoresSafeArea()

            SessionStageBackdrop(imageName: workoutScene)
              .frame(maxWidth: .infinity)
              .frame(height: FocusedWorkoutChrome.stageArtHeight)
              .ignoresSafeArea(edges: .top)

            VStack(spacing: 0) {
              VStack(spacing: 0) {
                FocusedWorkoutTopChrome(
                  title: currentRoutine.name,
                  showsEndSession: !allSetsComplete,
                  onEndSession: { confirmEndSession = true }
                )
                SessionLiveStats(
                  startedAt: isStarted ? (sessionStartedAt ?? store.activeSession?.startDate) : nil,
                  bpm: dockBPM,
                  kcal: dockKCAL,
                  hasWatch: hasWatch
                )
                .padding(.top, 12)
                .padding(.bottom, 12)
              }
              .background {
                LinearGradient(
                  colors: [
                    FocusedWorkoutChrome.screenBackground,
                    FocusedWorkoutChrome.screenBackground.opacity(0)
                  ],
                  startPoint: .top,
                  endPoint: .bottom
                )
              }
              .measureSessionBlock("header")

              SessionCharacterStage(
                characterAsset: characterEnabled ? CharacterArt.home : nil,
                restStartedAt: restPoseStartedAt,
                restTimerActive: restTimer.isActive,
                restPose: restPose,
                speechToken: startSpeechToken,
                speechText: speechText,
                hp: sessionHP,
                height: sessionCharacterHeight(in: geo.size.height)
              )
              .padding(.bottom, 8)

              ZStack(alignment: .top) {
                FocusedExercisePager(count: max(pagedExercises.count, 1), index: $exercisePageIndex) { i in
                  focusedExercisePage(
                    exercise: pagedExercises.indices.contains(i) ? pagedExercises[i] : nil,
                    pageIndex: i
                  )
                }
                .overlay(alignment: .topLeading) {
                  pagerChevron("chevron.left", enabled: exercisePageIndex > 0) {
                    moveExercise(by: -1)
                  }
                  .padding(.top, 8)
                }
                .overlay(alignment: .topTrailing) {
                  pagerChevron("chevron.right", enabled: exercisePageIndex < max(pagedExercises.count, 1) - 1) {
                    moveExercise(by: 1)
                  }
                  .padding(.top, 8)
                }
              }
              .measureSessionBlock("pager")

              Spacer(minLength: 0)

              if !allSetsComplete {
                SessionLiftFooter(
                  canLog: currentExerciseCanLog,
                  isComplete: currentExerciseComplete,
                  kicker: isRestRunning ? restKicker : "LIFT! LIFT! LIFT!",
                  onLogSet: logCurrentSetFromDock,
                  onAdvance: advanceFromDone
                )
                .measureSessionBlock("footer")
              }
            }
            .frame(minHeight: geo.size.height, alignment: .top)
            .onPreferenceChange(SessionBlockHeightKey.self) { heights in
              if let header = heights["header"] { sessionHeaderHeight = header }
              if let pager = heights["pager"] { sessionPagerHeight = pager }
              sessionFooterHeight = heights["footer"] ?? 0
            }
            .onPreferenceChange(LogSetButtonFrameKey.self) { logSetGlobalFrame = $0 }
          }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollClipDisabled()
      }
      .background(FocusedWorkoutChrome.screenBackground.ignoresSafeArea())
      .overlay(alignment: .bottom) {
        GeometryReader { geo in
          let pill = FocusedWorkoutChrome.restCollapsedPillHeight
          let home = max(geo.safeAreaInsets.bottom, FocusedWorkoutChrome.homeIndicatorHeight)
          let fallback = FocusedWorkoutChrome.restCollapsedBottomPad + home
          let collapsedPad: CGFloat = {
            guard logSetGlobalFrame.height > 1 else { return fallback }
            return geo.frame(in: .global).maxY - logSetGlobalFrame.midY - pill / 2
          }()
          ZStack(alignment: .bottom) {
            if !allSetsComplete, isRestRunning {
              focusedDockOverlay(
                bottomBleed: home,
                collapsedBottomPad: collapsedPad
              )
              .allowsHitTesting(true)
              .transition(.asymmetric(
                insertion: .move(edge: .bottom).combined(with: .opacity),
                removal: .opacity
              ))
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .ignoresSafeArea(edges: .bottom)
        .animation(.snappy(duration: 0.18, extraBounce: 0), value: isRestRunning)
      }
      .ignoresSafeArea(edges: .bottom)
      .ignoresSafeArea(.keyboard)
      .safeAreaInset(edge: .bottom) {
        if allSetsComplete, !isCelebrating {
          FinishItButton(action: celebrateCompletion)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(FocusedWorkoutChrome.screenBackground)
        }
      }
      .toolbar(.hidden, for: .navigationBar)
    }
    .scrollDismissesKeyboard(.interactively)
    .animation(.spring(response: 0.46, dampingFraction: 0.86), value: allSetsComplete)
  }

  private func pagerChevron(_ systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: systemName)
        .qsFont(17, weight: .semibold)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
    .buttonStyle(.glass)
    .buttonBorderShape(.circle)
    .controlSize(.regular)
    .preferredColorScheme(.light)
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.35)
    .padding(.horizontal, 6)
  }

  private func focusedDockOverlay(bottomBleed: CGFloat, collapsedBottomPad: CGFloat) -> some View {
    SessionRestSheet(
      timer: restTimer,
      restEpoch: restGeneration,
      zone: hkManager.heartRateZone,
      hasWatch: hasWatch,
      bottomBleed: bottomBleed,
      collapsedBottomPad: collapsedBottomPad,
      caption: restKicker,
      onSkipRest: skipRestFromDock
    )
  }

  private var sessionHP: CGFloat {
    CGFloat(sessionCharacterProgress.fraction)
  }

  private func sessionCharacterHeight(in screenHeight: CGFloat) -> CGFloat {
    let overlap: CGFloat = 12
    let used = sessionHeaderHeight + sessionPagerHeight + sessionFooterHeight - overlap
    let leftover = screenHeight - used
    return min(
      FocusedWorkoutChrome.characterMaxHeight,
      max(FocusedWorkoutChrome.characterMinHeight, leftover)
    )
  }

  @ViewBuilder
  private func focusedExercisePage(exercise: ExerciseTemplate?, pageIndex: Int) -> some View {
    if let exercise {
      VStack(spacing: 0) {
        VStack(spacing: 2) {
          if let badge = supersetBadgeText(for: exercise) {
            SessionSupersetTag(text: badge)
              .padding(.bottom, 4)
          }
          SessionExerciseTitle(name: exercise.name) { newName in
            var updated = exercise
            updated.name = newName
            saveExercise(updated)
          }
          Text("\(pageIndex + 1) of \(max(pagedExercises.count, 1)) exercises")
            .qsFont(15, weight: .semibold)
            .foregroundStyle(.white.opacity(0.72))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 0)
        .padding(.bottom, 8)

        SessionExerciseBoard(
          exercise: exercise,
          completedSets: store.completedSets(for: exercise),
          loggedEntries: store.setEntries(for: exercise),
          isResting: ownsRest(exercise),
          onToggleSet: { setIndex, reps, kg in
            toggleSet(exercise: exercise, index: setIndex, reps: reps, weightKg: kg)
          },
          onSave: { updated in saveExercise(updated) },
          onDraftValues: { reps, kg in
            guard exercise.id == currentPagedExercise?.id else { return }
            dockReps = reps
            dockWeightKg = kg
          }
        )
        .padding(.top, 4)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
      }
      .frame(maxWidth: .infinity, alignment: .top)
    } else {
      Color.clear
    }
  }

  private func supersetBadgeText(for exercise: ExerciseTemplate) -> String? {
    guard let partner = currentRoutine.supersetPartner(of: exercise) else { return nil }
    let position = currentRoutine.isFirstOfPair(exercise) ? "1/2" : "2/2"
    return "SUPERSET \(position) · \(partner.name.uppercased())"
  }

  private func moveExercise(by delta: Int) {
    let next = min(max(exercisePageIndex + delta, 0), max(pagedExercises.count - 1, 0))
    withAnimation(FocusedWorkoutChrome.pagerSpring) {
      exercisePageIndex = next
    }
  }

  private func jumpToFirstIncompleteExercise() {
    if let idx = pagedExercises.firstIndex(where: { store.completedSets(for: $0) < $0.targetSets }) {
      exercisePageIndex = idx
    }
  }

  private func seedDockValues() {
    guard let exercise = currentPagedExercise else { return }
    if let logged = store.setEntries(for: exercise).last {
      dockReps = logged.reps
      dockWeightKg = logged.weightKg
    } else {
      dockReps = exercise.targetReps
      dockWeightKg = exercise.targetWeightKg
    }
  }

  private func logCurrentSetFromDock() {
    guard let exercise = currentPagedExercise else { return }
    requestRest(
      for: exercise,
      reps: max(1, dockReps),
      weightKg: max(0, dockWeightKg)
    )
  }

  private func skipRestFromDock() {
    finishRestFlash()
  }

  private func rollRestKicker() {
    restKickerCount += 1
    if restKickerCount < nextRestEggAt {
      restKicker = RestTimerCopy.plain
      return
    }
    restKicker = RestTimerCopy.egg(avoiding: lastRestEgg)
    lastRestEgg = restKicker
    nextRestEggAt = restKickerCount + Int.random(in: 2...3)
  }

  private func advanceFromDone() {
    guard exercisePageIndex < pagedExercises.count - 1 else { return }
    moveExercise(by: 1)
  }

  private var sessionControlButton: some View {
    QSGlassButton(
      title: isStarted ? "END" : "START WORKOUT",
      systemImage: isStarted ? "xmark" : "chevron.forward.2",
      tint: isStarted ? Color.red : Color.routineGreen,
      ink: .black
    ) {
      if isStarted {
        confirmEndSession = true
      } else {
        beginSession()
      }
    }
  }

  private func beginSession() {
    guard !isStarted else { return }
    playStartHaptic()
    withAnimation(.spring(response: 0.58, dampingFraction: 0.76)) {
      isStarted = true
    }
    sessionStartedAt = Date()
    if characterEnabled {
      speakStart()
    }
    onBegin()
    beginTrackingClock()
    publishLiveActivity()
    pushLocalSession()
  }

  private func speakStart() {
    guard characterEnabled, !didAnnounceStart else { return }
    didAnnounceStart = true
  }

  private func speakLogSet() {
    guard characterEnabled else { return }
    speechText = CharacterSpeechLine.nextLogSetLine()
    startSpeechToken += 1
    restPose = CharacterArt.nextRestPose()
    restPoseStartedAt = Date()
  }

  private func playStartHaptic() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    let impact = UIImpactFeedbackGenerator(style: .heavy)
    impact.prepare()
    impact.impactOccurred(intensity: 1)
  }

  private func playLogSetHaptic() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    guard hapticsOn else { return }
    let impact = UIImpactFeedbackGenerator(style: .light)
    impact.prepare()
    impact.impactOccurred()
  }

  private func endSession() {
    guard isStarted else { return }
    sessionStartedAt = nil
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = nil
    showRestSheet = false
    didAnnounceStart = false
    onEnd()
    onFinish(false)
  }

  private func removeSet(exercise: ExerciseTemplate, at index: Int) {
    guard exercise.targetSets > 1 else { return }
    let completedBefore = store.completedSets(for: exercise)
    store.removeSet(for: exercise, at: index)
    if ownsRest(exercise), index < completedBefore {
      endPhoneOwnedRest()
    }
    var updated = exercise
    updated.targetSets = exercise.targetSets - 1
    saveExercise(updated)
    pushLocalSession()
    publishLiveActivity()
  }

  private func requestRest(for exercise: ExerciseTemplate, reps: Int, weightKg: Double) {
    if ownsRest(exercise), restTimer.isActive {
      presentRestSheet()
      return
    }
    if ownsRest(exercise), restTimer.isFinished {
      finishRestFlash()
    }
    if isStarted {
      startRest(exercise: exercise, reps: reps, weightKg: weightKg)
    } else {
      pendingRestExercise = exercise
      pendingRestReps = reps
      pendingRestWeightKg = weightKg
      showStartWorkoutAlert = true
    }
  }

  private func toggleSet(exercise: ExerciseTemplate, index: Int, reps: Int, weightKg: Double) {
    let completed = store.completedSets(for: exercise)
    if index < completed {
      store.setCompletedCount(for: exercise, count: index)
      if ownsRest(exercise) { endPhoneOwnedRest() }
      pushLocalSession()
      publishLiveActivity()
      return
    }
    if index == completed {
      requestRest(for: exercise, reps: reps, weightKg: weightKg)
    }
  }

  private func presentRestSheet() {
    showRestSheet = true
  }

  private func confirmStartAndRest() {
    let exercise = pendingRestExercise
    let reps = pendingRestReps
    let weight = pendingRestWeightKg
    pendingRestExercise = nil
    pendingRestReps = nil
    pendingRestWeightKg = nil
    beginSession()
    if let exercise {
      startRest(
        exercise: exercise,
        reps: reps ?? exercise.targetReps,
        weightKg: weight ?? exercise.targetWeightKg
      )
    }
  }

  private func beginTrackingClock() {
    let start = sessionStartedAt
      ?? hkManager.workoutStartDate
      ?? store.activeSession?.startDate
      ?? Date()
    sessionStartedAt = start
    pushLocalSession()
  }

  private func refreshElapsed() {
    let start = sessionStartedAt
      ?? hkManager.workoutStartDate
      ?? store.activeSession?.startDate
    guard let start else { return }
    sessionStartedAt = start
  }

  // MARK: - Session logic (unchanged)

  private func saveExercise(_ updated: ExerciseTemplate) {
    var r = currentRoutine
    guard let idx = r.exercises.firstIndex(where: { $0.id == updated.id }) else { return }
    r.exercises[idx] = updated
    store.updateRoutine(r)
  }

  private func makeSessionPayload() -> SessionSyncPayload {
    var counts: [UUID: Int] = [:]
    for ex in currentRoutine.exercises {
      counts[ex.id] = store.completedSets(for: ex)
    }
    let restRem = restTimer.restRemainingForSync
    return SessionSyncPayload(
      routineId: routine.id,
      completedByExercise: counts,
      restRemaining: restRem,
      restExerciseId: restTimer.isActive ? activeRestExerciseId : nil,
      sentAt: Date(),
      restGeneration: restGeneration,
      heartRate: hkManager.heartRate,
      workoutScene: workoutScene
    )
  }

  /// Same contract as Watch `startRest`: tapping Rest means the set is done.
  private func startRest(
    exercise: ExerciseTemplate,
    reps: Int? = nil,
    weightKg: Double? = nil,
    presentSheet: Bool = false
  ) {
    guard isStarted, !isApplyingRemote else { return }
    let already = store.completedSets(for: exercise)
    guard already < exercise.targetSets else { return }
    store.logSet(
      exercise: exercise,
      setNumber: already + 1,
      reps: reps ?? exercise.targetReps,
      weightKg: weightKg ?? exercise.targetWeightKg
    )
    playLogSetHaptic()
    speakLogSet()
    if allSetsComplete {
      clearRestForCompletion()
      pushLocalSession()
      publishLiveActivity()
      return
    }
    // Superset: first half of the round goes straight to the partner — no rest yet.
    if let partner = currentRoutine.supersetPartner(of: exercise),
      store.completedSets(for: partner) < partner.targetSets,
      store.completedSets(for: exercise) > store.completedSets(for: partner)
    {
      advanceToSupersetPartner(partner)
      return
    }
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    rollRestKicker()
    phoneOwnsRest = true
    activeRestExerciseId = exercise.id
    restSheetExerciseId = exercise.id
    let rest = min(max(exercise.restSeconds, 1), 3600)
    restTimer.start(duration: TimeInterval(rest))
    if presentSheet { showRestSheet = true }
    pushLocalSession()
    publishLiveActivity()
  }

  /// Set logged on the first half of a superset — skip rest and swing the pager to the partner.
  private func advanceToSupersetPartner(_ partner: ExerciseTemplate) {
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = partner.id
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      let impact = UIImpactFeedbackGenerator(style: .medium)
      impact.prepare()
      impact.impactOccurred(intensity: 0.9)
    }
    if let idx = pagedExercises.firstIndex(where: { $0.id == partner.id }) {
      withAnimation(FocusedWorkoutChrome.pagerSpring) {
        exercisePageIndex = idx
      }
    }
    pushLocalSession()
    publishLiveActivity()
  }

  private var isRestRunning: Bool { restTimer.isActive || restTimer.isFinished }

  private func ownsRest(_ exercise: ExerciseTemplate) -> Bool {
    isRestRunning && activeRestExerciseId == exercise.id
  }

  private func restCountdown(for exercise: ExerciseTemplate) -> String? {
    guard ownsRest(exercise) else { return nil }
    return restTimer.isFinished ? "DONE" : restTimer.formattedTime
  }

  private func endPhoneOwnedRest() {
    restPoseStartedAt = nil
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    markRestClearedLocally()
    pushLocalSession()
    publishLiveActivity()
  }

  /// A rest started on the Watch has a higher generation than this phone.
  /// Clearing it with the phone's old generation looks stale, so the Watch
  /// pushes the countdown straight back and Skip appears to do nothing.
  private func markRestClearedLocally() {
    restGeneration = max(restGeneration, lastAppliedRestGeneration) + 1
    lastAppliedRestGeneration = restGeneration
  }

  private func pushLocalSession() {
    guard isStarted, !isApplyingRemote else { return }
    let payload = makeSessionPayload()
    if let sentAt = payload.sentAt {
      lastAppliedCountsSentAt = max(lastAppliedCountsSentAt, sentAt)
    }
    PhoneSyncService.shared.pushSession(payload)
  }

  private func liveCompletedCounts() -> [UUID: Int] {
    var counts: [UUID: Int] = [:]
    for ex in currentRoutine.exercises {
      counts[ex.id] = store.completedSets(for: ex)
    }
    return counts
  }

  private var sessionCompletedSets: Int {
    currentRoutine.exercises.reduce(0) { $0 + store.completedSets(for: $1) }
  }

  private var sessionTargetSets: Int {
    currentRoutine.exercises.reduce(0) { $0 + $1.targetSets }
  }

  private var allSetsComplete: Bool {
    isStarted && sessionTargetSets > 0 && sessionCompletedSets >= sessionTargetSets
  }

  private var sessionCharacterProgress: CharacterProgress {
    CharacterProgress(completedSets: sessionCompletedSets, totalSets: sessionTargetSets)
  }

  private var showCharacterBubble: Bool {
    isStarted && characterEnabled && !isCelebrating
      && (!characterCardVisible || showRestSheet)
  }

  private var characterBubbleSpring: Animation {
    .spring(response: 0.5, dampingFraction: 0.74)
  }

  private var restPanelExercise: ExerciseTemplate? {
    if let id = restSheetExerciseId {
      return currentRoutine.exercises.first { $0.id == id }
    }
    return currentRoutine.exercises.first { store.completedSets(for: $0) < $0.targetSets }
  }

  private var restPanel: some View {
    RestSheet(
      timer: restTimer,
      showsAdjustButtons: false,
      compact: true,
      zone: hkManager.heartRateZone,
      leadingReserve: characterEnabled ? CharacterFloatingBubble.width + 4 : 0,
      restSeconds: restPanelExercise?.restSeconds ?? 0,
      allSetsDone: restPanelExercise.map { store.completedSets(for: $0) >= $0.targetSets } ?? false,
      onSkip: {
        restTimer.skip()
        pushLocalSession()
        publishLiveActivity()
      },
      onLogSet: logSetFromRestPanel,
      onGoLift: finishRestFlash,
      onClose: {
        showRestSheet = false
      }
    )
    .padding(.horizontal, 10)
    .padding(.bottom, 8)
    .safeAreaPadding(.bottom)
    .offset(y: 20)
  }

  private func clearRestForCompletion() {
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = nil
    showRestSheet = false
  }

  private func finishRestFlash() {
    restPoseStartedAt = nil
    let restOwnerId = activeRestExerciseId ?? restSheetExerciseId
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    if let ex = restPanelExercise, store.completedSets(for: ex) >= ex.targetSets {
      restSheetExerciseId = firstIncompleteExerciseId
    }
    if firstIncompleteExerciseId == nil {
      showRestSheet = false
    }
    // Superset: rest ran after the second half of the round — swing back to the partner.
    if let ownerId = restOwnerId,
      let owner = currentRoutine.exercises.first(where: { $0.id == ownerId }),
      let partner = currentRoutine.supersetPartner(of: owner),
      store.completedSets(for: partner) < partner.targetSets
    {
      restSheetExerciseId = partner.id
      if let idx = pagedExercises.firstIndex(where: { $0.id == partner.id }) {
        withAnimation(FocusedWorkoutChrome.pagerSpring) {
          exercisePageIndex = idx
        }
      }
    }
    markRestClearedLocally()
    pushLocalSession()
    publishLiveActivity()
  }

  private func logSetFromRestPanel() {
    guard let exercise = restPanelExercise else { return }
    startRest(exercise: exercise)
  }

  private func celebrateCompletion() {
    guard allSetsComplete, !isCelebrating else { return }
    finishStats = WorkoutFinishStats(
      duration: currentElapsed,
      activeCalories: hkManager.activeCalories,
      averageHeartRate: hkManager.heartRate,
      startedAt: sessionStartedAt,
      workoutTitle: currentRoutine.name
    )
    withAnimation(.easeOut(duration: 0.12)) {
      isCelebrating = true
    }
  }

  private func publishLiveActivity() {
    guard isStarted else { return }
    let rem = restTimer.restRemainingForSync
    WorkoutLiveActivityController.shared.publish(
      routine: currentRoutine,
      completed: liveCompletedCounts(),
      restExerciseId: activeRestExerciseId,
      restEndDate: rem.map { Date().addingTimeInterval($0) },
      restDuration: rem ?? 0,
      isResting: restTimer.isActive,
      isRestFinished: restTimer.isFinished,
      restCaption: restTimer.isActive ? restKicker : nil,
      heartRateZone: hkManager.heartRateZone
    )
  }

  private func handleLiveStartRest() {
    guard isStarted, !isApplyingRemote else { return }
    if restTimer.isActive { return }
    let snapId = WorkoutLiveSnapshot.load()?.currentExerciseId
    let exercise = currentRoutine.exercises.first(where: { $0.id == snapId })
      ?? currentRoutine.exercises.first(where: { store.completedSets(for: $0) < $0.targetSets })
    guard let exercise else { return }
    startRest(exercise: exercise, presentSheet: false)
  }

  /// Darwin notify is missed if the session view was not in memory yet.
  private func catchUpLiveStartRestIfNeeded() {
    guard let snap = WorkoutLiveSnapshot.load(), snap.isResting else { return }
    handleLiveStartRest()
  }

  private func handleLiveSkipRest() {
    guard isStarted, !isApplyingRemote else { return }
    guard restTimer.isActive || restTimer.isFinished else { return }
    endPhoneOwnedRest()
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    if let scene = p.workoutScene, !scene.isEmpty {
      workoutScene = scene
    }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    if sentAt >= lastAppliedCountsSentAt {
      lastAppliedCountsSentAt = sentAt
      store.mergeRemoteSessionCounts(
        p.completedByExercise,
        routineId: routine.id,
        exercises: currentRoutine.exercises
      )
    } else {
      // Stale payload — never drop local sets.
      for ex in currentRoutine.exercises {
        let remote = p.completedByExercise[ex.id] ?? 0
        let local = store.completedSets(for: ex)
        if remote > local {
          store.setCompletedCount(for: ex, count: remote)
        }
      }
    }
    if let hr = p.heartRate {
      hkManager.applyMirroredHeartRate(hr)
    }

    if let rem = p.restRemaining, rem >= 1 {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      let shouldRollKicker = !restTimer.isActive
      phoneOwnsRest = false
      activeRestExerciseId = p.restExerciseId
      restSheetExerciseId = p.restExerciseId ?? restSheetExerciseId
      restTimer.start(duration: min(max(rem, 1), 3600))
      if shouldRollKicker { rollRestKicker() }
      showRestSheet = true
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive {
      restTimer.skip()
      phoneOwnsRest = false
    } else if restTimer.isFinished {
      // Watch already at GO LIFT / idle — keep the panel.
    }
    publishLiveActivity()
  }
}

// MARK: - Components

struct CircleIconButton: View {
  let systemName: String
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.headline.bold())
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .background(Color(white: 0.18))
        .clipShape(Circle())
    }
    .buttonStyle(.plain)
  }
}

struct ApplyToAllSetsButton: View {
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Text("Apply changes to all sets")
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.brand, in: Capsule())
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, 52)
  }
}

struct SessionExerciseBoard: View {
  let exercise: ExerciseTemplate
  let completedSets: Int
  var loggedEntries: [SetEntry] = []
  var isResting: Bool = false
  var onToggleSet: (_ index: Int, _ reps: Int, _ weightKg: Double) -> Void
  var onSave: (ExerciseTemplate) -> Void
  var onDraftValues: ((_ reps: Int, _ weightKg: Double) -> Void)? = nil

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var reps: Int = 0
  @State private var weightKg: Double = 0
  @State private var weightInput = ""
  @State private var showRestPicker = false

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  var body: some View {
    VStack(spacing: 16) {
      SessionSetCircles(
        count: exercise.targetSets,
        completed: completedSets,
        isResting: isResting,
        onSelect: { index in
          onToggleSet(index, max(1, reps), max(0, weightKg))
        }
      )

      HStack(spacing: 16) {
        SessionMetricTile(label: "REPS") {
          NumberPadTextField(text: repsText, keyboard: .numberPad, fontSize: 40)
        }
        SessionMetricTile(label: measurementSystem == .metric ? "KG" : "LB") {
          NumberPadTextField(text: weightText, keyboard: .decimalPad, fontSize: 40)
        }
        SessionMetricTile(label: "S") {
          Button {
            showRestPicker = true
          } label: {
            Text("\(exercise.restSeconds)")
              .qsNumberFont(40, weight: .bold)
              .foregroundStyle(.white)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 16)
    }
    .onAppear { syncDrafts() }
    .onChange(of: exercise.id) { _, _ in syncDrafts() }
    .onChange(of: completedSets) { _, _ in syncDrafts() }
    .onChange(of: loggedEntries) { _, _ in syncDrafts(preservingEdits: true) }
    .sheet(isPresented: $showRestPicker) {
      RestDurationPickerSheet(seconds: exercise.restSeconds) { value in
        var updated = exercise
        updated.restSeconds = value
        onSave(updated)
      }
    }
  }

  private func syncDrafts(preservingEdits: Bool = false) {
    if !preservingEdits || reps == 0 {
      if let logged = loggedEntries.last {
        reps = logged.reps
        weightKg = logged.weightKg
      } else {
        reps = exercise.targetReps
        weightKg = exercise.targetWeightKg
      }
      weightInput = WeightFormatting.displayText(kg: weightKg, system: measurementSystem)
      onDraftValues?(max(1, reps), max(0, weightKg))
    }
  }

  private var repsText: Binding<String> {
    Binding(
      get: { "\(max(0, reps))" },
      set: { raw in
        reps = min(999, max(0, Int(raw.filter(\.isNumber)) ?? 0))
        onDraftValues?(max(1, reps), max(0, weightKg))
      }
    )
  }

  private var weightText: Binding<String> {
    Binding(
      get: { weightInput },
      set: { raw in
        weightInput = raw
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        let filtered = normalized.filter { $0.isNumber || $0 == "." }
        guard let display = Double(filtered) else { return }
        weightKg = WeightFormatting.kgValue(
          display: min(999, max(0, display)),
          system: measurementSystem
        )
        onDraftValues?(max(1, reps), max(0, weightKg))
      }
    )
  }
}

struct ExerciseCard: View {
  let exercise: ExerciseTemplate
  let completedSets: Int
  var loggedEntries: [SetEntry] = []
  /// This card owns the in-progress rest — button stays tappable to reopen the sheet.
  var ownsRest: Bool
  /// Live countdown when `ownsRest` (`DONE` at zero).
  var restCountdown: String?
  var isOtherRestActive: Bool
  var startsExpanded: Bool = false
  /// Preview (Home push): expand/edit only — no Log Set / complete-set taps.
  var showsLogActions: Bool = true
  /// Focused session: set table stays, Log Set lives on the glass dock.
  var hidesBottomLogButton: Bool = false
  var largeExerciseTitle: Bool = false
  /// Focused session: table stays open, no expand chevron.
  var locksExpanded: Bool = false
  /// Non-nil when this exercise is half of a superset pair — shows a pill above the title.
  var supersetLabel: String? = nil
  var onLogSet: (_ reps: Int, _ weightKg: Double) -> Void
  var onToggleSet: (_ index: Int, _ reps: Int, _ weightKg: Double) -> Void
  var onRemoveSet: (_ index: Int) -> Void = { _ in }
  var onApplyToAllSets: (_ reps: Int, _ weightKg: Double) -> Void = { _, _ in }
  /// Routine preview only. Removes the whole exercise from the routine.
  var onDeleteExercise: (() -> Void)? = nil
  var onSave: (ExerciseTemplate) -> Void
  var onDraftValues: ((_ reps: Int, _ weightKg: Double) -> Void)? = nil

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var repsBySet: [Int] = []
  @State private var weightKgBySet: [Double] = []
  @State private var weightInput: [String] = []
  @State private var showRestPicker = false
  @State private var applySourceSet: Int?
  @State private var isExpandedOverride: Bool?
  @State private var nameDraft = ""
  @FocusState private var nameFocused: Bool

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }
  private var allDone: Bool { completedSets >= exercise.targetSets }
  private var canLog: Bool { !isOtherRestActive && !allDone }
  private var isRestCounting: Bool {
    ownsRest && restCountdown != nil && restCountdown != "DONE"
  }
  private var activeSetIndex: Int { min(completedSets, max(exercise.targetSets - 1, 0)) }
  private var fieldFill: Color { Color(white: 0.2) }
  private var isExpanded: Bool { locksExpanded || (isExpandedOverride ?? startsExpanded) }
  private var exerciseTitleFont: Font {
    if largeExerciseTitle { return .qsScaled(size: 48, weight: .heavy) }
    if !showsLogActions { return .qsScaled(size: 32, weight: .bold) }
    return .title3.bold()
  }
  private var allowsNameEdit: Bool { !showsLogActions && !locksExpanded }

  /// After rest ends (or is skipped), a logged set shows a check instead of its number.
  /// While that set is still counting down, keep the number.
  private func setIsConfirmed(_ index: Int) -> Bool {
    guard index < completedSets else { return false }
    if isRestCounting && index == completedSets - 1 { return false }
    return true
  }

  @ViewBuilder
  private func setMark(index: Int, numberSize: CGFloat, collapsed: Bool) -> some View {
    let confirmed = setIsConfirmed(index)
    let numberColor: Color = collapsed
      ? (index < completedSets ? .white : .black)
      : .white
    Group {
      if confirmed {
        Image(systemName: "checkmark")
          .font(.system(size: collapsed ? 11 : 16, weight: .bold))
          .foregroundStyle(.white)
      } else {
        Text("\(index + 1)")
          .font(.qsNumber(numberSize))
          .foregroundStyle(numberColor)
      }
    }
    .animation(.spring(response: 0.34, dampingFraction: 0.86), value: confirmed)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: isExpanded ? 24 : 16) {
      headerRow

      if isExpanded {
        expandedBody
          .transition(expandTransition)
      } else {
        collapsedBottomRow
          .transition(collapseTransition)
      }
    }
    .padding(16)
    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .padding(.vertical, locksExpanded ? 0 : 8)
    .onAppear {
      syncDrafts()
      emitDraft()
      nameDraft = exercise.name
    }
    .onChange(of: exercise.name) { _, name in
      guard !nameFocused else { return }
      nameDraft = name
    }
    .onChange(of: exercise.targetSets) { _, _ in syncDrafts() }
    .onChange(of: loggedEntries) { _, _ in syncDrafts(preservingEdits: true) }
    .onChange(of: startsExpanded) { _, shouldExpand in
      guard !shouldExpand, allDone else { return }
      withAnimation(cardSpring) { isExpandedOverride = false }
    }
    .sheet(isPresented: $showRestPicker) {
      RestDurationPickerSheet(seconds: exercise.restSeconds) { value in
        var updated = exercise
        updated.restSeconds = value
        onSave(updated)
      }
    }
  }

  private var cardSpring: Animation {
    .spring(response: 0.34, dampingFraction: 0.86)
  }

  private var expandTransition: AnyTransition {
    .asymmetric(
      insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
      removal: .opacity
    )
  }

  private var collapseTransition: AnyTransition {
    .asymmetric(
      insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
      removal: .opacity
    )
  }

  @ViewBuilder
  private var headerRow: some View {
    if locksExpanded {
      VStack(alignment: .leading, spacing: 8) {
        if let supersetLabel {
          HStack(spacing: 5) {
            Image(systemName: "link")
              .font(.caption2.weight(.black))
            Text(supersetLabel)
              .font(.caption.bold())
              .tracking(0.8)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
          }
          .foregroundStyle(Color.brand)
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(Color.brand.opacity(0.14), in: Capsule())
        }
        Text(exercise.name)
          .font(exerciseTitleFont)
          .foregroundStyle(.white)
          .lineLimit(2)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    } else {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .center, spacing: 10) {
          exerciseTitle

          Button(action: toggleExpanded) {
            HStack(alignment: .center, spacing: 10) {
              if !isExpanded {
                collapsedSetsIndicator
                  .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
              }

              Image(systemName: "chevron.down")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(isExpanded ? "Collapse \(exercise.name)" : "Expand \(exercise.name)")
        }

        if allowsNameEdit, nameFocused, !nameSuggestions.isEmpty {
          nameSuggestionList
            .frame(maxHeight: nameSuggestionPeekHeight, alignment: .top)
            .clipped()
        }
      }
    }
  }

  @ViewBuilder
  private var exerciseTitle: some View {
    if allowsNameEdit {
      TextField("Exercise name", text: $nameDraft)
        .font(exerciseTitleFont)
        .foregroundStyle(.white)
        .padding(.horizontal, nameFocused ? 12 : 0)
        .padding(.vertical, nameFocused ? 8 : 0)
        .background {
          if nameFocused {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(Color(white: 0.22))
          }
        }
        .focused($nameFocused)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit { commitName() }
        .onChange(of: nameFocused) { _, focused in
          if !focused { commitName() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      Text(exercise.name)
        .font(exerciseTitleFont)
        .foregroundStyle(.white)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var nameSuggestions: [String] {
    ExerciseCatalog.suggestions(for: nameDraft)
  }

  private var isNameSuggestionPeek: Bool {
    nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var nameSuggestionPeekHeight: CGFloat {
    isNameSuggestionPeek ? 56 : 280
  }

  private var nameSuggestionList: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(nameSuggestions, id: \.self) { name in
        Button {
          nameDraft = name
          commitName()
          nameFocused = false
        } label: {
          Text(name)
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)

        if name != nameSuggestions.last {
          Divider().background(Color.white.opacity(0.08))
        }
      }
    }
    .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(alignment: .bottom) {
      if isNameSuggestionPeek {
        LinearGradient(
          colors: [.clear, Color(white: 0.18)],
          startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: 18)
        .clipShape(
          UnevenRoundedRectangle(
            bottomLeadingRadius: 10,
            bottomTrailingRadius: 10
          )
        )
        .allowsHitTesting(false)
      }
    }
  }

  private func commitName() {
    let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      nameDraft = exercise.name
      return
    }
    guard trimmed != exercise.name else { return }
    var updated = exercise
    updated.name = trimmed
    onSave(updated)
  }

  private var expandedBody: some View {
    VStack(alignment: .leading, spacing: 8) {
      setTable
      addSetButton
      restTimerRow
        .padding(.top, 8)
      if let onDeleteExercise {
        deleteExerciseButton(action: onDeleteExercise)
      }
      if showsLogActions && !hidesBottomLogButton {
        bottomAction
          .padding(.top, 24)
      }
    }
  }

  private var collapsedSetsIndicator: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("SETS")
        .font(.caption2.bold())
        .tracking(0.8)
        .foregroundStyle(.secondary)
      HStack(spacing: 4) {
        ForEach(0..<setCount, id: \.self) { index in
          let done = index < completedSets
          setMark(index: index, numberSize: done ? 11 : 12, collapsed: true)
            .frame(width: 22, height: 22)
            .background(done ? Color.brand : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
      }
    }
  }

  private var collapsedBottomRow: some View {
    HStack(alignment: .center, spacing: 12) {
      if showsLogActions {
        collapsedActionButton
      }
      Spacer(minLength: 8)
      collapsedMetrics
        .contentShape(Rectangle())
        .onTapGesture { toggleExpanded() }
    }
  }

  @ViewBuilder
  private var collapsedActionButton: some View {
    if allDone && !ownsRest {
      collapsedPill(title: "Completed", enabled: false)
    } else if isRestCounting {
      Button {
        logFromCollapsed()
      } label: {
        Text(restCountdown ?? "DONE")
          .qsNumberFont(15)
          .monospacedDigit()
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color.brand)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      }
      .buttonStyle(.plain)
    } else {
      Button {
        logFromCollapsed()
      } label: {
        Text("Log Set")
          .font(.body.weight(.heavy))
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color.brand.opacity(canLog ? 1 : 0.35))
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      }
      .buttonStyle(.plain)
      .disabled(!canLog)
    }
  }

  private func logFromCollapsed() {
    isExpandedOverride = false
    let entry = values(at: activeSetIndex)
    onLogSet(entry.reps, entry.weightKg)
  }

  private func collapsedPill(title: String, enabled: Bool) -> some View {
    Text(title)
      .font(.body.weight(.heavy))
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(Color.brand.opacity(enabled ? 1 : 0.7))
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }

  private var collapsedMetrics: some View {
    let entry = values(at: activeSetIndex)
    return HStack(alignment: .top, spacing: 18) {
      collapsedMetric("REPS", "\(entry.reps)")
      collapsedMetric(measurementSystem.weightLabel, WeightFormatting.displayText(kg: entry.weightKg, system: measurementSystem))
      collapsedMetric("REST", "\(exercise.restSeconds)s")
    }
  }

  private func collapsedMetric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(.caption2.bold())
        .tracking(0.7)
        .foregroundStyle(.secondary)
      Text(value)
        .qsNumberFont(22)
        .foregroundStyle(.white)
    }
  }

  private func toggleExpanded() {
    if isExpanded && !showsLogActions {
      let values = values(at: 0)
      var updated = exercise
      updated.targetReps = values.reps
      updated.targetWeightKg = values.weightKg
      onSave(updated)
    }
    withAnimation(cardSpring) {
      isExpandedOverride = !isExpanded
    }
  }

  // MARK: Table

  private var setTable: some View {
    VStack(spacing: 8) {
      HStack(spacing: 8) {
        columnHeader("SET", width: 44)
        columnHeader("REPS")
        columnHeader(measurementSystem.weightLabel)
      }

      List {
        ForEach(tableRowIDs, id: \.self) { row in
          switch row {
          case .set(let index):
            setRow(index: index)
              .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
              .listRowSeparator(.hidden)
              .listRowBackground(Color.clear)
              .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if exercise.targetSets > 1 {
                  Button(role: .destructive) {
                    removeSet(at: index)
                  } label: {
                    Label("Delete", systemImage: "trash")
                  }
                }
              }
          case .apply(let index):
            ApplyToAllSetsButton {
              applyToAllSets(from: index)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
          }
        }
      }
      .listStyle(.plain)
      .scrollDisabled(true)
      .scrollContentBackground(.hidden)
      .environment(\.defaultMinListRowHeight, 36)
      .frame(height: tableHeight)
      .animation(.easeInOut(duration: 0.2), value: applySourceSet)
    }
  }

  private enum TableRow: Hashable {
    case set(Int)
    case apply(Int)
  }

  private var setCount: Int { max(exercise.targetSets, 1) }

  private var tableRowIDs: [TableRow] {
    var rows: [TableRow] = []
    for index in 0..<setCount {
      rows.append(.set(index))
      if applySourceSet == index {
        rows.append(.apply(index))
      }
    }
    return rows
  }

  private var tableHeight: CGFloat {
    CGFloat(setCount) * 56 + (applySourceSet == nil ? 0 : 36)
  }

  private func columnHeader(_ title: String, width: CGFloat? = nil) -> some View {
    Text(title)
      .font(.caption.bold())
      .tracking(0.8)
      .foregroundStyle(.secondary)
      .frame(width: width, alignment: .center)
      .frame(maxWidth: width == nil ? .infinity : nil)
  }

  private func setRow(index: Int) -> some View {
    let done = index < completedSets
    let isActive = !allDone && index == activeSetIndex
    return HStack(spacing: 8) {
      Group {
        if showsLogActions {
          Button {
            let values = values(at: index)
            onToggleSet(index, values.reps, values.weightKg)
          } label: {
            setMark(index: index, numberSize: 14, collapsed: false)
              .frame(width: 44, height: 44)
              .background(done ? Color.brand : fieldFill)
              .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                  .strokeBorder(isActive ? Color.white : Color.clear, lineWidth: 1.5)
              }
          }
          .buttonStyle(.plain)
        } else {
          Text("\(index + 1)")
            .qsNumberFont(14)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(fieldFill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
      }
      .accessibilityLabel(done ? "Set \(index + 1) completed" : "Set \(index + 1)")

      numberField(
        text: repsText(at: index),
        keyboard: .numberPad
      )
      numberField(
        text: weightText(at: index),
        keyboard: .decimalPad
      )
    }
  }

  private func numberField(text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    NumberPadTextField(text: text, keyboard: keyboard)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 22)
      .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var addSetButton: some View {
    HStack(spacing: 8) {
      Color.clear.frame(width: 44, height: 1)
      Color.clear.frame(maxWidth: .infinity)
      QSGlassButton(
        title: "Add Set",
        systemImage: "plus",
        tint: fieldFill,
        ink: .white
      ) {
        addSet()
      }
      .disabled(exercise.targetSets >= 20)
    }
  }

  private func deleteExerciseButton(action: @escaping () -> Void) -> some View {
    HStack {
      Button(action: action) {
        Image(systemName: "trash")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 32, height: 32)
          .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Delete exercise")
      Spacer(minLength: 0)
    }
  }

  private var restTimerRow: some View {
    HStack(alignment: .center, spacing: 8) {
      Image(systemName: "stopwatch.fill")
        .font(.body.weight(.bold))
        .foregroundStyle(Color.brand)
        .frame(width: 22, height: 22, alignment: .center)
      Text("Rest timer")
        .font(.body.bold())
        .foregroundStyle(.white)
      Spacer(minLength: 8)
      Button {
        showRestPicker = true
      } label: {
        Text("\(exercise.restSeconds)s")
          .qsNumberFont(15)
          .foregroundStyle(.white)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(Color(white: 0.24), in: Capsule())
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  @ViewBuilder
  private var bottomAction: some View {
    if allDone && !ownsRest {
      completedBadge
    } else if isRestCounting {
      restActionButton
    } else {
      logSetButton
    }
  }

  private var logSetButton: some View {
    QSGlassButton(
      title: "Log Set",
      systemImage: "play.fill",
      tint: .white,
      ink: canLog ? Color.brand : Color.brand.opacity(0.35)
    ) {
      let values = values(at: activeSetIndex)
      onLogSet(values.reps, values.weightKg)
    }
    .disabled(!canLog)
  }

  private var restActionButton: some View {
    QSGlassButton(
      title: restCountdown ?? "DONE",
      systemImage: "timer",
      tint: Color.brand,
      ink: .white
    ) {
      let values = values(at: activeSetIndex)
      onLogSet(values.reps, values.weightKg)
    }
  }

  private var completedBadge: some View {
    HStack(alignment: .center, spacing: 8) {
      Image(systemName: "checkmark")
      Text("Completed")
    }
    .qsFont(20, weight: .black)
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity)
    .frame(minHeight: 56)
    .background(Color.brand)
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25)
        .frame(height: 6)
    }
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  // MARK: Drafts

  private func syncDrafts(preservingEdits: Bool = false) {
    let count = max(exercise.targetSets, 1)
    var reps = repsBySet
    var weights = weightKgBySet
    while reps.count < count {
      reps.append(reps.last ?? exercise.targetReps)
    }
    while weights.count < count {
      weights.append(weights.last ?? exercise.targetWeightKg)
    }
    if reps.count > count { reps = Array(reps.prefix(count)) }
    if weights.count > count { weights = Array(weights.prefix(count)) }

    if !preservingEdits || repsBySet.isEmpty {
      for i in 0..<count {
        if i < loggedEntries.count {
          reps[i] = loggedEntries[i].reps
          weights[i] = loggedEntries[i].weightKg
        } else if repsBySet.isEmpty {
          reps[i] = exercise.targetReps
          weights[i] = exercise.targetWeightKg
        }
      }
    } else {
      for i in 0..<min(loggedEntries.count, count) {
        reps[i] = loggedEntries[i].reps
        weights[i] = loggedEntries[i].weightKg
      }
    }
    repsBySet = reps
    weightKgBySet = weights
    if weightInput.count != count || !preservingEdits {
      weightInput = weights.map { WeightFormatting.displayText(kg: $0, system: measurementSystem) }
    } else {
      while weightInput.count < count {
        weightInput.append(WeightFormatting.displayText(kg: weights[weightInput.count], system: measurementSystem))
      }
      if weightInput.count > count { weightInput = Array(weightInput.prefix(count)) }
    }
  }

  private func addSet() {
    var updated = exercise
    updated.targetSets = min(20, exercise.targetSets + 1)
    let lastReps = repsBySet.last ?? exercise.targetReps
    let lastWeight = weightKgBySet.last ?? exercise.targetWeightKg
    updated.targetReps = lastReps
    updated.targetWeightKg = lastWeight
    onSave(updated)
  }

  private func removeSet(at index: Int) {
    guard exercise.targetSets > 1 else { return }
    if repsBySet.indices.contains(index) { repsBySet.remove(at: index) }
    if weightKgBySet.indices.contains(index) { weightKgBySet.remove(at: index) }
    if weightInput.indices.contains(index) { weightInput.remove(at: index) }
    if applySourceSet == index {
      applySourceSet = nil
    } else if let source = applySourceSet, source > index {
      applySourceSet = source - 1
    }
    onRemoveSet(index)
  }

  private func noteEditedSet(_ index: Int) {
    guard setCount > 1 else {
      applySourceSet = nil
      return
    }
    let source = values(at: index)
    let differs = (0..<setCount).contains { other in
      guard other != index else { return false }
      let value = values(at: other)
      return value.reps != source.reps || abs(value.weightKg - source.weightKg) > 0.05
    }
    applySourceSet = differs ? index : nil
  }

  private func applyToAllSets(from index: Int) {
    let source = values(at: index)
    ensureDraftCapacity()
    for i in 0..<setCount {
      if repsBySet.indices.contains(i) { repsBySet[i] = source.reps }
      if weightKgBySet.indices.contains(i) { weightKgBySet[i] = source.weightKg }
      if weightInput.indices.contains(i) {
        weightInput[i] = WeightFormatting.displayText(kg: source.weightKg, system: measurementSystem)
      }
    }
    var updated = exercise
    updated.targetReps = source.reps
    updated.targetWeightKg = source.weightKg
    onSave(updated)
    onApplyToAllSets(source.reps, source.weightKg)
    applySourceSet = nil
    emitDraft()
  }

  private func values(at index: Int) -> (reps: Int, weightKg: Double) {
    let reps = repsBySet.indices.contains(index) ? repsBySet[index] : exercise.targetReps
    let kg = weightKgBySet.indices.contains(index) ? weightKgBySet[index] : exercise.targetWeightKg
    return (max(1, reps), max(0, kg))
  }

  private func repsText(at index: Int) -> Binding<String> {
    Binding(
      get: {
        let value = repsBySet.indices.contains(index) ? repsBySet[index] : exercise.targetReps
        return "\(value)"
      },
      set: { raw in
        let parsed = Int(raw.filter(\.isNumber)) ?? 0
        ensureDraftCapacity()
        if repsBySet.indices.contains(index) {
          repsBySet[index] = min(999, max(0, parsed))
        }
        noteEditedSet(index)
        emitDraft()
      }
    )
  }

  private func weightText(at index: Int) -> Binding<String> {
    Binding(
      get: {
        if weightInput.indices.contains(index) { return weightInput[index] }
        let kg = weightKgBySet.indices.contains(index) ? weightKgBySet[index] : exercise.targetWeightKg
        return WeightFormatting.displayText(kg: kg, system: measurementSystem)
      },
      set: { raw in
        ensureDraftCapacity()
        if weightInput.indices.contains(index) {
          weightInput[index] = raw
        }
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        let filtered = normalized.filter { $0.isNumber || $0 == "." }
        guard let display = Double(filtered) else { return }
        if weightKgBySet.indices.contains(index) {
          weightKgBySet[index] = WeightFormatting.kgValue(
            display: min(999, max(0, display)),
            system: measurementSystem
          )
        }
        noteEditedSet(index)
        emitDraft()
      }
    )
  }

  private func emitDraft() {
    let value = values(at: activeSetIndex)
    onDraftValues?(value.reps, value.weightKg)
  }

  private func ensureDraftCapacity() {
    if repsBySet.count < exercise.targetSets
      || weightKgBySet.count < exercise.targetSets
      || weightInput.count < exercise.targetSets {
      syncDrafts(preservingEdits: true)
    }
  }
}

/// Wheel picker for rest duration (native roulette).
struct RestDurationPickerSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var minutes: Int
  @State private var seconds: Int
  var onCommit: (Int) -> Void

  init(seconds total: Int, onCommit: @escaping (Int) -> Void) {
    let clamped = min(max(total, 5), 600)
    if [60, 90, 120].contains(clamped) {
      _minutes = State(initialValue: 0)
      _seconds = State(initialValue: clamped)
    } else {
      _minutes = State(initialValue: clamped / 60)
      _seconds = State(initialValue: (clamped % 60 / 5) * 5)
    }
    self.onCommit = onCommit
  }

  private var secondOptions: [Int] {
    Array(stride(from: 0, through: 55, by: 5)) + [60, 90, 120]
  }

  var body: some View {
    NavigationStack {
      HStack(spacing: 0) {
        Picker("Minutes", selection: $minutes) {
          ForEach(0...10, id: \.self) { value in
            Text("\(value) min").tag(value)
          }
        }
        .pickerStyle(.wheel)
        Picker("Seconds", selection: $seconds) {
          ForEach(secondOptions, id: \.self) { value in
            Text("\(value) sec").tag(value)
          }
        }
        .pickerStyle(.wheel)
      }
      .navigationTitle("Rest timer")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            let total = max(5, minutes * 60 + seconds)
            onCommit(min(total, 600))
            dismiss()
          }
        }
      }
    }
    .presentationDetents([.height(280)])
    .presentationDragIndicator(.visible)
    .preferredColorScheme(.dark)
  }
}

/// Native rest sheet (Home) / compact in-session panel.
/// Background follows heart-rate zone when available (same palette as Watch rest).
struct RestSheet: View {
  @Bindable var timer: RestTimerManager
  var showsAdjustButtons: Bool = false
  var compact: Bool = false
  var zone: HeartRateZone? = nil
  /// Shoves labels/timer/skip to the right so a Pokémon card can sit on the left.
  var leadingReserve: CGFloat = 0
  var restSeconds: Int = 0
  var allSetsDone: Bool = false
  var onAdjust: (TimeInterval) -> Void = { _ in }
  var onSkip: () -> Void
  var onLogSet: () -> Void = {}
  var onGoLift: () -> Void = {}
  var onClose: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var grabberDrag: CGFloat = 0

  private var resolvedZone: HeartRateZone? { hkManager.heartRateZone ?? zone }
  private var fill: Color { resolvedZone?.restColor ?? .brand }
  private var ink: Color { resolvedZone?.usesDarkForeground == true ? .black : .white }
  private var onWhite: Color { resolvedZone?.onWhiteFill ?? .black }

  private enum Phase: Equatable {
    case idle, resting, finished
  }

  private var phase: Phase {
    if timer.isActive { return .resting }
    if timer.isFinished { return .finished }
    return .idle
  }

  private var statusLabel: String {
    switch phase {
    case .idle: return compact ? "REST" : "RESTING"
    case .resting: return "RESTING"
    case .finished: return "DONE"
    }
  }

  private var timeLabel: String {
    switch phase {
    case .idle:
      let total = max(0, restSeconds)
      return String(format: "%d:%02d", total / 60, total % 60)
    case .resting:
      return timer.formattedTime
    case .finished:
      return "0:00"
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      if compact {
        Capsule()
          .fill(ink.opacity(0.35))
          .frame(width: 36, height: 5)
          .padding(.top, 8)
          .padding(.bottom, 2)
          .frame(maxWidth: .infinity)
          .contentShape(Rectangle())
          .gesture(grabberDismiss)
      }

      HStack {
        Spacer()
        Text(statusLabel)
          .font(compact ? .caption.weight(.heavy) : .subheadline.weight(.heavy))
          .tracking(1.5)
          .foregroundStyle(ink)
        Spacer()
      }
      .overlay(alignment: .trailing) {
        Button(action: onClose) {
          Image(systemName: "xmark")
            .font(compact ? .caption.bold() : .body.bold())
            .foregroundStyle(ink)
            .frame(width: compact ? 30 : 36, height: compact ? 30 : 36)
            .background(ink.opacity(0.16))
            .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
      }
      .padding(.top, compact ? 2 : 8)
      .padding(.bottom, compact ? 0 : 4)

      Text(timeLabel)
        .qsNumberFont(compact ? 56 : 88, weight: .black)
        .fontWidth(.compressed)
        .monospacedDigit()
        .foregroundStyle(ink)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: timeLabel)
        .minimumScaleFactor(0.5)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, compact ? 10 : (showsAdjustButtons ? 14 : 16))
        .debugHeartRateZoneControl(hkManager)

      if showsAdjustButtons {
        HStack(spacing: 12) {
          adjustButton(title: "– 30", delta: -30)
          adjustButton(title: "+ 30", delta: 30)
        }
        .padding(.bottom, 16)
      }

      if compact {
        compactAction
      } else {
        Button(action: onSkip) {
          Label("Skip Rest", systemImage: "forward.fill")
            .font(.headline.weight(.bold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: 20))
        .buttonSizing(.flexible)
        .controlSize(.large)
        .tint((resolvedZone?.usesDarkForeground == true) ? Color.black : Color.white)
        .foregroundStyle(fill)
      }
    }
    .padding(.leading, 16 + leadingReserve)
    .padding(.trailing, 16)
    .padding(.top, compact ? 0 : 4)
    .padding(.bottom, compact ? 14 : 8)
    .safeAreaPadding(.bottom, compact ? 0 : 4)
    .frame(maxWidth: .infinity)
    .background(fill, in: RoundedRectangle(cornerRadius: compact ? 28 : 0, style: .continuous))
    .offset(y: max(0, grabberDrag))
    .animation(.easeInOut(duration: 0.25), value: zone)
    .animation(.easeInOut(duration: 0.2), value: phase)
    .task(id: timer.isFinished) {
      guard compact, timer.isFinished else { return }
      try? await Task.sleep(for: .seconds(1.5))
      guard timer.isFinished else { return }
      onGoLift()
    }
  }

  @ViewBuilder
  private var compactAction: some View {
    switch phase {
    case .idle:
      if allSetsDone {
        compactFilledLabel("Completed", systemImage: "checkmark")
      } else {
        Button(action: onLogSet) {
          compactFilledLabel("Log Set", systemImage: "dumbbell.fill")
        }
        .buttonStyle(.plain)
      }
    case .resting:
      Button(action: onSkip) {
        Text("Skip Rest")
          .font(.subheadline.bold())
          .foregroundStyle(ink)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 12)
          .overlay {
            RoundedRectangle(cornerRadius: 12)
              .strokeBorder(ink, lineWidth: 1.5)
          }
      }
      .buttonStyle(.plain)
    case .finished:
      Button(action: onGoLift) {
        compactFilledLabel("GO LIFT")
          .fontWidth(.compressed)
      }
      .buttonStyle(.plain)
    }
  }

  private func compactFilledLabel(_ title: String, systemImage: String? = nil) -> some View {
    HStack(alignment: .center, spacing: 8) {
      if let systemImage {
        Image(systemName: systemImage)
      }
      Text(title)
    }
    .font(.subheadline.weight(.black))
    .foregroundStyle(onWhite)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 12)
    .background(.white)
    .clipShape(RoundedRectangle(cornerRadius: 12))
  }

  private var grabberDismiss: some Gesture {
    DragGesture(minimumDistance: 8)
      .onChanged { grabberDrag = max(0, $0.translation.height) }
      .onEnded { value in
        let shouldClose = value.translation.height > 56
          || value.predictedEndTranslation.height > 140
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
          grabberDrag = 0
        }
        if shouldClose { onClose() }
      }
  }

  private func adjustButton(title: String, delta: TimeInterval) -> some View {
    Button {
      onAdjust(delta)
    } label: {
      Text(title)
        .font(.headline.bold())
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .overlay {
          RoundedRectangle(cornerRadius: 12)
            .strokeBorder(ink, lineWidth: 1.5)
        }
    }
    .buttonStyle(.plain)
    .disabled(!timer.isActive)
    .opacity(timer.isActive ? 1 : 0.4)
  }
}

/// Interactive pop from the leading edge. The workout screen is an overlay (not a
/// pushed NavigationStack page), so UIKit's `UIScreenEdgePanGestureRecognizer`
/// is what actually gives the system back-swipe.
private struct ScreenEdgeBackGesture: UIViewRepresentable {
  var isEnabled: Bool
  var onChanged: (CGFloat, CGFloat) -> Void
  var onEnded: (_ translation: CGFloat, _ velocity: CGFloat, _ pageWidth: CGFloat) -> Void
  var onCancelled: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(
      isEnabled: isEnabled,
      onChanged: onChanged,
      onEnded: onEnded,
      onCancelled: onCancelled
    )
  }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    view.backgroundColor = .clear
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    context.coordinator.isEnabled = isEnabled
    context.coordinator.onChanged = onChanged
    context.coordinator.onEnded = onEnded
    context.coordinator.onCancelled = onCancelled
    DispatchQueue.main.async {
      context.coordinator.install(from: uiView)
    }
  }

  static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
    coordinator.uninstall()
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    var isEnabled: Bool
    var onChanged: (CGFloat, CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat, CGFloat) -> Void
    var onCancelled: () -> Void
    private weak var host: UIView?
    private var recognizer: UIScreenEdgePanGestureRecognizer?

    init(
      isEnabled: Bool,
      onChanged: @escaping (CGFloat, CGFloat) -> Void,
      onEnded: @escaping (CGFloat, CGFloat, CGFloat) -> Void,
      onCancelled: @escaping () -> Void
    ) {
      self.isEnabled = isEnabled
      self.onChanged = onChanged
      self.onEnded = onEnded
      self.onCancelled = onCancelled
    }

    func install(from probe: UIView) {
      guard isEnabled else {
        uninstall()
        return
      }
      guard let window = probe.window else { return }
      if host !== window {
        uninstall()
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle))
        pan.edges = .left
        pan.delegate = self
        window.addGestureRecognizer(pan)
        recognizer = pan
        host = window
      }
      recognizer?.isEnabled = true
    }

    func uninstall() {
      if let recognizer, let host {
        host.removeGestureRecognizer(recognizer)
      }
      recognizer = nil
      host = nil
    }

    @objc func handle(_ gesture: UIScreenEdgePanGestureRecognizer) {
      let translation = max(0, gesture.translation(in: gesture.view).x)
      let velocity = gesture.velocity(in: gesture.view).x
      let width = gesture.view?.bounds.width ?? 390
      switch gesture.state {
      case .began, .changed:
        onChanged(translation, width)
      case .ended:
        onEnded(translation, velocity, width)
      default:
        onCancelled()
      }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      isEnabled
    }
  }
}

/// SwiftUI `.lineSpacing` won't go negative on iOS, so wrap with Core Text
/// and stack lines at -8. Size still tracks Dynamic Type.
/// Tap to rename when `onRename` is set (focused session).
private struct SessionSupersetTag: View {
  var text: String

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: "link")
        .font(.caption2.weight(.black))
      Text(text)
        .font(.caption.bold())
        .tracking(0.8)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
    .foregroundStyle(Color.brand)
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background {
      Capsule()
        .fill(Color.brand.opacity(0.14))
        .overlay {
          Capsule().fill(Color.white.opacity(0.4))
        }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(text)
  }
}

private struct SessionExerciseTitle: View {
  var name: String
  var onRename: ((String) -> Void)? = nil

  @ScaledMetric(relativeTo: .title) private var size: CGFloat = 32
  @State private var width: CGFloat = 0
  @State private var isEditing = false
  @State private var draft = ""
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      if isEditing, onRename != nil {
        TextField("Exercise name", text: $draft)
          .font(.system(size: size, weight: .bold).leading(.tight))
          .multilineTextAlignment(.center)
          .foregroundStyle(.white)
          .focused($focused)
          .submitLabel(.done)
          .onSubmit { commitRename() }
          .onChange(of: focused) { _, isFocused in
            if !isFocused { commitRename() }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      } else {
        titleLabel
          .contentShape(Rectangle())
          .onTapGesture {
            guard onRename != nil else { return }
            draft = name
            isEditing = true
            focused = true
          }
      }
    }
    .onChange(of: name) { _, newName in
      guard !isEditing else { return }
      draft = newName
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(name)
    .accessibilityAddTraits(onRename == nil ? [] : .isButton)
    .accessibilityHint(onRename == nil ? "" : "Double tap to rename")
  }

  private var titleLabel: some View {
    let lines = width < 8
      ? [name]
      : Self.wrappedLines(name, width: width, size: size, limit: 2)
    return VStack(alignment: .center, spacing: -8) {
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
        Text(line)
          .font(.system(size: size, weight: .bold).leading(.tight))
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity)
      }
    }
    .foregroundStyle(.white)
    .background {
      GeometryReader { geo in
        Color.clear.preference(key: SessionExerciseTitleWidthKey.self, value: geo.size.width)
      }
    }
    .onPreferenceChange(SessionExerciseTitleWidthKey.self) { width = $0 }
  }

  private func commitRename() {
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    isEditing = false
    focused = false
    guard let onRename else { return }
    if trimmed.isEmpty {
      draft = name
      return
    }
    guard trimmed != name else { return }
    onRename(trimmed)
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

private struct SessionExerciseTitleWidthKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = max(value, nextValue())
  }
}

#if DEBUG
private enum WorkoutSessionPreviewData {
  static let routine = WorkoutRoutine(
    name: "Legs",
    exercises: [
      ExerciseTemplate(name: "Incline Bench Press with Barbells", targetSets: 3, targetReps: 10, targetWeightKg: 60, restSeconds: 90),
      ExerciseTemplate(name: "RDL", targetSets: 3, targetReps: 10, targetWeightKg: 16, restSeconds: 90),
      ExerciseTemplate(name: "Leg Press", targetSets: 3, targetReps: 12, targetWeightKg: 80, restSeconds: 90),
      ExerciseTemplate(name: "Walking Lunge", targetSets: 3, targetReps: 12, targetWeightKg: 16, restSeconds: 60),
      ExerciseTemplate(name: "Overhead Press", targetSets: 3, targetReps: 8, targetWeightKg: 20, restSeconds: 90),
    ]
  )
}

#Preview("Session") {
  let routine = WorkoutSessionPreviewData.routine
  let store = WorkoutStore(previewRoutine: routine)
  return WorkoutSessionView(
    routine: routine,
    initiallyStarted: true,
    onBegin: {},
    onEnd: {},
    onFinish: { _ in },
    onComplete: {}
  )
  .environment(store)
  .environmentObject(HealthKitManager())
}
#endif
