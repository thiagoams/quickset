import SwiftUI

struct WorkoutSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  var onBegin: () -> Void
  var onEnd: () -> Void
  var onFinish: (_ didStart: Bool) -> Void
  var onComplete: () -> Void

  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @State private var isStarted: Bool
  @State private var restTimer = RestTimerManager()
  @State private var elapsed: TimeInterval = 0
  @State private var elapsedTimer: Timer?
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var showRoutineForm = false
  @State private var showRestSheet = false
  @State private var showStartWorkoutAlert = false
  @State private var confirmEndSession = false
  @State private var pendingRestExercise: ExerciseTemplate?
  /// True when this phone started the current rest (sheet dismiss/skip may end it).
  @State private var phoneOwnsRest = false
  /// Exercise that owns the rest, whether started here or mirrored from Watch.
  @State private var activeRestExerciseId: UUID?
  @State private var isCelebrating = false

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    onBegin: @escaping () -> Void,
    onEnd: @escaping () -> Void,
    onFinish: @escaping (_ didStart: Bool) -> Void,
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

  /// Live copy from the store so inline edits (reps/kg/sets/rest) show up immediately.
  private var currentRoutine: WorkoutRoutine {
    store.routines.first(where: { $0.id == routine.id }) ?? routine
  }

  var body: some View {
    ZStack {
      sessionStack
      if isCelebrating {
        WorkoutCelebrationOverlay()
          .ignoresSafeArea()
      }
    }
  }

  private var sessionStack: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          if !allSetsComplete {
            sessionControlButton
              .padding(.bottom, isStarted ? 12 : 12)
          }

          if isStarted {
            Text(formattedElapsed)
              .font(.qsNumber(12))
              .monospacedDigit()
              .foregroundStyle(.secondary)
              .padding(.bottom, 12)

            CharacterProgressCard(
              name: characterName,
              progress: CharacterProgress(
                completedSets: sessionCompletedSets,
                totalSets: sessionTargetSets
              ),
              heartRate: hkManager.heartRate,
              zone: hkManager.heartRateZone,
              style: .phone,
              restStartedAt: restTimer.isActive ? restTimer.startedAt : nil
            )
            .padding(.bottom, 20)
          }

          ForEach(currentRoutine.exercises) { exercise in
            sectionDivider

            ExerciseCard(
              exercise: exercise,
              completedSets: store.completedSets(for: exercise),
              ownsRest: ownsRest(exercise),
              restCountdown: restCountdown(for: exercise),
              isOtherRestActive: isRestRunning && activeRestExerciseId != exercise.id,
              onStartRest: { requestRest(for: exercise) },
              onSave: { updated in saveExercise(updated) }
            )
          }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
      }
      .background(Color.black.ignoresSafeArea())
      .navigationTitle(currentRoutine.name)
      .qsLargeTitle()
      .navigationBarBackButtonHidden(true)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            onFinish(isStarted)
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel("Back")
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            showRoutineForm = true
          } label: {
            Image(systemName: "pencil")
          }
          .accessibilityLabel("Edit routine")
        }
      }
      .preferredColorScheme(.dark)
    .sheet(isPresented: $showRoutineForm) {
      RoutineFormView(editing: currentRoutine)
        .environment(store)
    }
    .sheet(isPresented: $showRestSheet, onDismiss: dismissRestSheet) {
      RestSheet(
        timer: restTimer,
        showsAdjustButtons: false,
        onSkip: {
          endPhoneOwnedRest()
          showRestSheet = false
        },
        onClose: {
          showRestSheet = false
        }
      )
      .presentationDetents([.height(250)])
      .presentationCornerRadius(0)
      .presentationDragIndicator(.hidden)
      .presentationBackground(Color.brand)
    }
    .onAppear {
      PhoneSyncService.shared.activate()
      if isStarted {
        beginTrackingClock()
        catchUpLiveStartRestIfNeeded()
        publishLiveActivity()
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active, isStarted {
        catchUpLiveStartRestIfNeeded()
        publishLiveActivity()
      }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished {
        pushLocalSession()
        publishLiveActivity()
      }
    }
    .alert("Start workout?", isPresented: $showStartWorkoutAlert) {
      Button("Start") { confirmStartAndRest() }
      Button("Cancel", role: .cancel) { pendingRestExercise = nil }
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
    .safeAreaInset(edge: .bottom) {
      if allSetsComplete, !isCelebrating {
        URockButton(action: celebrateCompletion)
          .padding(.horizontal, 20)
          .padding(.top, 8)
          .padding(.bottom, 10)
          .background(Color.black)
      }
    }
    .allowsHitTesting(!isCelebrating)
    }
  }

  private var sessionControlButton: some View {
    Button(action: isStarted ? { confirmEndSession = true } : beginSession) {
      if isStarted {
        Text("END")
          .font(.system(size: 20, weight: .black))
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 18)
          .background(Color.red)
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      } else {
        Label("START WORKOUT", systemImage: "dumbbell.fill")
          .font(.system(size: 20, weight: .black))
          .foregroundStyle(.black)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 18)
          .background(Color.routineGreen)
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
    }
    .buttonStyle(.plain)
  }

  private func beginSession() {
    guard !isStarted else { return }
    isStarted = true
    elapsed = 0
    onBegin()
    beginTrackingClock()
    publishLiveActivity()
  }

  private func endSession() {
    guard isStarted else { return }
    elapsedTimer?.invalidate()
    elapsedTimer = nil
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    showRestSheet = false
    isStarted = false
    onEnd()
  }

  private func requestRest(for exercise: ExerciseTemplate) {
    if ownsRest(exercise) {
      presentRestSheet()
      return
    }
    if isStarted {
      startRest(exercise: exercise)
    } else {
      pendingRestExercise = exercise
      showStartWorkoutAlert = true
    }
  }

  private func presentRestSheet() {
    // Interactive dismiss can swallow a same-turn `isPresented = true`.
    if showRestSheet {
      showRestSheet = false
    }
    DispatchQueue.main.async {
      showRestSheet = true
    }
  }

  private func confirmStartAndRest() {
    let exercise = pendingRestExercise
    pendingRestExercise = nil
    beginSession()
    if let exercise {
      startRest(exercise: exercise)
    }
  }

  private func beginTrackingClock() {
    elapsedTimer?.invalidate()
    elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in elapsed += 1 }
    pushLocalSession()
  }

  private var sectionDivider: some View {
    Rectangle()
      .fill(Color.white.opacity(0.15))
      .frame(height: 1)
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
      restGeneration: restGeneration
    )
  }

  /// Same contract as Watch `startRest`: tapping Rest means the set is done.
  private func startRest(exercise: ExerciseTemplate, presentSheet: Bool = true) {
    guard isStarted, !isApplyingRemote else { return }
    let already = store.completedSets(for: exercise)
    guard already < exercise.targetSets else { return }
    store.logSet(
      exercise: exercise,
      setNumber: already + 1,
      reps: exercise.targetReps,
      weightKg: exercise.targetWeightKg
    )
    if allSetsComplete {
      clearRestForCompletion()
      pushLocalSession()
      publishLiveActivity()
      return
    }
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    phoneOwnsRest = true
    activeRestExerciseId = exercise.id
    let rest = min(max(exercise.restSeconds, 1), 3600)
    restTimer.start(duration: TimeInterval(rest))
    if presentSheet { showRestSheet = true }
    pushLocalSession()
    publishLiveActivity()
  }

  private func dismissRestSheet() {
    // Swiping the sheet away keeps the countdown on the exercise button.
    // Only a finished rest is cleared so the next set can start.
    if restTimer.isFinished {
      endPhoneOwnedRest()
    }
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
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    pushLocalSession()
    publishLiveActivity()
  }

  private func pushLocalSession() {
    guard isStarted, !isApplyingRemote else { return }
    PhoneSyncService.shared.pushSession(makeSessionPayload())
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

  private func clearRestForCompletion() {
    restTimer.reset()
    phoneOwnsRest = false
    activeRestExerciseId = nil
    showRestSheet = false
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
      isRestFinished: restTimer.isFinished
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
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    store.mergeRemoteSessionCounts(p.completedByExercise, routineId: routine.id, exercises: currentRoutine.exercises)

    if let rem = p.restRemaining, rem >= 1 {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      phoneOwnsRest = false
      activeRestExerciseId = p.restExerciseId
      restTimer.start(duration: min(max(rem, 1), 3600))
      showRestSheet = true
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
      restTimer.reset()
      phoneOwnsRest = false
      activeRestExerciseId = nil
      showRestSheet = false
    }
    publishLiveActivity()
  }

  private var formattedElapsed: String {
    let m = Int(elapsed) / 60
    let s = Int(elapsed) % 60
    return String(format: "%d:%02d ELAPSED", m, s)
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

struct ExerciseCard: View {
  let exercise: ExerciseTemplate
  let completedSets: Int
  /// This card owns the in-progress rest — button stays tappable to reopen the sheet.
  var ownsRest: Bool
  /// Live countdown when `ownsRest` (`DONE` at zero).
  var restCountdown: String?
  var isOtherRestActive: Bool
  var onStartRest: () -> Void
  var onSave: (ExerciseTemplate) -> Void

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @State private var isEditing = false
  @State private var draftReps = 0
  @State private var draftWeight = 0.0
  @State private var draftSets = 0
  @State private var draftRest = 0

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }
  private var allDone: Bool { completedSets >= exercise.targetSets }
  private var canTapRest: Bool { ownsRest || (!isOtherRestActive && !allDone) }
  private var restLooksActive: Bool { allDone || canTapRest }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .top) {
        Text(exercise.name)
          .font(.title3.bold())
          .foregroundStyle(.white)
        Spacer()
        editSaveButton
      }

      if isEditing {
        editContent
      } else {
        displayContent
        restButton
      }
    }
    .padding(.vertical, 24)
  }

  // MARK: Display state

  private var displayContent: some View {
    HStack(alignment: .top, spacing: 40) {
      metric(label: "REPS", value: "\(exercise.targetReps)")
      metric(label: measurementSystem.weightLabel, value: WeightFormatting.displayText(kg: exercise.targetWeightKg, system: measurementSystem))
      Spacer()
      VStack(alignment: .leading, spacing: 10) {
        ForEach(0..<exercise.targetSets, id: \.self) { i in
          HStack(spacing: 8) {
            setCheckbox(done: i < completedSets)
            Text("Set \(i + 1)")
              .font(.caption)
              .foregroundStyle(.white)
          }
        }
      }
    }
  }

  private func metric(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label)
        .font(.caption.bold())
        .tracking(1)
        .foregroundStyle(.secondary)
      Text(value)
        .font(.qsNumber(44))
        .foregroundStyle(.white)
        .monospacedDigit()
    }
  }

  private func setCheckbox(done: Bool) -> some View {
    RoundedRectangle(cornerRadius: 3)
      .fill(done ? Color.brand : .clear)
      .frame(width: 16, height: 16)
      .overlay {
        RoundedRectangle(cornerRadius: 3)
          .strokeBorder(done ? Color.brand : .white.opacity(0.6), lineWidth: 1.5)
      }
  }

  private var restButton: some View {
    Button(action: { if !allDone || ownsRest { onStartRest() } }) {
      HStack(spacing: 8) {
        Image(systemName: restSymbol)
        Text(restLabel)
          .font(.qsNumber(17))
          .monospacedDigit()
          .contentTransition(.numericText(countsDown: true))
          .animation(.linear(duration: 0.1), value: restLabel)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 14)
      .background(Color.brand.opacity(restLooksActive ? 1 : 0.35))
      .clipShape(RoundedRectangle(cornerRadius: 10))
      .contentShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .disabled(!canTapRest && !allDone)
    .accessibilityAddTraits(.isButton)
  }

  private var restSymbol: String {
    if allDone && !ownsRest { return "checkmark" }
    return ownsRest ? "timer" : "play.fill"
  }

  private var restLabel: String {
    if allDone && !ownsRest { return "Completed" }
    return restCountdown ?? "Rest \(exercise.restSeconds)s"
  }

  // MARK: Edit state

  private var editSaveButton: some View {
    Button(isEditing ? "Save" : "Edit") {
      if isEditing {
        var updated = exercise
        updated.targetReps = draftReps
        updated.targetWeightKg = draftWeight
        updated.targetSets = draftSets
        updated.restSeconds = draftRest
        onSave(updated)
        isEditing = false
      } else {
        draftReps = exercise.targetReps
        draftWeight = exercise.targetWeightKg
        draftSets = exercise.targetSets
        draftRest = exercise.restSeconds
        isEditing = true
      }
    }
    .font(.subheadline.bold())
    .foregroundStyle(.black)
    .padding(.horizontal, 16)
    .padding(.vertical, 7)
    .background(Color.brandYellow)
    .clipShape(RoundedRectangle(cornerRadius: 7))
    .buttonStyle(.plain)
  }

  private var editContent: some View {
    VStack(spacing: 20) {
      HStack(alignment: .top, spacing: 24) {
        stepperMetric(label: "REPS", value: "\(draftReps)") {
          draftReps = max(1, draftReps - 1)
        } onPlus: {
          draftReps = min(100, draftReps + 1)
        }

        stepperMetric(label: measurementSystem.weightLabel, value: WeightFormatting.displayText(kg: draftWeight, system: measurementSystem)) {
          let step = WeightFormatting.step(system: measurementSystem)
          let display = WeightFormatting.displayValue(kg: draftWeight, system: measurementSystem)
          draftWeight = WeightFormatting.kgValue(display: max(0, display - step), system: measurementSystem)
        } onPlus: {
          let step = WeightFormatting.step(system: measurementSystem)
          let display = WeightFormatting.displayValue(kg: draftWeight, system: measurementSystem)
          draftWeight = WeightFormatting.kgValue(display: min(999, display + step), system: measurementSystem)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      stepperRow(text: "\(draftSets) Sets") {
        draftSets = max(1, draftSets - 1)
      } onPlus: {
        draftSets = min(10, draftSets + 1)
      }

      stepperRow(text: "Rest \(draftRest)s") {
        draftRest = max(15, draftRest - 15)
      } onPlus: {
        draftRest = min(600, draftRest + 15)
      }
    }
  }

  private func stepperMetric(
    label: String,
    value: String,
    onMinus: @escaping () -> Void,
    onPlus: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(label)
        .font(.caption.bold())
        .tracking(1)
        .foregroundStyle(.secondary)
      HStack(spacing: 10) {
        squareButton("minus", action: onMinus)
        Text(value)
          .font(.qsNumber(32))
          .foregroundStyle(.white)
          .monospacedDigit()
          .frame(minWidth: 44)
        squareButton("plus", action: onPlus)
      }
    }
  }

  private func stepperRow(
    text: String,
    onMinus: @escaping () -> Void,
    onPlus: @escaping () -> Void
  ) -> some View {
    HStack {
      squareButton("minus", action: onMinus)
      Spacer()
      Text(text)
        .font(.title3)
        .foregroundStyle(.white)
        .monospacedDigit()
      Spacer()
      squareButton("plus", action: onPlus)
    }
  }

  private func squareButton(_ systemName: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.body.bold())
        .foregroundStyle(.black)
        .frame(width: 40, height: 40)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
  }
}

