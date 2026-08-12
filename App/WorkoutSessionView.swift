import SwiftUI

struct WorkoutSessionView: View {
  let routine: WorkoutRoutine
  let initiallyStarted: Bool
  var onBegin: () -> Void
  var onFinish: (_ didStart: Bool) -> Void

  @Environment(WorkoutStore.self) private var store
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
  /// Phone-started free rest broadcasts `restExerciseId == nil`. When mirroring a
  /// Watch exercise rest, we keep the remote exercise id so we don't clobber it.
  @State private var phoneOwnsRest = false
  @State private var mirroredRestExerciseId: UUID?

  init(
    routine: WorkoutRoutine,
    initiallyStarted: Bool,
    onBegin: @escaping () -> Void,
    onFinish: @escaping (_ didStart: Bool) -> Void
  ) {
    self.routine = routine
    self.initiallyStarted = initiallyStarted
    self.onBegin = onBegin
    self.onFinish = onFinish
    _isStarted = State(initialValue: initiallyStarted)
  }

  /// Live copy from the store so inline edits (reps/kg/sets/rest) show up immediately.
  private var currentRoutine: WorkoutRoutine {
    store.routines.first(where: { $0.id == routine.id }) ?? routine
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        topBar
          .padding(.top, 8)

        titleBlock
          .padding(.top, 24)

        if !isStarted {
          startWorkoutButton
            .padding(.top, 16)
            .padding(.bottom, 12)
        } else {
          Color.clear.frame(height: 12)
        }

        ForEach(currentRoutine.exercises) { exercise in
          sectionDivider

          ExerciseCard(
            exercise: exercise,
            completedSets: store.completedSets(for: exercise),
            isRestActive: restTimer.isActive || restTimer.isFinished,
            isSessionActive: isStarted,
            onStartRest: {
              guard isStarted else { return }
              beginFreeRest(seconds: exercise.restSeconds)
            },
            onSave: { updated in saveExercise(updated) }
          )
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 40)
    }
    .background(Color.black.ignoresSafeArea())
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
      if isStarted { beginTrackingClock() }
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { pushLocalSession() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      guard isStarted else { return }
      guard let p = note.object as? SessionSyncPayload else { return }
      applyRemote(p)
    }
  }

  // MARK: - Header

  private var topBar: some View {
    HStack {
      CircleIconButton(systemName: "chevron.left") { onFinish(isStarted) }
      Spacer()
      CircleIconButton(systemName: "pencil") { showRoutineForm = true }
    }
  }

  private var titleBlock: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(currentRoutine.name.uppercased())
        .font(.system(size: 42, weight: .black))
        .fontWidth(.compressed)
        .foregroundStyle(.white)
        .lineLimit(2)
        .minimumScaleFactor(0.6)

      if isStarted {
        Text(formattedElapsed)
          .font(.qsNumber(12))
          .monospacedDigit()
          .foregroundStyle(.secondary)
      }
    }
  }

  private var startWorkoutButton: some View {
    Button(action: beginSession) {
      Label("START WORKOUT", systemImage: "dumbbell.fill")
        .font(.system(size: 20, weight: .black))
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(Color.routineGreen)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(.plain)
  }

  private func beginSession() {
    guard !isStarted else { return }
    isStarted = true
    onBegin()
    beginTrackingClock()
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
      restExerciseId: phoneOwnsRest ? nil : mirroredRestExerciseId,
      sentAt: Date(),
      restGeneration: restGeneration
    )
  }

  /// Starts a loose rest timer (not tied to a set/exercise). Duration comes from the
  /// card that was tapped, but the countdown itself is free-floating.
  private func beginFreeRest(seconds: Int) {
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    phoneOwnsRest = true
    mirroredRestExerciseId = nil
    let rest = min(max(seconds, 1), 3600)
    restTimer.start(duration: TimeInterval(rest))
    showRestSheet = true
    pushLocalSession()
  }

  private func dismissRestSheet() {
    // Closing the sheet ends a phone-owned free rest and syncs the clear to Watch.
    // If we're only mirroring a Watch rest, leave that timer alone.
    if phoneOwnsRest {
      endPhoneOwnedRest()
    }
  }

  private func endPhoneOwnedRest() {
    restTimer.reset()
    phoneOwnsRest = false
    mirroredRestExerciseId = nil
    pushLocalSession()
  }

  private func pushLocalSession() {
    guard isStarted, !isApplyingRemote else { return }
    PhoneSyncService.shared.pushSession(makeSessionPayload())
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
      mirroredRestExerciseId = p.restExerciseId
      restTimer.start(duration: min(max(rem, 1), 3600))
      showRestSheet = true
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
      restTimer.reset()
      phoneOwnsRest = false
      mirroredRestExerciseId = nil
      showRestSheet = false
    }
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
  var isRestActive: Bool
  var isSessionActive: Bool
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
  private var canRest: Bool { isSessionActive && !isRestActive && !allDone }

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
    Button(action: onStartRest) {
      HStack(spacing: 8) {
        Image(systemName: "play.fill")
        Text("Rest \(exercise.restSeconds)s")
          .font(.qsNumber(17))
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 14)
      .background(Color.brand.opacity(canRest ? 1 : 0.35))
      .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .disabled(!canRest)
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
