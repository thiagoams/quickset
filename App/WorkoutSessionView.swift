import SwiftUI
import UIKit

extension View {
  /// Asked before a workout stops. The likely answer is the one in color: with sets left the
  /// tap was probably a slip, with all of them done it is time to save, and nobody throws
  /// that away.
  func endWorkoutAlert(
    isPresented: Binding<Bool>,
    doneSets: Int,
    totalSets: Int,
    onEnd: @escaping () -> Void,
    onDiscard: (() -> Void)?
  ) -> some View {
    let isComplete = totalSets > 0 && doneSets >= totalSets
    return alert(isComplete ? "Finish workout?" : "End workout early?", isPresented: isPresented) {
      if isComplete {
        Button("Finish and save", action: onEnd)
          .keyboardShortcut(.defaultAction)
        Button("Not yet", role: .cancel) {}
      } else {
        Button("End and save", action: onEnd)
        if let onDiscard {
          Button("Discard workout", role: .destructive, action: onDiscard)
        }
        Button("Keep going", role: .cancel) {}
          .keyboardShortcut(.defaultAction)
      }
    } message: {
      Text(isComplete ? "All \(totalSets) sets done." : "\(doneSets) of \(totalSets) sets done.")
    }
  }
}

struct WorkoutSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  /// Fresh start from Home / Watch — play LET'S LIFT even though the card appears already live.
  var announceStart: Bool = false
  /// False while this screen is kept alive under Home (active session, UI hidden).
  var isForeground: Bool = true
  var onBegin: () -> Void
  var onEnd: () -> Void
  /// Throws the workout away. Without it, the question doesn't offer that.
  var onDiscard: (() -> Void)?
  var onFinish: (_ didStart: Bool) -> Void
  var onComplete: () -> Void
  /// The finish screen has just covered the workout.
  var onFinishCovered: () -> Void
  var onInteractiveDismissProgress: (CGFloat) -> Void = { _ in }
  var onInteractiveDismissEnd: (_ shouldDismiss: Bool) -> Void = { _ in }
  let showsBackButton: Bool

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @AppStorage(AppPreferenceKey.intelligentRestEnabled) private var intelligentRestEnabled = false
  @AppStorage(AppPreferenceKey.workoutSessionStyle) private var workoutSessionStyleRaw = WorkoutSessionStyle.bensoleta.rawValue
  @State private var isStarted: Bool
  @State private var restTimer = RestTimerManager()
  @State private var sessionStartedAt: Date?
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var lastAppliedCountsSentAt = Date.distantPast
  /// The last message from the Watch. Each one comes twice, and says it all, so an older
  /// one has nothing to add.
  @State private var lastReceivedSentAt = Date.distantPast
  /// When the numbers of an exercise were last changed by hand, here or on the Watch.
  @State private var numbersChangedAt: [UUID: Date] = [:]
  /// Last change made here, until the Watch knows about it.
  @State private var numbersChange: Date?
  @State private var showRoutineForm = false
  @State private var showRestSheet = false
  @State private var showStartWorkoutAlert = false
  @State private var confirmEndSession = false
  @State private var pendingRestExercise: ExerciseTemplate?
  @State private var pendingRestReps: Int?
  @State private var pendingRestWeightKg: Double?
  @State private var pendingWarmup: SessionWarmupDraft?
  /// True when this phone started the current rest (sheet dismiss/skip may end it).
  @State private var phoneOwnsRest = false
  /// Exercise that owns the rest, whether started here or mirrored from Watch.
  @State private var activeRestExerciseId: UUID?
  /// Rest the Watch follows by heart rate. It has no countdown, so the rest timer
  /// stays idle while this is set.
  @State private var intelligentRound: IntelligentRestRound?
  /// Round started here that the Watch has not mentioned yet.
  @State private var unansweredRoundID: UUID?
  /// Last round settled on this phone (Go now, or "Time to lift" already shown). The
  /// Watch may still mention it in a message sent before it heard.
  @State private var settledRoundID: UUID?
  @State private var lastRoundSentAt = Date.distantPast
  /// Exercise bound to the persistent rest panel (stays after GO LIFT / idle Log Set).
  @State private var restSheetExerciseId: UUID?
  @State private var isCelebrating = false
  /// The finish screen hides all of the workout.
  @State private var isCovered = false
  @State private var finishStats: WorkoutFinishStats?
  @State private var workoutScene = CharacterArt.randomWorkoutScene()
  @State private var startSpeechToken = 0
  @State private var speechText = CharacterSpeechLine.start
  @State private var restPoseStartedAt: Date?
  @State private var restPose = CharacterArt.rest
  @State private var didAnnounceStart = false
  @State private var exercisePageIndex = 0
  @State private var sessionHeaderHeight: CGFloat = 110
  @State private var sessionPagerHeight: CGFloat = 280
  @State private var sessionFooterHeight: CGFloat = 190
  @State private var visibleExerciseID: UUID?
  /// Card open in the shipping exercise list. Tapping a title opens its card and
  /// closes the one that was open — one card at a time.
  @State private var expandedExerciseID: UUID?
  /// Fora a Fora cards open independently. Opening one leaves the others as they are.
  @State private var expandedExerciseIDs: Set<UUID> = []
  @State private var renamingExerciseID: UUID?
  @State private var renameDraft = ""
  @FocusState private var renameFocused: Bool
  @State private var exerciseScrollRequest: ExerciseScrollRequest?
  @State private var setDrafts: [UUID: SessionSetDraft] = [:]
  /// When the warmups of an exercise were last changed, here or on the Watch.
  @State private var warmupsChangedAt: [UUID: Date] = [:]
  @State private var warmupDrafts: [UUID: [SessionWarmupDraft]] = [:]
  @State private var undoStack: [WorkoutUndoAction] = []
  @State private var restExpansionRequest = 0
  @Namespace private var characterHero
  @State private var characterCardVisible = true
  @State private var hasWatch = PhoneSyncService.isWatchAvailable
  @State private var inlineRestCaption = RestTimerCopy.plain
  @State private var logSetGlobalFrame: CGRect = .zero
  @State private var exerciseViewportTop: CGFloat?
  @State private var exerciseViewportBottom: CGFloat?
  @State private var restKicker = RestTimerCopy.plain
  @State private var restKickerCount = 0
  @State private var nextRestEggAt = Int.random(in: 2...3)
  @State private var lastRestEgg: String?
  @State private var didSetInitialExerciseFocus = false
  /// Set targets being turned in BENSOLETA, saved to the routine a moment later.
  @State private var bensoletaPlan: BensoletaPlan?
  /// When the running rest was last turned, until the Watch knows about it.
  @State private var bensoletaRestChange: Date?

  private struct ExerciseScrollRequest: Equatable {
    let exerciseID: UUID
    let animated: Bool
    private let id = UUID()
  }

  private enum ExerciseScrollAnchor {
    case finish
  }

  private struct BensoletaPlan: Equatable {
    let exerciseID: UUID
    var sets: [SetTarget]
  }

  private enum WorkoutUndoAction {
    case addedSet(exerciseID: UUID, previousCount: Int)
    case addedWarmup(exerciseID: UUID, draftID: UUID)
    case activatedSet(exerciseID: UUID, entryID: UUID, warmupDraftID: UUID?)
    case deletedExercise(ExerciseTemplate, index: Int, partnerID: UUID?)

    var exerciseID: UUID {
      switch self {
      case let .addedSet(id, _), let .addedWarmup(id, _), let .activatedSet(id, _, _): return id
      case let .deletedExercise(exercise, _, _): return exercise.id
      }
    }
  }

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    announceStart: Bool = false,
    isForeground: Bool = true,
    onBegin: @escaping () -> Void,
    onEnd: @escaping () -> Void,
    onDiscard: (() -> Void)? = nil,
    onFinish: @escaping (_ didStart: Bool) -> Void,
    onComplete: @escaping () -> Void,
    onFinishCovered: @escaping () -> Void = {},
    onInteractiveDismissProgress: @escaping (CGFloat) -> Void = { _ in },
    onInteractiveDismissEnd: @escaping (_ shouldDismiss: Bool) -> Void = { _ in },
    showsBackButton: Bool = true
  ) {
    self.routine = routine
    self.initiallyStarted = initiallyStarted
    self.announceStart = announceStart
    self.isForeground = isForeground
    self.onBegin = onBegin
    self.onEnd = onEnd
    self.onDiscard = onDiscard
    self.onFinish = onFinish
    self.onComplete = onComplete
    self.onFinishCovered = onFinishCovered
    self.onInteractiveDismissProgress = onInteractiveDismissProgress
    self.onInteractiveDismissEnd = onInteractiveDismissEnd
    self.showsBackButton = showsBackButton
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

  private var exercises: [ExerciseTemplate] { currentRoutine.exercises }

  private var pagedExercises: [ExerciseTemplate] { exercises }

  private var currentPagedExercise: ExerciseTemplate? {
    guard pagedExercises.indices.contains(exercisePageIndex) else {
      return pagedExercises.first
    }
    return pagedExercises[exercisePageIndex]
  }

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  private var visibleExercise: ExerciseTemplate? {
    if usesClassicSession { return currentPagedExercise }
    if let visibleExerciseID, let exercise = exercises.first(where: { $0.id == visibleExerciseID }) {
      return exercise
    }
    return exercises.first { store.completedSets(for: $0) < $0.targetSets } ?? exercises.first
  }

  private var exerciseViewportHeight: CGFloat {
    guard let exerciseViewportTop, let exerciseViewportBottom else { return 0 }
    return max(0, exerciseViewportBottom - exerciseViewportTop)
  }

  private var nextIncompleteExercise: ExerciseTemplate? {
    guard let visibleExercise else { return nil }
    return nextIncompleteExercise(after: visibleExercise)
  }

  private func nextIncompleteExercise(after exercise: ExerciseTemplate) -> ExerciseTemplate? {
    guard let index = exercises.firstIndex(where: { $0.id == exercise.id }) else { return nil }
    return exercises.dropFirst(index + 1).first { store.completedSets(for: $0) < $0.targetSets }
      ?? exercises.prefix(index).first { store.completedSets(for: $0) < $0.targetSets }
  }

  private var currentExerciseComplete: Bool {
    guard let exercise = visibleExercise else { return false }
    return store.completedSets(for: exercise) >= exercise.targetSets
  }

  /// Classic is the pre-revamp pager. The Settings choice wins over a leftover lab layout.
  private var usesClassicSession: Bool {
    workoutSessionStyleRaw == WorkoutSessionStyle.classic.rawValue
  }

  /// One exercise at a time over the full scene. Shares the session rules of Cards.
  private var usesBensoleta: Bool {
    workoutSessionStyleRaw == WorkoutSessionStyle.bensoleta.rawValue
  }

  private var usesForaForaCards: Bool {
    if usesClassicSession { return false }
    if usesBensoleta { return true }
#if DEBUG
    return WorkoutStageLayout.selected.usesForaForaCards
#else
    return true
#endif
  }

  private var usesInlineExerciseActions: Bool {
    if usesClassicSession { return false }
    if usesBensoleta { return true }
#if DEBUG
    return WorkoutStageLayout.selected.usesInlineExerciseActions
#else
    return true
#endif
  }

  private var currentExerciseCanLog: Bool {
    guard !isRestRunning, !allSetsComplete, !currentExerciseComplete else { return false }
    return visibleExercise != nil
  }

  private var completedAccordionExercises: Set<UUID> {
    guard usesForaForaCards, isStarted else { return [] }
    return Set(exercises.filter(isExerciseComplete).map(\.id))
  }

  private func isExerciseComplete(_ exercise: ExerciseTemplate) -> Bool {
    isStarted && exercise.targetSets > 0 && store.completedSets(for: exercise) >= exercise.targetSets
  }

  /// Opening a card is browsing; actual workout progress owns the green marker.
  private var activeAccordionExerciseID: UUID? {
    guard usesForaForaCards, isStarted else { return nil }
    guard let session = store.activeSession, session.routineId == routine.id,
          let last = session.entries.last,
          let exercise = exercises.first(where: { $0.id == last.exerciseId })
    else { return firstIncompleteExerciseId }
    return exerciseAfterRest(of: exercise)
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
      // Stays under the yellow until it has covered the screen.
      if !isCovered {
        sessionStack
      }

      if isCelebrating, let finishStats {
        WorkoutFinishScreen(stats: finishStats, onCovered: cover, onDone: onComplete) { title, artist in
          store.setActiveSessionSong(title: title, artist: artist)
        }
        .transition(.identity)
        .zIndex(1)
      }
    }
    .persistentSystemOverlays(.visible)
    .allowsHitTesting(isForeground)
    .accessibilityHidden(!isForeground)
    .onDisappear {
      if restTimer.isActive || restTimer.isFinished {
        restTimer.reset()
      }
    }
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
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
        if usesClassicSession {
          jumpToFirstIncompleteExercise()
        }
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
      .task(id: intelligentRound) { await followIntelligentRound() }
      .task(id: numbersChange) {
        guard numbersChange != nil else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        numbersChange = nil
        pushLocalSession()
      }
      .alert("Start workout?", isPresented: $showStartWorkoutAlert) {
        Button("Start") { confirmStartAndRest() }
        Button("Cancel", role: .cancel) {
          pendingRestExercise = nil
          pendingRestReps = nil
          pendingRestWeightKg = nil
          pendingWarmup = nil
        }
      }
      .endWorkoutAlert(
        isPresented: $confirmEndSession,
        doneSets: sessionCompletedSets,
        totalSets: sessionTargetSets,
        onEnd: { endSession(then: onEnd) },
        onDiscard: onDiscard.map { discard in { endSession(then: discard) } }
      )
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
      .allowsHitTesting(!isCelebrating)
      .onChange(of: isStarted) { _, started in
        if !started {
          characterCardVisible = true
        }
      }
  }

  @ViewBuilder
  private var focusedSession: some View {
    if usesClassicSession {
      classicFocusedSession
    } else if usesBensoleta, let visibleExercise {
      bensoletaFocusedSession(visibleExercise)
    } else {
      cardsFocusedSession
    }
  }

  private var cardsFocusedSession: some View {
    NavigationStack {
      GeometryReader { geo in
        ScrollViewReader { scroll in
          ScrollView {
            LazyVStack(spacing: 16) {
              ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                focusedExerciseCard(exercise, index: index)
                  .id(exercise.id)
                  .onGeometryChange(for: Bool.self) { section in
                    guard let exerciseViewportTop, exerciseViewportHeight > 0 else { return false }
                    let frame = section.frame(in: .global)
                    // Follow the section occupying the main part of the window, not a few
                    // leftover rows at the edge under the illustration or button.
                    let readingLine = exerciseViewportTop + exerciseViewportHeight * 0.46
                    return frame.minY <= readingLine && readingLine < frame.maxY
                  } action: { isAtReadingLine in
                    if isAtReadingLine && !usesForaForaCards { visibleExerciseID = exercise.id }
                  }
              }
              if usesInlineExerciseActions, allSetsComplete {
                FinishItButton(action: celebrateCompletion)
                  .padding(.horizontal, 8)
                  .id(ExerciseScrollAnchor.finish)
              }
            }
            .padding(.horizontal, 8)
            .padding(.top, 16)
            .padding(.bottom, 24)
          }
          .scrollDismissesKeyboard(.interactively)
          .safeAreaInset(edge: .top, spacing: 0) {
            sessionHeader(size: geo.size)
              .onGeometryChange(for: CGFloat.self) { header in
                header.frame(in: .global).maxY
              } action: { exerciseViewportTop = $0 }
          }
          .safeAreaInset(edge: .bottom, spacing: 0) {
            if !usesInlineExerciseActions {
              sessionFooter
                .onGeometryChange(for: CGFloat.self) { footer in
                  footer.frame(in: .global).minY
                } action: { exerciseViewportBottom = $0 }
                // Keyboard covers Log Set instead of pushing the dock up with it.
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
          }
          .modifier(WorkoutScrollIndicator(visibleHeight: usesInlineExerciseActions
            ? max(0, geo.frame(in: .global).maxY - (exerciseViewportTop ?? geo.frame(in: .global).minY))
            : exerciseViewportHeight))
          .onPreferenceChange(LogSetButtonFrameKey.self) { logSetGlobalFrame = $0 }
          .onChange(of: exerciseScrollRequest) { _, request in
            guard let request else { return }
            withAnimation(request.animated && !reduceMotion ? FocusedWorkoutChrome.pagerSpring : nil) {
              scroll.scrollTo(request.exerciseID, anchor: .top)
            }
          }
          .task {
            if usesForaForaCards {
              guard !didSetInitialExerciseFocus else { return }
              didSetInitialExerciseFocus = true
            }
            let restingID = restCardID
            let initialID = usesForaForaCards && !usesInlineExerciseActions
              ? activeAccordionExerciseID ?? firstIncompleteExerciseId
              : restingID ?? activeAccordionExerciseID ?? firstIncompleteExerciseId
            if let id = initialID {
              focusExercise(id, animated: false)
              // The list ignores a scroll asked for before its first layout.
              try? await Task.sleep(for: .milliseconds(50))
              guard !Task.isCancelled, visibleExerciseID == id else { return }
              focusExercise(id, animated: false)
            }
          }
          .onChange(of: completedAccordionExercises) { previous, current in
            let completed = current.subtracting(previous)
            if !completed.isEmpty { collapseNewlyCompletedExercises(completed) }
          }
          .onChange(of: restCardID) { _, current in
            guard usesInlineExerciseActions, let current, !allSetsComplete,
                  !exerciseIsExpanded(current) || visibleExerciseID != current else { return }
            focusExercise(current)
          }
          .onChange(of: allSetsComplete, initial: true) { _, complete in
            guard usesInlineExerciseActions, complete else { return }
            withAnimation(reduceMotion ? nil : FocusedWorkoutChrome.pagerSpring) {
              scroll.scrollTo(ExerciseScrollAnchor.finish, anchor: .bottom)
            }
          }
        }
      }
      .background(FocusedWorkoutChrome.sessionBackground.ignoresSafeArea())
      .overlay(alignment: .bottom) {
        if !usesInlineExerciseActions, !allSetsComplete, isRestRunning {
          GeometryReader { overlay in
            let bottom = overlay.frame(in: .global).maxY
            focusedDockOverlay(
              bottomBleed: FocusedWorkoutChrome.homeIndicatorHeight,
              buttonCenterFromBottom: logSetGlobalFrame.height > 1 ? bottom - logSetGlobalFrame.midY : nil
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
          }
          .ignoresSafeArea(.container, edges: .bottom)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
      }
      .toolbar(.hidden, for: .navigationBar)
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0), value: isRestRunning)
    .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86), value: allSetsComplete)
  }

  // MARK: - BENSOLETA

  private func bensoletaFocusedSession(_ saved: ExerciseTemplate) -> some View {
    let exercise = withBensoletaPlan(saved)
    return NavigationStack {
      BensoletaScreen(
        routineName: currentRoutine.name,
        position: bensoletaPosition(of: exercise),
        stage: WorkoutStageLabModel(
          scene: workoutScene,
          character: characterEnabled ? CharacterArt.home : nil,
          restStartedAt: restPoseStartedAt,
          restTimerActive: restTimer.isActive || isRecovering,
          restPose: restPose,
          speechToken: 0,
          speechText: bensoletaSpeech,
          hp: sessionHP
        ),
        zone: hasWatch || hkManager.heartRateZone != nil
          ? BensoletaZone(current: hkManager.heartRateZone, marksLift: followsHeart)
          : nil,
        currentID: exercise.id,
        exercises: bensoletaExercises,
        actions: { bensoletaActions(for: $0) },
        hintWorkout: isForeground ? store.activeSession?.id : nil
      ) { size in
        SessionLiveStats(
          startedAt: isStarted ? (sessionStartedAt ?? store.activeSession?.startDate) : nil,
          bpm: dockBPM,
          kcal: dockKCAL,
          hasWatch: hasWatch,
          numberSize: size
        )
      } mainAction: {
        bensoletaMainAction(exercise)
      }
    }
    .task {
      guard !didSetInitialExerciseFocus else { return }
      didSetInitialExerciseFocus = true
      visibleExerciseID = restCardID ?? activeAccordionExerciseID ?? firstIncompleteExerciseId ?? visibleExerciseID
    }
    .task(id: bensoletaPlan) {
      guard bensoletaPlan != nil else { return }
      try? await Task.sleep(for: .milliseconds(600))
      guard !Task.isCancelled else { return }
      commitBensoletaPlan()
    }
    .task(id: bensoletaRestChange) {
      guard bensoletaRestChange != nil else { return }
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled else { return }
      bensoletaRestChange = nil
      guard restTimer.isActive else { return }
      pushLocalSession()
      publishLiveActivity()
    }
    .onDisappear { commitBensoletaPlan() }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { commitBensoletaPlan() }
    }
    .onChange(of: completedAccordionExercises) { previous, current in
      let completed = current.subtracting(previous)
      if !completed.isEmpty { collapseNewlyCompletedExercises(completed) }
    }
    .onChange(of: restCardID) { _, current in
      guard let current, !allSetsComplete, visibleExerciseID != current else { return }
      focusExercise(current)
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0), value: isRestRunning)
    .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86), value: allSetsComplete)
  }

  @ViewBuilder
  private func bensoletaMainAction(_ exercise: ExerciseTemplate) -> some View {
    if allSetsComplete {
      FinishItButton(action: celebrateCompletion)
    } else if let round = intelligentRound {
      WorkoutInlineRecovery(
        round: round,
        bpm: hkManager.heartRate,
        zone: hkManager.heartRateZone,
        onGoNow: finishRestFlash
      )
    } else if isRestRunning {
      BensoletaRestButton(
        timer: restTimer,
        caption: inlineRestCaption,
        onSkip: finishRestFlash,
        onAdjust: adjustRunningRest
      )
    } else if let warmup = nextIncompleteWarmup(for: exercise) {
      BensoletaMainButton(
        title: "Log Warmup",
        systemImage: "flame.fill",
        detail: bensoletaLoad(reps: warmup.reps, weightKg: warmup.weightKg)
      ) {
        onBensoletaExercise(exercise.id, logNextSet)
      }
    } else if isExerciseComplete(exercise) {
      BensoletaMainButton(title: "Next exercise", systemImage: "forward.fill", action: advanceFromDone)
    } else {
      let draft = setDraft(for: exercise)
      BensoletaMainButton(
        title: "Log Set",
        systemImage: "play.fill",
        detail: bensoletaLoad(reps: draft.reps, weightKg: draft.weightKg)
      ) {
        onBensoletaExercise(exercise.id, logNextSet)
      }
    }
  }

  /// The countdown turned to `seconds`. This rest is ours now, above anything the Watch has
  /// sent. The Watch and the Lock Screen hear about it once the finger stops.
  private func adjustRunningRest(to seconds: TimeInterval) {
    guard restTimer.isActive else { return }
    localRestStartedAt = Date()
    restGeneration = max(restGeneration, lastAppliedRestGeneration) + 1
    restTimer.adjust(by: seconds - restTimer.timeRemaining.rounded(.up))
    bensoletaRestChange = localRestStartedAt
  }

  private var bensoletaSpeech: String {
    if allSetsComplete { return "YOU DID THE THING." }
    if restTimer.isFinished || intelligentRound?.stage == .done { return CharacterSpeechLine.liftPrompt }
    guard isRestRunning else { return CharacterSpeechLine.start }
    return CharacterSpeechLine.isLogSetLine(speechText) ? speechText : CharacterSpeechLine.logSet
  }

  private func bensoletaPosition(of exercise: ExerciseTemplate) -> String {
    if allSetsComplete { return "All done" }
    let index = exercises.firstIndex { $0.id == exercise.id } ?? 0
    return "\(index + 1) of \(exercises.count)"
  }

  private func bensoletaLoad(reps: Int, weightKg: Double) -> String {
    let weight = WeightFormatting.displayText(kg: weightKg, system: measurementSystem)
    return "\(reps) × \(weight) \(measurementSystem == .metric ? "kg" : "lb")"
  }

  /// One target per set: what was logged, then the numbers the next sets will use.
  private func bensoletaTargets(of exercise: ExerciseTemplate) -> [SetTarget] {
    let logged = store.setEntries(for: exercise)
    let draft = setDraft(for: exercise)
    return exercise.plannedSets.enumerated().map { index, planned in
      guard logged.indices.contains(index) else {
        return exercise.plannedSet(index, carrying: draft.reps, weightKg: draft.weightKg, from: logged.count)
      }
      return SetTarget(
        reps: logged[index].reps,
        weightKg: logged[index].weightKg,
        restSeconds: planned.restSeconds
      )
    }
  }

  private func bensoletaSets(of exercise: ExerciseTemplate) -> [BensoletaSet] {
    let completed = store.completedSets(for: exercise)
    let nextWarmup = nextIncompleteWarmup(for: exercise)?.id
    let targets = bensoletaTargets(of: exercise)
    let warmups = warmupRows(for: exercise).map { warmup in
      BensoletaSet(
        id: .warmup(warmup.id),
        phase: warmup.entryID != nil ? .done : warmup.id == nextWarmup ? .next : .later,
        target: SetTarget(reps: warmup.reps, weightKg: warmup.weightKg, restSeconds: warmup.restSeconds),
        canRemove: warmup.entryID == nil
      )
    }
    return warmups + targets.enumerated().map { index, target in
      BensoletaSet(
        id: .working(index),
        phase: index < completed ? .done : index == completed && nextWarmup == nil ? .next : .later,
        target: target,
        canCopyDown: targets.indices.contains { $0 > index && $0 >= completed && targets[$0] != target },
        canRemove: index >= completed && targets.count > 1
      )
    }
  }

  private var bensoletaExercises: [BensoletaExercise] {
    exercises.map { saved in
      let exercise = withBensoletaPlan(saved)
      let completed = store.completedSets(for: exercise)
      let isComplete = isExerciseComplete(exercise)
      let warmup = nextIncompleteWarmup(for: exercise)
      let next = setDraft(for: exercise)
      return BensoletaExercise(
        id: exercise.id,
        name: exercise.name,
        completedSets: min(completed, exercise.targetSets),
        totalSets: exercise.targetSets,
        isComplete: isComplete,
        isSuperset: currentRoutine.supersetPartner(of: exercise) != nil,
        detail: isComplete
          ? "Done"
          : bensoletaLoad(reps: warmup?.reps ?? next.reps, weightKg: warmup?.weightKg ?? next.weightKg),
        note: exercise.note,
        supersetText: supersetBadgeText(for: exercise),
        sets: bensoletaSets(of: exercise)
      )
    }
  }

  private func bensoletaActions(for id: UUID) -> BensoletaActions {
    BensoletaActions(
      back: showsBackButton ? {
        commitBensoletaPlan()
        goBack()
      } : nil,
      finish: allSetsComplete ? nil : {
        commitBensoletaPlan()
        confirmEndSession = true
      },
      select: { selected in
        commitBensoletaPlan()
        focusExercise(selected)
      },
      addSet: { onBensoletaExercise(id, addSet) },
      addWarmup: { onBensoletaExercise(id, addWarmupSet) },
      edit: { set, target in
        guard let exercise = exercises.first(where: { $0.id == id }) else { return }
        editBensoletaSet(set, to: target, of: withBensoletaPlan(exercise))
      },
      copyDown: { set in
        guard let exercise = exercises.first(where: { $0.id == id }) else { return }
        copyBensoletaSetDown(set, of: withBensoletaPlan(exercise))
      },
      copyNumber: { number in
        guard let exercise = exercises.first(where: { $0.id == id }) else { return }
        copyBensoletaNumberDown(number, of: withBensoletaPlan(exercise))
      },
      undoSet: { set in onBensoletaExercise(id) { undoBensoletaSet(set, of: $0) } },
      remove: { set in onBensoletaExercise(id) { removeBensoletaSet(set, of: $0) } },
      rename: { name in
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onBensoletaExercise(id) { exercise in
          var updated = exercise
          updated.name = trimmed
          saveExercise(updated)
        }
      },
      saveNote: { text in
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        onBensoletaExercise(id) { exercise in
          var updated = exercise
          updated.note = trimmed.isEmpty ? nil : trimmed
          saveExercise(updated)
        }
      },
      undoLast: undoStack.isEmpty ? nil : {
        commitBensoletaPlan()
        let undone = undoStack.last?.exerciseID
        undoLastExerciseAction()
        // Goes back to where it happened, so the change is seen.
        if let undone, exercises.contains(where: { $0.id == undone }) { focusExercise(undone) }
      },
      deleteExercise: exercises.count > 1 ? { onBensoletaExercise(id, deleteExercise) } : nil
    )
  }

  // Every step of a number would send the whole routine to the Watch and iCloud, so the
  // new targets wait here until the finger stops.

  private func withBensoletaPlan(_ exercise: ExerciseTemplate) -> ExerciseTemplate {
    guard let plan = bensoletaPlan, plan.exerciseID == exercise.id,
          plan.sets.count == exercise.targetSets else { return exercise }
    var updated = exercise
    updated.plannedSets = plan.sets
    return updated
  }

  private func commitBensoletaPlan() {
    guard let plan = bensoletaPlan else { return }
    bensoletaPlan = nil
    guard var exercise = exercises.first(where: { $0.id == plan.exerciseID }),
          plan.sets.count == exercise.targetSets, exercise.plannedSets != plan.sets else { return }
    exercise.plannedSets = plan.sets
    saveExercise(exercise)
  }

  /// Runs `action` on the saved exercise, with the turned numbers already in it.
  private func onBensoletaExercise(_ id: UUID, _ action: (ExerciseTemplate) -> Void) {
    commitBensoletaPlan()
    guard let exercise = exercises.first(where: { $0.id == id }) else { return }
    action(exercise)
  }

  private func editBensoletaSet(_ id: BensoletaSet.ID, to target: SetTarget, of exercise: ExerciseTemplate) {
    switch id {
    case let .warmup(draftID):
      seedWarmupDrafts(for: exercise)
      updateWarmup(draftID, exerciseID: exercise.id) {
        if $0.weightKg != target.weightKg { $0.hasOwnWeight = true }
        $0.reps = target.reps
        $0.weightKg = target.weightKg
        $0.restSeconds = target.restSeconds
      }
      if let entryID = warmupRows(for: exercise).first(where: { $0.id == draftID })?.entryID {
        store.updateEntry(id: entryID, reps: target.reps, weightKg: target.weightKg)
      }
    case let .working(index):
      var targets = bensoletaTargets(of: exercise)
      guard targets.indices.contains(index) else { return }
      targets[index] = target
      applyBensoletaTargets(targets, to: exercise)
    }
  }

  private func copyBensoletaSetDown(_ id: BensoletaSet.ID, of exercise: ExerciseTemplate) {
    guard case let .working(index) = id else { return }
    var targets = bensoletaTargets(of: exercise)
    guard targets.indices.contains(index) else { return }
    let completed = store.completedSets(for: exercise)
    for below in targets.indices where below > index && below >= completed {
      targets[below] = targets[index]
    }
    applyBensoletaTargets(targets, to: exercise)
  }

  private func copyBensoletaNumberDown(_ number: BensoletaNumber, of exercise: ExerciseTemplate) {
    guard case let .working(index) = number.set else { return }
    var targets = bensoletaTargets(of: exercise)
    guard targets.indices.contains(index) else { return }
    let mine = targets[index]
    let completed = store.completedSets(for: exercise)
    for below in targets.indices where below > index && below >= completed {
      switch number {
      case .reps: targets[below].reps = mine.reps
      case .weight: targets[below].weightKg = mine.weightKg
      // No rest is a drop into the next set, so it stays put.
      case .rest where targets[below].restSeconds > 0: targets[below].restSeconds = mine.restSeconds
      default: break
      }
    }
    applyBensoletaTargets(targets, to: exercise)
  }

  /// A logged set keeps its own reps and weight, so only its rest belongs to the plan.
  private func applyBensoletaTargets(_ targets: [SetTarget], to exercise: ExerciseTemplate) {
    let logged = store.setEntries(for: exercise)
    var plan = exercise.plannedSets
    for index in plan.indices where targets.indices.contains(index) {
      guard logged.indices.contains(index) else {
        plan[index] = targets[index]
        continue
      }
      plan[index].restSeconds = targets[index].restSeconds
      if logged[index].reps != targets[index].reps || logged[index].weightKg != targets[index].weightKg {
        store.updateEntry(id: logged[index].id, reps: targets[index].reps, weightKg: targets[index].weightKg)
      }
    }
    if targets.indices.contains(logged.count) {
      let next = targets[logged.count]
      setDrafts[exercise.id] = SessionSetDraft(completedSets: logged.count, reps: next.reps, weightKg: next.weightKg)
    }
    noteNumbersChanged(exercise.id)
    bensoletaPlan = plan == exercise.plannedSets && bensoletaPlan == nil
      ? nil
      : BensoletaPlan(exerciseID: exercise.id, sets: plan)
  }

  /// Takes back exactly the set that was tapped. The others keep what was logged.
  private func undoBensoletaSet(_ id: BensoletaSet.ID, of exercise: ExerciseTemplate) {
    let removedID: UUID
    switch id {
    case let .warmup(draftID):
      guard let draft = warmupRows(for: exercise).first(where: { $0.id == draftID }),
            let entryID = draft.entryID else { return }
      removedID = entryID
      toggleWarmup(draft, exercise: exercise)
    case let .working(index):
      let logged = store.setEntries(for: exercise)
      guard logged.indices.contains(index) else { return }
      removedID = logged[index].id
      store.removeSet(for: exercise, at: index)
      setDrafts[exercise.id] = nil
      noteNumbersChanged(exercise.id)
    }
    undoStack.removeAll {
      if case let .activatedSet(_, entryID, _) = $0 { return entryID == removedID }
      return false
    }
    if ownsRest(exercise) {
      endPhoneOwnedRest()
    } else {
      pushLocalSession()
      publishLiveActivity()
    }
  }

  private func removeBensoletaSet(_ id: BensoletaSet.ID, of exercise: ExerciseTemplate) {
    switch id {
    case let .warmup(draftID):
      seedWarmupDrafts(for: exercise)
      warmupDrafts[exercise.id]?.removeAll { $0.id == draftID }
      noteWarmupsChanged(exercise.id)
      undoStack.removeAll {
        if case let .addedWarmup(_, addedID) = $0 { return addedID == draftID }
        return false
      }
    case let .working(index):
      removeSet(exercise: exercise, at: index)
      // Undoing "add set" trims to the old count, which is no longer the count to go back to.
      if let added = undoStack.lastIndex(where: {
        if case let .addedSet(exerciseID, _) = $0 { return exerciseID == exercise.id }
        return false
      }) {
        undoStack.remove(at: added)
      }
    }
  }

  /// Leaves the routine as well, like every other edit made here. Logged sets stay in the session.
  private func deleteExercise(_ exercise: ExerciseTemplate) {
    var updated = currentRoutine
    guard updated.exercises.count > 1,
          let index = updated.exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
    let partnerID = updated.supersetPartner(of: exercise)?.id
    let next = nextIncompleteExercise(after: exercise)?.id
      ?? updated.exercises[index == 0 ? 1 : index - 1].id
    if ownsRest(exercise) { endPhoneOwnedRest() }
    updated.exercises.remove(at: index)
    updated.normalizeSupersets()
    store.updateRoutine(updated)
    undoStack.append(.deletedExercise(exercise, index: index, partnerID: partnerID))
    focusExercise(next)
    pushLocalSession()
    publishLiveActivity()
  }

  private func restoreExercise(_ exercise: ExerciseTemplate, at index: Int, partnerID: UUID?) {
    var updated = currentRoutine
    guard !updated.exercises.contains(where: { $0.id == exercise.id }) else { return }
    if let partner = updated.exercises.firstIndex(where: { $0.id == partnerID && $0.supersetGroupId == nil }) {
      updated.exercises[partner].supersetGroupId = exercise.supersetGroupId
    }
    updated.exercises.insert(exercise, at: min(index, updated.exercises.count))
    updated.normalizeSupersets()
    store.updateRoutine(updated)
    focusExercise(exercise.id)
    pushLocalSession()
    publishLiveActivity()
  }

  /// Pre-revamp workout: big character, exercises swipe sideways, Log Set stays on the dock.
  private var classicFocusedSession: some View {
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
                  onBack: showsBackButton ? goBack : nil,
                  iconOnlyBack: true,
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
                restTimerActive: restTimer.isActive || isRecovering,
                restPose: restPose,
                speechToken: startSpeechToken,
                speechText: speechText,
                hp: sessionHP,
                height: classicCharacterHeight(in: geo.size.height)
              )
              .padding(.bottom, 8)

              ZStack(alignment: .top) {
                FocusedExercisePager(count: max(pagedExercises.count, 1), index: $exercisePageIndex) { i in
                  classicExercisePage(
                    exercise: pagedExercises.indices.contains(i) ? pagedExercises[i] : nil,
                    pageIndex: i
                  )
                }
                .overlay(alignment: .topLeading) {
                  classicPagerChevron("chevron.left", enabled: exercisePageIndex > 0) {
                    moveExercise(by: -1)
                  }
                  .padding(.top, 8)
                }
                .overlay(alignment: .topTrailing) {
                  classicPagerChevron(
                    "chevron.right",
                    enabled: exercisePageIndex < max(pagedExercises.count, 1) - 1
                  ) {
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
                  kicker: isRecovering
                    ? RestTimerCopy.plain
                    : isRestRunning ? restKicker : "LIFT! LIFT! LIFT!",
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
        if !allSetsComplete, isRestRunning {
          GeometryReader { overlay in
            let bottom = overlay.frame(in: .global).maxY
            focusedDockOverlay(
              bottomBleed: FocusedWorkoutChrome.homeIndicatorHeight,
              buttonCenterFromBottom: logSetGlobalFrame.height > 1 ? bottom - logSetGlobalFrame.midY : nil
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
          }
          .ignoresSafeArea(.container, edges: .bottom)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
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
    .animation(reduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0), value: isRestRunning)
    .animation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.86), value: allSetsComplete)
  }

  private func classicPagerChevron(_ systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(systemName == "chevron.left" ? "Previous exercise" : "Next exercise", systemImage: systemName, action: action)
      .labelStyle(.iconOnly)
      .font(.body.weight(.semibold))
      .frame(width: 44, height: 44)
      .contentShape(.circle)
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .controlSize(.regular)
      .preferredColorScheme(.light)
      .disabled(!enabled)
      .opacity(enabled ? 1 : 0.35)
      .padding(.horizontal, 6)
  }

  private func classicCharacterHeight(in screenHeight: CGFloat) -> CGFloat {
    let overlap: CGFloat = 12
    let used = sessionHeaderHeight + sessionPagerHeight + sessionFooterHeight - overlap
    let leftover = screenHeight - used
    return min(
      FocusedWorkoutChrome.characterMaxHeight,
      max(FocusedWorkoutChrome.characterMinHeight, leftover)
    )
  }

  @ViewBuilder
  private func classicExercisePage(exercise: ExerciseTemplate?, pageIndex: Int) -> some View {
    if let exercise {
      VStack(spacing: 0) {
        VStack(spacing: 2) {
          if let badge = supersetBadgeText(for: exercise) {
            SessionSupersetTag(text: badge)
              .padding(.bottom, 4)
          }
          SessionExerciseTitle(
            name: exercise.name,
            progress: "\(pageIndex + 1) of \(max(pagedExercises.count, 1)) exercises",
            centered: true
          ) { newName in
            var updated = exercise
            updated.name = newName
            saveExercise(updated)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)

        focusedExerciseBoard(exercise)
          .padding(.horizontal, 16)
          .padding(.top, 4)
          .padding(.bottom, 16)
          .frame(maxWidth: .infinity)
      }
      .frame(maxWidth: .infinity, alignment: .top)
    } else {
      Color.clear
    }
  }

  private func moveExercise(by delta: Int) {
    let next = min(max(exercisePageIndex + delta, 0), max(pagedExercises.count - 1, 0))
    withAnimation(reduceMotion ? nil : FocusedWorkoutChrome.pagerSpring) {
      exercisePageIndex = next
    }
  }

  private func jumpToFirstIncompleteExercise() {
    if let idx = pagedExercises.firstIndex(where: { store.completedSets(for: $0) < $0.targetSets }) {
      exercisePageIndex = idx
    }
  }

  private func sessionHeader(size: CGSize) -> some View {
    let bleeds = labStageBleeds
    let stageWidth = max(0, size.width - (bleeds ? 0 : 52))
    let stageHeight = sessionStageHeight(width: stageWidth, viewport: size.height)
    return VStack(spacing: 0) {
      VStack(spacing: 2) {
        FocusedWorkoutTopChrome(
          title: currentRoutine.name,
          showsEndSession: !allSetsComplete,
          onBack: showsBackButton ? goBack : nil,
          iconOnlyBack: true,
          onEndSession: { confirmEndSession = true }
        )
        SessionLiveStats(
          startedAt: isStarted ? (sessionStartedAt ?? store.activeSession?.startDate) : nil,
          bpm: dockBPM,
          kcal: dockKCAL,
          hasWatch: hasWatch,
          inWorkoutHeader: true
        )
        .padding(.bottom, 10)
      }
      .background(FocusedWorkoutChrome.sessionBackground.ignoresSafeArea(edges: .top))

      sessionStage(width: stageWidth, height: stageHeight)
        .padding(.horizontal, bleeds ? 0 : 26)
        .padding(.bottom, bleeds ? 0 : 4)
        .background(alignment: .bottom) {
          if !bleeds {
            LinearGradient(
              colors: [
                FocusedWorkoutChrome.sessionBackground.opacity(0),
                FocusedWorkoutChrome.sessionBackground
              ],
              startPoint: .top,
              endPoint: .bottom
            )
            .frame(height: 22)
            .allowsHitTesting(false)
          }
        }
        .background(alignment: .top) {
          // O palco é opaco até onde o desenho manda: a lista rola por baixo do
          // header e não pode aparecer atrás dele.
          GeometryReader { proxy in
              LinearGradient(
                colors: [
                  FocusedWorkoutChrome.sessionBackground.opacity(1),
                  FocusedWorkoutChrome.sessionBackground.opacity(0)
                ],
                startPoint: .top,
                endPoint: .bottom
              )
              .frame(height: stageOpaqueHeight(width: proxy.size.width, height: proxy.size.height))
          }
          .allowsHitTesting(false)
        }
    }
  }

  /// Altura opaca do palco. Os layouts sem regra própria mantêm o recuo de 22pt
  /// que deixa o gradiente respirar.
  private func stageOpaqueHeight(width: CGFloat, height: CGFloat) -> CGFloat {
#if DEBUG
    if let claimed = WorkoutStageLayout.selected.labOpaqueHeight(width: width, height: height) {
      return claimed
    }
    if WorkoutStageLayout.selected == .current {
      return max(0, height - 22)
    }
#endif
    return WorkoutButaumzinhoChrome.bandHeight(stageHeight: height)
  }

  /// The shipping stage runs under the side padding the old screen kept.
  private var labStageBleeds: Bool {
#if DEBUG
    WorkoutStageLayout.selected.labBleedsHorizontally
#else
    true
#endif
  }

  /// Shipping height, unless a developer layout asks for a different stage.
  private func sessionStageHeight(width: CGFloat, viewport: CGFloat) -> CGFloat {
#if DEBUG
    if WorkoutStageLayout.selected == .current {
      return min(246, width * 0.60, viewport * 0.28)
    }
    if let claimed = WorkoutStageLayout.selected.labStageHeight(width: width, viewport: viewport) {
      return claimed
    }
#endif
    return WorkoutButaumzinhoChrome.stageHeight(viewport: viewport)
  }

  private func sessionStage(width: CGFloat, height: CGFloat) -> some View {
    let model = WorkoutStageLabModel(
      scene: workoutScene,
      character: characterEnabled ? CharacterArt.home : nil,
      restStartedAt: restPoseStartedAt,
      restTimerActive: restTimer.isActive || isRecovering,
      restPose: restPose,
      speechToken: startSpeechToken,
      speechText: speechText,
      hp: sessionHP,
      startedAt: isStarted ? (sessionStartedAt ?? store.activeSession?.startDate) : nil
    )
#if DEBUG
    if WorkoutStageLayout.selected == .current {
      return AnyView(shippingSessionStage(width: width, height: height))
    }
    if WorkoutStageLayout.selected != .butaumzinhoManeiro {
      return AnyView(
        WorkoutStageLab(
          layout: WorkoutStageLayout.selected,
          model: model,
          width: width,
          height: height
        )
      )
    }
#endif
    return AnyView(
      WorkoutButaumzinhoStage(model: model, width: width, height: height)
    )
  }

  private func shippingSessionStage(width: CGFloat, height: CGFloat) -> some View {
    ZStack {
      Image(decorative: workoutScene)
        .resizable()
        .scaledToFill()
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 42))
        .allowsHitTesting(false)

      SessionCharacterStage(
        characterAsset: characterEnabled ? CharacterArt.home : nil,
        restStartedAt: restPoseStartedAt,
        restTimerActive: restTimer.isActive || isRecovering,
        restPose: restPose,
        speechToken: startSpeechToken,
        speechText: speechText,
        hp: sessionHP,
        height: height,
        compactHP: true,
        characterScale: 0.7,
        characterDrop: -16
      )
    }
  }

  @ViewBuilder
  private var sessionFooter: some View {
    if allSetsComplete {
      FinishItButton(action: celebrateCompletion)
        .padding(.horizontal, 15)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background {
          let shape = FocusedWorkoutChrome.dockShape
          shape.fill(.regularMaterial)
            .overlay {
              shape.fill(FocusedWorkoutChrome.sessionBackground.opacity(reduceTransparency ? 1 : 0.35))
            }
            .overlay {
              shape.strokeBorder(.white.opacity(0.11), lineWidth: 1)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    } else {
      SessionLiftFooter(
        canLog: !isRestRunning && visibleExercise != nil,
        isComplete: currentExerciseComplete,
        usesSessionLayout: true,
        actionHint: currentExerciseComplete ? nextIncompleteExercise?.name : visibleExercise?.name,
        onLogSet: logCurrentSetFromDock,
        onAdvance: advanceFromDone
      )
      .allowsHitTesting(!isRestRunning)
      .accessibilityHidden(isRestRunning)
    }
  }

  private func focusedDockOverlay(bottomBleed: CGFloat, buttonCenterFromBottom: CGFloat?) -> some View {
    SessionRestSheet(
      timer: restTimer,
      round: isRecovering ? intelligentRound : nil,
      restEpoch: restGeneration,
      zone: hkManager.heartRateZone,
      hasWatch: hasWatch,
      bottomBleed: bottomBleed,
      buttonCenterFromBottom: buttonCenterFromBottom,
      expansionRequest: restExpansionRequest,
      caption: restKicker,
      onSkipRest: finishRestFlash
    )
  }

  private var sessionHP: CGFloat {
    CGFloat(sessionCharacterProgress.fraction)
  }

  /// Exercise card. Tapping the title opens or closes that card. In Fora a Fora,
  /// each card keeps its own open state.
  private func focusedExerciseCard(_ exercise: ExerciseTemplate, index: Int) -> some View {
    let isExpanded = exerciseIsExpanded(exercise.id)
    return VStack(alignment: .leading, spacing: 24) {
      focusedExerciseCardHeader(exercise, index: index, isExpanded: isExpanded)

      if isExpanded {
        focusedExerciseBoard(exercise)
          .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
      }

      if usesInlineExerciseActions {
        inlineExerciseAction(exercise, isExpanded: isExpanded)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .background(
      FocusedWorkoutChrome.sessionCellFill,
      in: RoundedRectangle(cornerRadius: 20, style: .continuous)
    )
  }

  @ViewBuilder
  private func inlineExerciseAction(_ exercise: ExerciseTemplate, isExpanded: Bool) -> some View {
    if restCardID == exercise.id {
      if let round = intelligentRound {
        WorkoutInlineRecovery(
          round: round,
          bpm: hkManager.heartRate,
          zone: hkManager.heartRateZone,
          onGoNow: finishRestFlash
        )
      } else {
        WorkoutInlineExerciseAction(mode: .rest(timer: restTimer, caption: inlineRestCaption), action: finishRestFlash)
      }
    } else if isExpanded,
              store.completedSets(for: exercise) < exercise.targetSets || nextIncompleteWarmup(for: exercise) != nil {
      WorkoutInlineExerciseAction(mode: .logSet(enabled: !isRestRunning)) {
        logNextSet(for: exercise)
      }
    }
  }

  @ViewBuilder
  private func focusedExerciseCardHeader(
    _ exercise: ExerciseTemplate,
    index: Int,
    isExpanded: Bool
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if let badge = supersetBadgeText(for: exercise) {
        SessionSupersetTag(text: badge)
      }

      HStack(alignment: usesForaForaCards ? .center : .bottom, spacing: 12) {
        if renamingExerciseID == exercise.id {
          renameExerciseField(exercise)
        } else if usesForaForaCards {
          foraForaDisclosure(exercise, index: index, isExpanded: isExpanded)
        } else {
          Button {
            toggleExerciseCard(exercise)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text("\(index + 1) of \(exercises.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
              Text(exercise.name)
                .font(.system(size: 20, weight: .bold).leading(.tight))
                .multilineTextAlignment(.leading)
                .foregroundStyle(.white)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(exercise.name)
          .accessibilityValue("\(index + 1) of \(exercises.count)")
          .accessibilityHint(isExpanded ? "Double tap to collapse" : "Double tap to expand")
        }

        Menu {
          Button {
            addSet(to: exercise)
          } label: {
            Label {
              Text("Add set")
            } icon: {
              Image(systemName: "plus")
                .foregroundStyle(.white)
            }
          }
          Button {
            addWarmupSet(to: exercise)
          } label: {
            Text("Add warmup set")
            Text("60% of starting weight")
            Image(systemName: "flame.fill")
              .foregroundStyle(.white)
          }
          Button {
            beginExerciseRename(exercise)
          } label: {
            Label {
              Text("Rename")
            } icon: {
              Image(systemName: "pencil")
                .foregroundStyle(.white)
            }
          }
          Divider()
          Button {
            undoLastExerciseAction()
          } label: {
            Label {
              Text("Undo")
            } icon: {
              Image(systemName: "arrow.uturn.backward")
                .foregroundStyle(undoStack.isEmpty ? Color.white.opacity(0.35) : .white)
            }
          }
          .disabled(undoStack.isEmpty)
        } label: {
          Label("Exercise actions", systemImage: "ellipsis")
            .labelStyle(.iconOnly)
            .font(.headline.bold())
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color.white.opacity(0.07), in: .circle)
            .contentShape(.circle)
        }
        .tint(.white)
        .accessibilityHint("Add a set, add a warmup set, rename, or undo")
      }
    }
  }

  private func foraForaDisclosure(_ exercise: ExerciseTemplate, index: Int, isExpanded: Bool) -> some View {
    let completed = isExerciseComplete(exercise)
    return Button {
      toggleExerciseCard(exercise)
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        if completed {
          HStack(spacing: 6) {
            Image(systemName: "checkmark")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(FocusedWorkoutChrome.sessionMint)
              .accessibilityHidden(true)
            Text("DONE")
              .font(.caption.weight(.bold))
          }
        } else {
          Text("\(index + 1) of \(exercises.count)")
            .font(.caption.weight(.semibold))
        }
        Text(exercise.name)
          .font(completed ? .title2.bold().leading(.tight) : .system(size: 20, weight: .bold).leading(.tight))
          .multilineTextAlignment(.leading)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(.rect)
    }
    .buttonStyle(ExerciseHeaderPressStyle())
    .accessibilityLabel(exercise.name)
    .accessibilityValue(
      "\(index + 1) of \(exercises.count), \(completed ? "Completed, " : "")\(isExpanded ? "Expanded" : "Collapsed")"
    )
    .accessibilityHint(isExpanded ? "Collapses the set list" : "Expands the set list")
  }

  private func focusedExerciseBoard(_ exercise: ExerciseTemplate) -> some View {
    SessionExerciseBoard(
      exercise: exercise,
      completedSets: store.completedSets(for: exercise),
      loggedEntries: store.setEntries(for: exercise),
      warmups: warmupRows(for: exercise),
      isResting: ownsRest(exercise),
      canToggleNextSet: !isRestRunning || (!usesInlineExerciseActions && ownsRest(exercise)),
      canLogWarmup: !usesInlineExerciseActions || !isRestRunning,
      showsActiveSetStyle: usesForaForaCards,
      isActiveExercise: activeAccordionExerciseID == exercise.id,
      draft: Binding(
        get: { setDraft(for: exercise) },
        set: {
          setDrafts[exercise.id] = $0
          noteNumbersChanged(exercise.id)
        }
      ),
      onToggleSet: { setIndex, reps, kg in
        toggleSet(exercise: exercise, index: setIndex, reps: reps, weightKg: kg)
      },
      onToggleWarmup: { draft in
        toggleWarmup(draft, exercise: exercise)
      },
      onUpdateEntry: { entryID, reps, kg in
        store.updateEntry(id: entryID, reps: reps, weightKg: kg)
      },
      onSave: { updated in saveExercise(updated) }
    )
  }

  /// Collapsed card is just its title row — the design has no summary under it.
  private func renameExerciseField(_ exercise: ExerciseTemplate) -> some View {
    TextField("Exercise name", text: $renameDraft)
      .font(.system(size: 20, weight: .bold).leading(.tight))
      .foregroundStyle(.white)
      .focused($renameFocused)
      .submitLabel(.done)
      .onSubmit { commitExerciseRename(exercise) }
      .onChange(of: renameFocused) { _, focused in
        if !focused { commitExerciseRename(exercise) }
      }
      .onAppear {
        DispatchQueue.main.async { renameFocused = true }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var cardSpring: Animation {
    .spring(response: 0.36, dampingFraction: 0.86)
  }

  private func exerciseIsExpanded(_ id: UUID) -> Bool {
    usesForaForaCards ? expandedExerciseIDs.contains(id) : expandedExerciseID == id
  }

  private func toggleExerciseCard(_ exercise: ExerciseTemplate) {
    let expanding = !exerciseIsExpanded(exercise.id)
    withAnimation(reduceMotion ? nil : cardSpring) {
      if usesForaForaCards {
        if expanding {
          expandedExerciseIDs.insert(exercise.id)
        } else {
          expandedExerciseIDs.remove(exercise.id)
        }
      } else {
        expandedExerciseID = expanding ? exercise.id : nil
      }
    }
    if expanding { visibleExerciseID = exercise.id }
  }

  private func collapseNewlyCompletedExercises(_ completed: Set<UUID>) {
    withAnimation(reduceMotion ? nil : cardSpring) {
      if usesForaForaCards {
        expandedExerciseIDs.subtract(completed)
      } else if let expandedExerciseID, completed.contains(expandedExerciseID) {
        self.expandedExerciseID = nil
      }
    }
    let finished = exercises.last { completed.contains($0.id) && $0.id == visibleExerciseID }
      ?? exercises.last { completed.contains($0.id) }
    if let finished, let next = exerciseAfterRest(of: finished) {
      focusExercise(next)
    } else if let visibleExerciseID, completed.contains(visibleExerciseID) {
      self.visibleExerciseID = nextIncompleteExercise?.id ?? visibleExerciseID
    }
  }

  private func beginExerciseRename(_ exercise: ExerciseTemplate) {
    renameDraft = exercise.name
    renamingExerciseID = exercise.id
  }

  private func commitExerciseRename(_ exercise: ExerciseTemplate) {
    guard renamingExerciseID == exercise.id else { return }
    let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    renamingExerciseID = nil
    renameFocused = false
    guard !trimmed.isEmpty, trimmed != exercise.name else { return }
    var updated = exercise
    updated.name = trimmed
    saveExercise(updated)
  }

  private func supersetBadgeText(for exercise: ExerciseTemplate) -> String? {
    guard let partner = currentRoutine.supersetPartner(of: exercise) else { return nil }
    let position = currentRoutine.isFirstOfPair(exercise) ? "1/2" : "2/2"
    return "Superset \(position) · \(partner.name)"
  }

  private func focusExercise(_ id: UUID, animated: Bool = true) {
    visibleExerciseID = id
    let keepCollapsed = usesInlineExerciseActions && completedAccordionExercises.contains(id)
    if !keepCollapsed, !exerciseIsExpanded(id) {
      withAnimation(animated && !reduceMotion ? cardSpring : nil) {
        if usesForaForaCards {
          expandedExerciseIDs.insert(id)
        } else {
          expandedExerciseID = id
        }
      }
    }
    exerciseScrollRequest = ExerciseScrollRequest(exerciseID: id, animated: animated)
  }

  /// Log Set still targets the current exercise after its card is closed.
  /// Open it to show the logged set, unless the exercise has just finished.
  private func revealLoggedExerciseCard(_ exercise: ExerciseTemplate) {
    guard store.completedSets(for: exercise) < exercise.targetSets else { return }
    guard !exerciseIsExpanded(exercise.id) else { return }
    focusExercise(exercise.id)
  }

  private func setDraft(for exercise: ExerciseTemplate) -> SessionSetDraft {
    let completed = store.completedSets(for: exercise)
    if let saved = setDrafts[exercise.id], saved.completedSets == completed { return saved }
    let next = store.nextSetTarget(for: exercise)
    return SessionSetDraft(completedSets: completed, reps: next.reps, weightKg: next.weightKg)
  }

  private func warmupRows(for exercise: ExerciseTemplate) -> [SessionWarmupDraft] {
    if let local = warmupDrafts[exercise.id] { return local }
    // Nothing touched yet in this workout: the ones of the routine, and what was logged.
    var logged = store.warmupEntries(for: exercise)
    let planned = exercise.plannedWarmups(step: WeightFormatting.savedStepKg(for: exercise.name)).map { set in
      let index = logged.firstIndex { $0.id == set.id }
      let entry = index.map { logged.remove(at: $0) }
      return SessionWarmupDraft(
        id: set.id,
        reps: entry?.reps ?? set.reps,
        weightKg: entry?.weightKg ?? set.weightKg,
        restSeconds: set.restSeconds ?? exercise.restSeconds,
        entryID: entry?.id,
        hasOwnWeight: entry?.hasOwnWeight
      )
    }
    return planned + logged.map {
      SessionWarmupDraft(id: $0.id, reps: $0.reps, weightKg: $0.weightKg, restSeconds: 60, entryID: $0.id)
    }
  }

  private func seedWarmupDrafts(for exercise: ExerciseTemplate) {
    guard warmupDrafts[exercise.id] == nil else { return }
    warmupDrafts[exercise.id] = warmupRows(for: exercise)
  }

  private func addSet(to exercise: ExerciseTemplate) {
    var updated = exercise
    let previous = updated.targetSets
    updated.plannedSets.append(updated.plannedSet(previous))
    saveExercise(updated)
    undoStack.append(.addedSet(exerciseID: exercise.id, previousCount: previous))
  }

  private func addWarmupSet(to exercise: ExerciseTemplate) {
    seedWarmupDrafts(for: exercise)
    let displayWeight = WeightFormatting.displayValue(
      kg: exercise.targetWeightKg,
      system: measurementSystem
    ) * (warmupRows(for: exercise).isEmpty ? 0.6 : 0.8)
    let step = WeightFormatting.step(system: measurementSystem, exercise: exercise.name)
    let roundedDisplayWeight = (displayWeight / step).rounded() * step
    let draft = SessionWarmupDraft(
      id: UUID(),
      reps: max(1, exercise.targetReps),
      weightKg: max(
        0,
        WeightFormatting.kgValue(display: roundedDisplayWeight, system: measurementSystem)
      ),
      restSeconds: 60,
      entryID: nil
    )
    warmupDrafts[exercise.id, default: []].append(draft)
    noteWarmupsChanged(exercise.id)
    undoStack.append(.addedWarmup(exerciseID: exercise.id, draftID: draft.id))
  }

  private func toggleWarmup(_ draft: SessionWarmupDraft, exercise: ExerciseTemplate) {
    seedWarmupDrafts(for: exercise)
    if let entryID = draft.entryID {
      store.removeEntry(id: entryID)
      updateWarmup(draft.id, exerciseID: exercise.id) { $0.entryID = nil }
      return
    }
    requestWarmupLog(draft, exercise: exercise)
  }

  private func updateWarmup(
    _ id: UUID,
    exerciseID: UUID,
    update: (inout SessionWarmupDraft) -> Void
  ) {
    guard var drafts = warmupDrafts[exerciseID],
          let index = drafts.firstIndex(where: { $0.id == id }) else { return }
    update(&drafts[index])
    warmupDrafts[exerciseID] = drafts
    noteWarmupsChanged(exerciseID)
  }

  private func undoLastExerciseAction() {
    guard let action = undoStack.popLast() else { return }
    switch action {
    case let .addedSet(exerciseID, previousCount):
      guard var exercise = exercises.first(where: { $0.id == exerciseID }) else { return }
      exercise.plannedSets = Array(exercise.plannedSets.prefix(previousCount))
      saveExercise(exercise)
    case let .addedWarmup(exerciseID, draftID):
      if let exercise = exercises.first(where: { $0.id == exerciseID }) {
        seedWarmupDrafts(for: exercise)
      }
      warmupDrafts[exerciseID]?.removeAll { $0.id == draftID }
      noteWarmupsChanged(exerciseID)
    case let .activatedSet(exerciseID, entryID, warmupDraftID):
      store.removeEntry(id: entryID)
      setDrafts[exerciseID] = nil
      if warmupDraftID == nil { noteNumbersChanged(exerciseID) }
      if let warmupDraftID {
        if let exercise = exercises.first(where: { $0.id == exerciseID }) {
          seedWarmupDrafts(for: exercise)
        }
        updateWarmup(warmupDraftID, exerciseID: exerciseID) { $0.entryID = nil }
      }
      if restOwnerId == exerciseID {
        endPhoneOwnedRest()
      } else {
        pushLocalSession()
        publishLiveActivity()
      }
    case let .deletedExercise(exercise, index, partnerID):
      restoreExercise(exercise, at: index, partnerID: partnerID)
    }
  }

  private func logCurrentSetFromDock() {
    guard let exercise = visibleExercise else { return }
    logNextSet(for: exercise)
  }

  private func logNextSet(for exercise: ExerciseTemplate) {
    guard !isRestRunning else { return }
    if usesInlineExerciseActions { visibleExerciseID = exercise.id }
    if let warmup = nextIncompleteWarmup(for: exercise) {
      requestWarmupLog(warmup, exercise: exercise)
      return
    }
    let draft = setDraft(for: exercise)
    requestRest(for: exercise, reps: max(1, draft.reps), weightKg: max(0, draft.weightKg))
  }

  private func nextIncompleteWarmup(for exercise: ExerciseTemplate) -> SessionWarmupDraft? {
    // Too late to warm up once every set is done, as on the Watch.
    guard !isExerciseComplete(exercise) else { return nil }
    return warmupRows(for: exercise).first { $0.entryID == nil }
  }

  private func requestWarmupLog(_ draft: SessionWarmupDraft, exercise: ExerciseTemplate) {
    if ownsRest(exercise), restTimer.isActive || isRecovering {
      restExpansionRequest += 1
      return
    }
    if ownsRest(exercise), restTimer.isFinished {
      finishRestFlash()
    }
    if isStarted {
      logWarmupAndRest(draft, exercise: exercise)
    } else {
      pendingRestExercise = exercise
      pendingWarmup = draft
      showStartWorkoutAlert = true
    }
  }

  private func logWarmupAndRest(_ draft: SessionWarmupDraft, exercise: ExerciseTemplate) {
    guard isStarted, !isApplyingRemote else { return }
    seedWarmupDrafts(for: exercise)
    // The row list is the local draft. Updating it in place keeps the same row identity.
    // The entry shares its id, so the Watch still knows which one it is after a relaunch.
    let entryID = draft.id
    updateWarmup(draft.id, exerciseID: exercise.id) { $0.entryID = entryID }
    guard store.logWarmupSet(
      exercise: exercise,
      reps: draft.reps,
      weightKg: draft.weightKg,
      hasOwnWeight: draft.hasOwnWeight,
      id: entryID
    ) != nil else {
      updateWarmup(draft.id, exerciseID: exercise.id) { $0.entryID = nil }
      return
    }
    undoStack.append(.activatedSet(exerciseID: exercise.id, entryID: entryID, warmupDraftID: draft.id))
    playLogSetHaptic()
    speakLogSet()
    revealLoggedExerciseCard(exercise)
    beginRest(draft.restSeconds, after: exercise, isWarmup: true)
  }

  private func rollRestKicker() {
    if usesInlineExerciseActions {
      inlineRestCaption = WorkoutInlineExerciseAction.restCaption(avoiding: inlineRestCaption)
    }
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
    if usesClassicSession {
      guard exercisePageIndex < pagedExercises.count - 1 else { return }
      moveExercise(by: 1)
      return
    }
    guard let exercise = nextIncompleteExercise else { return }
    focusExercise(exercise.id)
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

  private func endSession(then close: () -> Void) {
    guard isStarted else { return }
    sessionStartedAt = nil
    restTimer.reset()
    intelligentRound = nil
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = nil
    showRestSheet = false
    didAnnounceStart = false
    close()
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
    if exercise.plannedSets.indices.contains(index) { updated.plannedSets.remove(at: index) }
    saveExercise(updated)
    pushLocalSession()
    publishLiveActivity()
  }

  private func requestRest(for exercise: ExerciseTemplate, reps: Int, weightKg: Double) {
    if ownsRest(exercise), restTimer.isActive || isRecovering {
      restExpansionRequest += 1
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
      pendingWarmup = nil
      showStartWorkoutAlert = true
    }
  }

  private func toggleSet(exercise: ExerciseTemplate, index: Int, reps: Int, weightKg: Double) {
    let completed = store.completedSets(for: exercise)
    if index < completed {
      store.setCompletedCount(for: exercise, count: index)
      setDrafts[exercise.id] = nil
      noteNumbersChanged(exercise.id)
      if ownsRest(exercise) { endPhoneOwnedRest() }
      pushLocalSession()
      publishLiveActivity()
      return
    }
    if index == completed, !isRestRunning || ownsRest(exercise) {
      requestRest(for: exercise, reps: reps, weightKg: weightKg)
    }
  }

  private func confirmStartAndRest() {
    let exercise = pendingRestExercise
    let reps = pendingRestReps
    let weight = pendingRestWeightKg
    let warmup = pendingWarmup
    pendingRestExercise = nil
    pendingRestReps = nil
    pendingRestWeightKg = nil
    pendingWarmup = nil
    beginSession()
    if let exercise, let warmup {
      logWarmupAndRest(warmup, exercise: exercise)
    } else if let exercise {
      startRest(exercise: exercise, reps: reps, weightKg: weight)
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
    let changesSets = r.exercises[idx].plannedSets != updated.plannedSets
    r.exercises[idx] = updated
    store.updateRoutine(r)
    if changesSets { noteNumbersChanged(updated.id) }
  }

  /// The Watch keeps its own copy of the routine during a workout, so it has to be told.
  private func noteNumbersChanged(_ id: UUID) {
    let now = Date()
    numbersChangedAt[id] = now
    numbersChange = now
  }

  private func noteWarmupsChanged(_ id: UUID) {
    let now = Date()
    warmupsChangedAt[id] = now
    numbersChange = now
  }

  /// Warmups changed or logged on the Watch. Says whether one was logged there.
  private func takeWarmups(_ warmups: [UUID: WarmupList]) -> Bool {
    var logged = false
    for exercise in exercises {
      guard let new = warmups[exercise.id],
        new.changedAt > warmupsChangedAt[exercise.id] ?? .distantPast
      else { continue }
      warmupsChangedAt[exercise.id] = new.changedAt
      let entries = store.warmupEntries(for: exercise)
      for entry in entries where !new.sets.contains(where: { $0.id == entry.id && $0.isDone }) {
        store.removeEntry(id: entry.id)
        undoStack.removeAll {
          if case let .activatedSet(_, entryID, _) = $0 { return entryID == entry.id }
          return false
        }
      }
      for set in new.sets where set.isDone && !entries.contains(where: { $0.id == set.id }) {
        store.logWarmupSet(
          exercise: exercise,
          reps: set.reps,
          weightKg: set.weightKg,
          hasOwnWeight: set.hasOwnWeight,
          id: set.id
        )
        logged = true
      }
      warmupDrafts[exercise.id] = new.sets.map {
        SessionWarmupDraft(
          id: $0.id,
          reps: $0.reps,
          weightKg: $0.weightKg,
          restSeconds: $0.restSeconds ?? exercise.restSeconds,
          entryID: $0.isDone ? $0.id : nil,
          hasOwnWeight: $0.hasOwnWeight
        )
      }
    }
    return logged
  }

  /// The Watch opens its workout a moment later than this phone, and misses what changed
  /// before that. Its next message shows it.
  private func resendIfWatchIsBehind(_ p: SessionSyncPayload) {
    guard let theirs = p.warmups else { return }
    let isBehind = p.completedByExercise.keys.contains { id in
      numbersChangedAt[id] ?? .distantPast > p.setNumbers?[id]?.changedAt ?? .distantPast
        || warmupsChangedAt[id] ?? .distantPast > theirs[id]?.changedAt ?? .distantPast
    }
    if isBehind { numbersChange = Date() }
  }

  /// Numbers changed on the Watch before the set was logged. The last change wins.
  private func takeNumbers(_ numbers: [UUID: SetNumbers]) {
    for exercise in exercises {
      guard let new = numbers[exercise.id],
        new.changedAt > numbersChangedAt[exercise.id] ?? .distantPast
      else { continue }
      numbersChangedAt[exercise.id] = new.changedAt
      let completed = store.completedSets(for: exercise)
      guard new.sets.indices.contains(completed) else { continue }
      let next = new.sets[completed]
      setDrafts[exercise.id] = SessionSetDraft(completedSets: completed, reps: next.reps, weightKg: next.weightKg)
    }
  }

  private func makeSessionPayload() -> SessionSyncPayload {
    var counts: [UUID: Int] = [:]
    var loggedSets: [UUID: [SetTarget]] = [:]
    var setNumbers: [UUID: SetNumbers] = [:]
    var warmups: [UUID: WarmupList] = [:]
    for ex in currentRoutine.exercises {
      let entries = store.setEntries(for: ex)
      counts[ex.id] = entries.count
      loggedSets[ex.id] = entries.enumerated().map { index, entry in
        SetTarget(reps: entry.reps, weightKg: entry.weightKg, restSeconds: ex.plannedSet(index).restSeconds)
      }
      if let changedAt = warmupsChangedAt[ex.id] {
        warmups[ex.id] = WarmupList(
          sets: warmupRows(for: ex).map {
            WarmupSet(
              id: $0.id,
              reps: $0.reps,
              weightKg: $0.weightKg,
              isDone: $0.entryID != nil,
              restSeconds: $0.restSeconds,
              hasOwnWeight: $0.hasOwnWeight
            )
          },
          changedAt: changedAt
        )
      }
      if let changedAt = numbersChangedAt[ex.id] {
        setNumbers[ex.id] = SetNumbers(sets: bensoletaTargets(of: withBensoletaPlan(ex)), changedAt: changedAt)
      }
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
      workoutScene: workoutScene,
      intelligentRest: unansweredRound,
      settledRestId: settledRoundID,
      loggedSets: loggedSets,
      setNumbers: setNumbers,
      warmups: warmups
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
    let draft = setDraft(for: exercise)
    guard let entryID = store.logSet(
      exercise: exercise,
      setNumber: already + 1,
      reps: reps ?? max(1, draft.reps),
      weightKg: weightKg ?? max(0, draft.weightKg)
    ) else { return }
    undoStack.append(.activatedSet(exerciseID: exercise.id, entryID: entryID, warmupDraftID: nil))
    setDrafts[exercise.id] = nil
    playLogSetHaptic()
    speakLogSet()
    revealLoggedExerciseCard(exercise)
    beginRest(exercise.plannedSet(already).restSeconds, after: exercise, isWarmup: false, presentSheet: presentSheet)
  }

  private func beginRest(
    _ seconds: Int,
    after exercise: ExerciseTemplate,
    isWarmup: Bool,
    presentSheet: Bool = false
  ) {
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
      continueWithoutRest(to: partner.id)
      return
    }
    // "No rest" after this set, as in a drop set.
    guard seconds > 0 else {
      continueWithoutRest(to: exerciseAfterRest(of: exercise) ?? exercise.id)
      return
    }
    let rest = TimeInterval(min(seconds, 3600))
    // A warmup barely moves the heart, so it always gets the countdown.
    if followsHeart, !isWarmup {
      beginIntelligentRest(IntelligentRestRound(exerciseId: exercise.id, plannedRest: rest))
      return
    }
    startCountdown(rest, for: exercise.id)
    if presentSheet, !usesInlineExerciseActions { showRestSheet = true }
  }

  private func startCountdown(_ seconds: TimeInterval, for exerciseID: UUID) {
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    rollRestKicker()
    phoneOwnsRest = true
    activeRestExerciseId = exerciseID
    restSheetExerciseId = exerciseID
    restTimer.start(duration: seconds)
    pushLocalSession()
    publishLiveActivity()
  }

  /// Where the next set is once `exercise` has rested: back to the superset partner,
  /// the same exercise, or the next one still open. Nil when nothing is left.
  private func exerciseAfterRest(of exercise: ExerciseTemplate) -> UUID? {
    if let partner = currentRoutine.partnerAfterRest(of: exercise, completed: store.completedSets(for:)) {
      return partner.id
    }
    if store.completedSets(for: exercise) < exercise.targetSets { return exercise.id }
    return nextIncompleteExercise(after: exercise)?.id
  }

  /// Set logged with no rest after it — go straight to the exercise of the next one.
  private func continueWithoutRest(to exerciseID: UUID) {
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = exerciseID
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      let impact = UIImpactFeedbackGenerator(style: .medium)
      impact.prepare()
      impact.impactOccurred(intensity: 0.9)
    }
    focusExercise(exerciseID)
    pushLocalSession()
    publishLiveActivity()
  }

  private var isRecovering: Bool { intelligentRound?.stage == .recovering }

  private var isRestRunning: Bool { restTimer.isActive || restTimer.isFinished || isRecovering }

  /// Exercise the current rest belongs to, countdown or not.
  private var restOwnerId: UUID? {
    isRecovering ? intelligentRound?.exerciseId : activeRestExerciseId
  }

  /// Card that shows the rest bar. The last set of an exercise closes its card and moves
  /// the screen to the next one, so the bar goes along.
  private var restCardID: UUID? {
    let ownerID = intelligentRound?.exerciseId ?? (isRestRunning ? activeRestExerciseId : nil)
    guard let owner = exercises.first(where: { $0.id == ownerID }), isExerciseComplete(owner) else { return ownerID }
    return exerciseAfterRest(of: owner) ?? ownerID
  }

  private func ownsRest(_ exercise: ExerciseTemplate) -> Bool {
    isRestRunning && restOwnerId == exercise.id
  }

  // MARK: - Intelligent rest

  /// The heart rate comes from the Watch. Fake zones stand in for it in the simulator.
  private var followsHeart: Bool { intelligentRestEnabled && (hasWatch || testsHeartHere) }

  /// No Watch and fake zones on: this phone runs the rule itself.
  private var testsHeartHere: Bool {
#if DEBUG
    HeartRateZoneDebug.cyclingEnabled && !hasWatch
#else
    false
#endif
  }

  /// The round started here, until the Watch mentions it.
  private var unansweredRound: IntelligentRestRound? {
    intelligentRound?.id == unansweredRoundID ? intelligentRound : nil
  }

  /// Log Set here starts a rest with no countdown. The Watch takes it from there.
  private func beginIntelligentRest(_ round: IntelligentRestRound) {
    restTimer.reset()
    localRestStartedAt = round.startedAt
    restGeneration += 1
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = round.exerciseId
    unansweredRoundID = testsHeartHere ? nil : round.id
    intelligentRound = round
    pushLocalSession()
    publishLiveActivity()
  }

  /// Takes this round off the screen for good, whatever late messages say.
  private func settleRound() {
    guard let round = intelligentRound else { return }
    settledRoundID = round.id
    intelligentRound = nil
  }

  /// The heart cannot tell when this rest is over, so the clock finishes it.
  private func fallBackToCountdown(from round: IntelligentRestRound) {
    let remaining = round.plannedRemaining()
    settleRound()
    if remaining >= 1 {
      startCountdown(remaining, for: round.exerciseId)
    } else {
      moveOnAfterRest(of: round.exerciseId)
      pushLocalSession()
      publishLiveActivity()
    }
  }

  /// Takes the round the Watch reports. Messages can arrive twice, late, or out of
  /// order, so older ones and rounds already settled here are ignored.
  private func applyRemoteRound(_ p: SessionSyncPayload, sentAt: Date) {
    guard sentAt >= lastRoundSentAt else { return }
    lastRoundSentAt = sentAt
    let round = p.intelligentRest.flatMap {
      $0.id == settledRoundID || $0.remainingLifetime() <= 0 ? nil : $0
    }
    if let unansweredRound {
      // Sent before the Watch heard about the set logged here.
      guard let round, round.startedAt >= unansweredRound.startedAt else { return }
    }
    guard round != intelligentRound else {
      if round != nil { unansweredRoundID = nil }
      return
    }
    unansweredRoundID = nil
    if let round {
      if restTimer.isActive || restTimer.isFinished {
        // A countdown from an earlier Log Set. Skipping it would play "rest over".
        restTimer.reset()
        phoneOwnsRest = false
        activeRestExerciseId = nil
      }
      restSheetExerciseId = round.exerciseId
    }
    let ended = round == nil ? intelligentRound : nil
    if let round, round.stage == .done, let shown = intelligentRound, shown.id == round.id, shown.stage != .done {
      RestHaptics.playLift()
    }
    intelligentRound = round
    if let ended, p.restRemaining == nil { moveOnAfterRest(of: ended.exerciseId) }
  }

  /// Clock side of a round on this phone: the intro ends, "Time to lift" goes away, and
  /// a Watch that says nothing does not hold the rest forever.
  private func followIntelligentRound() async {
    guard let round = intelligentRound else { return }
    if round.stage == .recovering {
      try? await Task.sleep(for: .seconds(round.introRemaining()))
      guard !Task.isCancelled else { return }
      publishLiveActivity()
#if DEBUG
      if testsHeartHere {
        await followFakeHeart(through: round)
        return
      }
#endif
      let untilTimeout = max(0, IntelligentRestRound.answerTimeout - round.elapsed())
      try? await Task.sleep(for: .seconds(untilTimeout))
      guard !Task.isCancelled else { return }
      if unansweredRound != nil {
        fallBackToCountdown(from: round)
        return
      }
      try? await Task.sleep(for: .seconds(round.remainingLifetime()))
    } else {
      try? await Task.sleep(for: .seconds(IntelligentRestRound.doneDuration))
    }
    guard !Task.isCancelled else { return }
    settleRound()
    moveOnAfterRest(of: round.exerciseId)
    publishLiveActivity()
  }

#if DEBUG
  /// What the Watch does with a round, driven by the fake heart zones, so the whole
  /// flow can be walked through on a phone-only session in the simulator.
  private func followFakeHeart(through round: IntelligentRestRound) async {
    var detector = IntelligentRestDetector(round: round)
    while !Task.isCancelled {
      switch detector.update(zone: hkManager.heartRateZone?.rawValue, at: Date()) {
      case .resting:
        try? await Task.sleep(for: .seconds(1))
      case .ready:
        intelligentRound?.stage = .done
        RestHaptics.playLift()
        publishLiveActivity()
        return
      case .countdown:
        fallBackToCountdown(from: round)
        return
      }
    }
  }
#endif

  private func restCountdown(for exercise: ExerciseTemplate) -> String? {
    guard ownsRest(exercise) else { return nil }
    return restTimer.isFinished ? "DONE" : restTimer.formattedTime
  }

  private func endPhoneOwnedRest() {
    restPoseStartedAt = nil
    settleRound()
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
      restSeconds: restPanelExercise.map { $0.plannedSet(store.completedSets(for: $0)).restSeconds } ?? 0,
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
    intelligentRound = nil
    phoneOwnsRest = false
    activeRestExerciseId = nil
    restSheetExerciseId = nil
    showRestSheet = false
  }

  private func finishRestFlash() {
    restPoseStartedAt = nil
    let ownerID = restOwnerId ?? restSheetExerciseId
    settleRound()
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    moveOnAfterRest(of: ownerID)
    markRestClearedLocally()
    pushLocalSession()
    publishLiveActivity()
  }

  private func moveOnAfterRest(of ownerID: UUID?) {
    if let ex = restPanelExercise, store.completedSets(for: ex) >= ex.targetSets {
      restSheetExerciseId = firstIncompleteExerciseId
    }
    if firstIncompleteExerciseId == nil {
      showRestSheet = false
    }
    // Superset: rest ran after the second half of the round — return to the partner.
    if let ownerID,
      let owner = currentRoutine.exercises.first(where: { $0.id == ownerID }),
      let partner = currentRoutine.partnerAfterRest(of: owner, completed: store.completedSets(for:))
    {
      restSheetExerciseId = partner.id
      focusExercise(partner.id)
    }
  }

  private func logSetFromRestPanel() {
    guard let exercise = restPanelExercise else { return }
    startRest(exercise: exercise)
  }

  private func cover() {
    isCovered = true
    onFinishCovered()
  }

  private func celebrateCompletion() {
    guard allSetsComplete, !isCelebrating else { return }
    // The news cards can take a while, and that time is not workout time.
    let end = Date()
    store.activeSessionEndedAt = end
    finishStats = WorkoutFinishStats(
      duration: currentElapsed,
      activeCalories: hkManager.activeCalories,
      averageHeartRate: hkManager.heartRate,
      startedAt: sessionStartedAt,
      endedAt: end,
      workoutTitle: currentRoutine.name
    )
    isCelebrating = true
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
      heartRateZone: hkManager.heartRateZone,
      round: intelligentRound,
      followsHeart: followsHeart
    )
  }

  private func handleLiveStartRest() {
    guard isStarted, !isApplyingRemote else { return }
    if restTimer.isActive || isRecovering { return }
    let snapId = WorkoutLiveSnapshot.load()?.currentExerciseId
    let exercise = currentRoutine.exercises.first(where: { $0.id == snapId })
      ?? currentRoutine.exercises.first(where: { store.completedSets(for: $0) < $0.targetSets })
    guard let exercise else { return }
    startRest(exercise: exercise, presentSheet: false)
  }

  /// Darwin notify is missed if the session view was not in memory yet.
  private func catchUpLiveStartRestIfNeeded() {
    guard let snap = WorkoutLiveSnapshot.load() else { return }
    guard snap.isResting || hasUnloggedSet(in: snap) else { return }
    handleLiveStartRest()
  }

  /// A set logged on the Lock Screen starts no countdown right before a drop, or when
  /// the heart decides. The only trace of it is one set more than the store has.
  private func hasUnloggedSet(in snap: WorkoutLiveSnapshot.Payload) -> Bool {
    guard snap.routineId == routine.id, let live = snap.current,
      let exercise = currentRoutine.exercises.first(where: { $0.id == live.id })
    else { return false }
    let completed = store.completedSets(for: exercise)
    return live.completedSets == completed + 1
      && (snap.followsHeart == true || exercise.plannedSet(completed).restSeconds == 0)
  }

  private func handleLiveSkipRest() {
    guard isStarted, !isApplyingRemote, isRestRunning else { return }
    endPhoneOwnedRest()
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    if let sentAt = p.sentAt {
      guard sentAt > lastReceivedSentAt else { return }
      lastReceivedSentAt = sentAt
    }
    let setsBefore = sessionCompletedSets
    if let scene = p.workoutScene, !scene.isEmpty {
      workoutScene = scene
    }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    // Sent before the Watch heard about the set logged here, so its counts miss it.
    let predatesRound = unansweredRound.map { $0.id != p.intelligentRest?.id } ?? false
    if sentAt >= lastAppliedCountsSentAt, !predatesRound {
      lastAppliedCountsSentAt = sentAt
      store.mergeRemoteSessionCounts(
        p.completedByExercise,
        numbers: p.loggedSets,
        routineId: routine.id,
        exercises: currentRoutine.exercises
      )
    } else {
      // Stale payload — never drop local sets.
      for ex in currentRoutine.exercises {
        let remote = p.completedByExercise[ex.id] ?? 0
        let local = store.completedSets(for: ex)
        if remote > local {
          store.setCompletedCount(for: ex, count: remote, numbers: p.loggedSets?[ex.id])
        }
      }
    }
    if let numbers = p.setNumbers { takeNumbers(numbers) }
    // Logged on the Watch: he celebrates here too.
    let loggedWarmup = p.warmups.map(takeWarmups) ?? false
    if loggedWarmup || sessionCompletedSets > setsBefore { speakLogSet() }
    resendIfWatchIsBehind(p)
    if let hr = p.heartRate {
      hkManager.applyMirroredHeartRate(hr, zone: p.heartRateZone)
    }
    applyRemoteRound(p, sentAt: sentAt)

    if let rem = p.restLeft() {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive || isRecovering, sentAt < localRestStartedAt { return }
      if restTimer.alreadyRanOut(remaining: rem) { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      settleRound()
      let shouldRollKicker = !restTimer.isActive
      phoneOwnsRest = false
      activeRestExerciseId = p.restExerciseId
      restSheetExerciseId = p.restExerciseId ?? restSheetExerciseId
      restTimer.follow(remaining: min(max(rem, 1), 3600))
      if shouldRollKicker { rollRestKicker() }
      if !usesInlineExerciseActions { showRestSheet = true }
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive {
      // Within a second of zero this clock gets there by itself, last tap and buzz included.
      if !restTimer.isAboutToEnd { restTimer.skip() }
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

private struct LoggedEdit: Equatable {
  var setNumber: Int
  var isWeight: Bool
}

private struct SessionSetDraft {
  let completedSets: Int
  var reps: Int
  var weightKg: Double
}

private struct SessionWarmupDraft: Identifiable {
  let id: UUID
  var reps: Int
  var weightKg: Double
  var restSeconds: Int
  var entryID: UUID?
  var hasOwnWeight: Bool?
}

private struct ExerciseHeaderPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background {
        RoundedRectangle(cornerRadius: 12)
          .fill(.white.opacity(configuration.isPressed ? 0.12 : 0))
          .allowsHitTesting(false)
      }
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

private struct SessionSetTile: View {
  enum Mark {
    case number(Int)
    case checkmark
  }

  var mark: Mark
  var isHighlighted: Bool
  var emphasizesBorder = false
  @ScaledMetric(relativeTo: .body) private var cellHeight: CGFloat = 44

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12)
    let size = max(44, cellHeight)
    ZStack(alignment: .top) {
      shape.fill(.white.opacity(0.72))
      Group {
        switch mark {
        case .number(let number): Text("\(number)")
        case .checkmark: Image(systemName: "checkmark")
        }
      }
      .font(.subheadline.weight(.bold))
      .foregroundStyle(isHighlighted ? .black : .white)
      .frame(maxWidth: .infinity)
      .frame(height: size - 6)
      .background(isHighlighted ? FocusedWorkoutChrome.sessionMint : FocusedWorkoutChrome.sessionCellFill, in: shape)
      .overlay {
        shape.strokeBorder(.white, lineWidth: emphasizesBorder ? 4 : 2)
      }
    }
    .frame(width: size, height: size)
  }
}

private struct SessionExerciseBoard: View {
  let exercise: ExerciseTemplate
  let completedSets: Int
  var loggedEntries: [SetEntry] = []
  var warmups: [SessionWarmupDraft] = []
  var isResting: Bool = false
  var canToggleNextSet: Bool
  var canLogWarmup = true
  var showsActiveSetStyle = false
  var isActiveExercise = false
  @Binding var draft: SessionSetDraft
  var onToggleSet: (_ index: Int, _ reps: Int, _ weightKg: Double) -> Void
  var onToggleWarmup: (SessionWarmupDraft) -> Void
  var onUpdateEntry: (_ entryID: UUID, _ reps: Int, _ weightKg: Double) -> Void = { _, _, _ in }
  var onSave: (ExerciseTemplate) -> Void

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
  @State private var weightInput: String?
  /// Which logged set number is being corrected, and which of its two cells.
  @State private var loggedEdit: LoggedEdit?
  /// The set whose rest is being changed.
  @State private var restPickerSet: Int?
  @ScaledMetric(relativeTo: .body) private var cellHeight: CGFloat = 44
  /// Gap from the set square to the reps field. Grid spacing is 10, so the column pad makes up the rest.
  private let setToRepsGap: CGFloat = 48
  private let fieldWidth: CGFloat = 80
  private var setColumnPad: CGFloat { setToRepsGap - 10 }

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
      GridRow {
        ForEach(["SETS", "REPS", measurementSystem == .metric ? "KG" : "LB", "REST"], id: \.self) { label in
          Text(label)
            .font(.footnote.weight(.bold))
            .tracking(0.8)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: label == "SETS" ? nil : fieldWidth)
            .frame(minWidth: label == "SETS" ? 44 : 0, alignment: label == "SETS" ? .leading : .center)
            .padding(.trailing, label == "SETS" ? setColumnPad : 0)
            .accessibilityHidden(true)
        }
      }

      ForEach(warmups) { warmup in
        GridRow {
          warmupButton(warmup)
            .padding(.trailing, setColumnPad)
          metricCell {
            metricText("\(warmup.reps)")
              .accessibilityLabel("Warmup reps, \(warmup.reps)")
          }
          metricCell {
            let weight = WeightFormatting.displayText(kg: warmup.weightKg, system: measurementSystem)
            metricText(weight)
              .accessibilityLabel("Warmup weight, \(weight) \(measurementSystem.subtitle)")
          }
          metricCell {
            metricText("\(exercise.restSeconds) S")
              .accessibilityLabel("Warmup rest, \(warmup.restSeconds) seconds")
          }
        }
      }

      ForEach(0..<max(0, exercise.targetSets), id: \.self) { index in
        let entry = loggedEntries.first { $0.setNumber == index + 1 }
        let rest = exercise.plannedSet(index).restSeconds
        GridRow {
          setButton(at: index)
            .padding(.trailing, setColumnPad)

          if index == completedSets {
            metricCell {
              NumberPadTextField(text: repsText, keyboard: .numberPad, fontSize: 15, minimumHeight: 44)
                .accessibilityLabel("Reps for set \(index + 1)")
            }
            metricCell {
              NumberPadTextField(text: weightText, keyboard: .decimalPad, fontSize: 15, minimumHeight: 44)
                .accessibilityLabel("Weight in \(measurementSystem.subtitle) for set \(index + 1)")
            }
          } else if let entry {
            loggedCell(entry: entry, isWeight: false)
            loggedCell(entry: entry, isWeight: true)
          } else {
            let target = exercise.plannedSet(index, carrying: draft.reps, weightKg: draft.weightKg, from: completedSets)
            let displayedReps = max(1, target.reps)
            let displayWeight = WeightFormatting.displayText(kg: target.weightKg, system: measurementSystem)
            metricCell {
              metricText("\(displayedReps)")
                .accessibilityLabel("Set \(index + 1), \(displayedReps) reps")
            }
            metricCell {
              metricText(displayWeight)
                .accessibilityLabel("Set \(index + 1), \(displayWeight) \(measurementSystem.subtitle)")
            }
          }

          Button {
            restPickerSet = index
          } label: {
            metricCell {
              metricText(rest == 0 ? "–" : "\(rest) S")
            }
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(rest == 0 ? "No rest after set \(index + 1)" : "Rest after set \(index + 1), \(rest) seconds")
        }
      }
    }
    .foregroundStyle(.white)
    .transaction { $0.animation = nil }
    .onChange(of: completedSets) {
      weightInput = nil
      loggedEdit = nil
    }
    .onChange(of: measurementSystem) { weightInput = nil }
    .sheet(isPresented: Binding(get: { restPickerSet != nil }, set: { if !$0 { restPickerSet = nil } })) {
      let index = restPickerSet ?? 0
      RestDurationPickerSheet(seconds: exercise.plannedSet(index).restSeconds) { value in
        var updated = exercise
        let rests = exercise.plannedSets.map(\.restSeconds).settingRest(value, at: index)
        updated.plannedSets = zip(exercise.plannedSets, rests).map { set, rest in
          SetTarget(reps: set.reps, weightKg: set.weightKg, restSeconds: rest)
        }
        onSave(updated)
      }
    }
  }

  private func warmupButton(_ warmup: SessionWarmupDraft) -> some View {
    let done = warmup.entryID != nil
    let active = showsActiveSetStyle && isActiveExercise && !isResting && canToggleNextSet
      && warmup.id == warmups.first(where: { $0.entryID == nil })?.id
    let shape = RoundedRectangle(cornerRadius: 12)
    return Button {
      onToggleWarmup(warmup)
    } label: {
      ZStack(alignment: .top) {
        shape.fill(.white.opacity(0.72))
        Image(systemName: "flame.fill")
          .font(.subheadline.bold())
          .foregroundStyle(done || active ? .black : .white)
          .frame(maxWidth: .infinity)
          .frame(height: max(44, cellHeight) - 6)
          .background(
            done
              ? Color(red: 250 / 255, green: 226 / 255, blue: 76 / 255)
              : (active ? FocusedWorkoutChrome.sessionMint : FocusedWorkoutChrome.sessionCellFill),
            in: shape
          )
          .overlay {
            shape.strokeBorder(.white, lineWidth: active && differentiateWithoutColor ? 4 : 2)
          }
      }
      .frame(width: max(44, cellHeight), height: max(44, cellHeight))
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(!done && !canLogWarmup)
    .accessibilityLabel(done ? "Warmup set, completed" : "Warmup set")
    .accessibilityAddTraits(done || active ? .isSelected : [])
  }

  private func setButton(at index: Int) -> some View {
    let done = index < completedSets
    let current = !isResting && index == completedSets
    let active = showsActiveSetStyle && isActiveExercise && current && canToggleNextSet
      && warmups.allSatisfy { $0.entryID != nil }

    return Button {
      onToggleSet(index, max(1, draft.reps), max(0, draft.weightKg))
    } label: {
      SessionSetTile(
        mark: done && (showsActiveSetStyle || differentiateWithoutColor) ? .checkmark : .number(index + 1),
        isHighlighted: done || active,
        emphasizesBorder: active && differentiateWithoutColor
      )
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(index == completedSets && !canToggleNextSet)
    .accessibilityLabel(done ? "Set \(index + 1), completed" : "Set \(index + 1)")
    .accessibilityAddTraits((showsActiveSetStyle ? active : current) ? .isSelected : [])
  }

  /// A logged set's number: reads as text, turns into a field when tapped. The
  /// Watch logs sets from heart rate, so reps and kg land here for the fix.
  @ViewBuilder
  private func loggedCell(entry: SetEntry, isWeight: Bool) -> some View {
    let editing = loggedEdit == LoggedEdit(setNumber: entry.setNumber, isWeight: isWeight)
    let value = isWeight
      ? WeightFormatting.displayText(kg: entry.weightKg, system: measurementSystem)
      : "\(entry.reps)"
    if editing {
      metricCell {
        NumberPadTextField(
          text: loggedValue(entry: entry, isWeight: isWeight),
          keyboard: isWeight ? .decimalPad : .numberPad,
          fontSize: 15,
          minimumHeight: 44
        )
        .accessibilityLabel(isWeight ? "Weight for set \(entry.setNumber)" : "Reps for set \(entry.setNumber)")
      }
    } else {
      Button {
        loggedEdit = LoggedEdit(setNumber: entry.setNumber, isWeight: isWeight)
      } label: {
        metricCell {
          metricText(value)
            .accessibilityLabel(
              isWeight
                ? "Set \(entry.setNumber), \(value) \(measurementSystem.subtitle). Tap to edit."
                : "Set \(entry.setNumber), \(entry.reps) reps. Tap to edit."
            )
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
    }
  }

  private func loggedValue(entry: SetEntry, isWeight: Bool) -> Binding<String> {
    Binding(
      get: {
        isWeight
          ? WeightFormatting.displayText(kg: entry.weightKg, system: measurementSystem)
          : "\(entry.reps)"
      },
      set: { raw in
        let weightKg: Double
        let reps: Int
        if isWeight {
          let normalized = raw.replacingOccurrences(of: ",", with: ".")
          let filtered = normalized.filter { $0.isNumber || $0 == "." }
          guard let display = Double(filtered) else { return }
          weightKg = WeightFormatting.kgValue(
            display: min(999, max(0, display)),
            system: measurementSystem
          )
          reps = entry.reps
        } else {
          guard let parsed = Int(raw.filter(\.isNumber)) else { return }
          reps = min(999, max(1, parsed))
          weightKg = entry.weightKg
        }
        onUpdateEntry(entry.id, reps, weightKg)
      }
    )
  }

  private func metricCell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content()
      .frame(width: fieldWidth, height: max(44, cellHeight))
      .background(FocusedWorkoutChrome.sessionFieldFill, in: .rect(cornerRadius: 12))
  }

  private func metricText(_ value: String) -> some View {
    Text(value)
      .font(.subheadline.weight(.bold))
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.65)
  }

  private var repsText: Binding<String> {
    Binding(
      get: { "\(max(0, draft.reps))" },
      set: { raw in
        draft.reps = min(999, max(0, Int(raw.filter(\.isNumber)) ?? 0))
      }
    )
  }

  private var weightText: Binding<String> {
    Binding(
      get: { weightInput ?? WeightFormatting.displayText(kg: draft.weightKg, system: measurementSystem) },
      set: { raw in
        weightInput = raw
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        let filtered = normalized.filter { $0.isNumber || $0 == "." }
        guard let display = Double(filtered) else { return }
        draft.weightKg = WeightFormatting.kgValue(
          display: min(999, max(0, display)),
          system: measurementSystem
        )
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
          SessionSupersetTag(text: supersetLabel)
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
    let clamped = min(max(total, 0), 600)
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
            // Zero is "no rest": the next set comes right away.
            onCommit(min(minutes * 60 + seconds, 600))
            dismiss()
          }
          .foregroundStyle(.white)
        }
      }
    }
    .presentationDetents([.height(280)])
    .presentationDragIndicator(.visible)
    .preferredColorScheme(.dark)
    .tint(.white)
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

private struct SessionSupersetTag: View {
  var text: String

  var body: some View {
    Label(text, systemImage: "link")
      .font(.footnote.weight(.semibold))
      .foregroundStyle(.white)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .background(FocusedWorkoutChrome.sessionCellFill, in: .rect(cornerRadius: 12))
  }
}

private struct SessionExerciseTitle: View {
  var name: String
  var progress: String
  var centered = false
  var onRename: (String) -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 24
  @State private var isEditing = false
  @State private var draft = ""
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      if isEditing {
        VStack(alignment: centered ? .center : .leading, spacing: 4) {
          progressLabel

          TextField("Exercise name", text: $draft)
            .font(.system(size: size, weight: .bold).leading(.tight))
            .multilineTextAlignment(centered ? .center : .leading)
            .foregroundStyle(.white)
            .focused($focused)
            .onAppear { focused = true }
            .submitLabel(.done)
            .onSubmit { commitRename() }
            .onChange(of: focused) { _, isFocused in
              if !isFocused { commitRename() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 10))
        }
      } else {
        Button {
          draft = name
          isEditing = true
        } label: {
          VStack(alignment: centered ? .center : .leading, spacing: 4) {
            progressLabel

            Text(name)
              .font(.system(size: centered ? 32 : size, weight: .bold).leading(.tight))
              .multilineTextAlignment(centered ? .center : .leading)
              .foregroundStyle(.white)
              .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, minHeight: 56, alignment: centered ? .top : .topLeading)
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(progress)
        .accessibilityHint("Double tap to rename")
      }
    }
    .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    .onChange(of: name) { _, newName in
      guard !isEditing else { return }
      draft = newName
    }
  }

  private var progressLabel: some View {
    Text(progress)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.white)
  }

  private func commitRename() {
    guard isEditing else { return }
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    isEditing = false
    focused = false
    if trimmed.isEmpty {
      draft = name
      return
    }
    guard trimmed != name else { return }
    onRename(trimmed)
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