/// Native rest `.sheet` content.
/// - Home (yellow tile): `showsAdjustButtons == true` → ±30 between countdown and Skip.
/// - Workout exercise rest: no ±30, tighter stack.
struct RestSheet: View {
  @Bindable var timer: RestTimerManager
  var showsAdjustButtons: Bool = false
  var onAdjust: (TimeInterval) -> Void = { _ in }
  var onSkip: () -> Void
  var onClose: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Text(timer.isFinished ? "DONE" : "RESTING")
          .font(.subheadline.weight(.heavy))
          .tracking(1.5)
          .foregroundStyle(.white)

        HStack {
          Spacer()
          Button(action: onClose) {
            Image(systemName: "xmark")
              .font(.body.bold())
              .foregroundStyle(.white)
              .frame(width: 32, height: 32)
              .background(Color.white.opacity(0.22))
              .clipShape(RoundedRectangle(cornerRadius: 8))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Close")
        }
      }
      .padding(.top, 12)
      .padding(.bottom, 4)

      Text(timer.formattedTime)
        .font(.qsNumber(88))
        .monospacedDigit()
        .foregroundStyle(.white)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: timer.formattedTime)
        .minimumScaleFactor(0.5)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, showsAdjustButtons ? 14 : 16)

      if showsAdjustButtons {
        HStack(spacing: 12) {
          adjustButton(title: "– 30", delta: -30)
          adjustButton(title: "+ 30", delta: 30)
        }
        .padding(.bottom, 16)
      }

      Button(action: onSkip) {
        Label("Skip Rest", systemImage: "forward.fill")
          .font(.headline.bold())
          .foregroundStyle(Color.brand)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 16)
          .background(.white)
          .clipShape(RoundedRectangle(cornerRadius: 14))
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 20)
    .padding(.top, 4)
    .padding(.bottom, 8)
    .safeAreaPadding(.bottom, 4)
    .frame(maxWidth: .infinity)
    .background(Color.brand)
  }

  private func adjustButton(title: String, delta: TimeInterval) -> some View {
    Button {
      onAdjust(delta)
    } label: {
      Text(title)
        .font(.headline.bold())
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .overlay {
          RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.white, lineWidth: 1.5)
        }
    }
    .buttonStyle(.plain)
    .disabled(!timer.isActive)
    .opacity(timer.isActive ? 1 : 0.4)
  }
}
