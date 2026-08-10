import SwiftUI

struct WorkoutSessionView: View {
  let routine: WorkoutRoutine
  var onFinish: () -> Void

  @Environment(WorkoutStore.self) private var store
  @State private var restTimer = RestTimerManager()
  @State private var elapsed: TimeInterval = 0
  @State private var elapsedTimer: Timer?
  @State private var activeExercise: ExerciseTemplate?
  @State private var isApplyingRemote = false
  @State private var restGeneration: UInt64 = 0
  @State private var localRestStartedAt = Date.distantPast
  @State private var lastAppliedRestGeneration: UInt64 = 0
  @State private var showRoutineForm = false

  /// Live copy from the store so inline edits (reps/kg/sets/rest) show up immediately.
  private var currentRoutine: WorkoutRoutine {
    store.routines.first(where: { $0.id == routine.id }) ?? routine
  }

  var body: some View {
    ZStack(alignment: .bottom) {
      Color.black.ignoresSafeArea()

      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          topBar
            .padding(.top, 8)

          titleBlock
            .padding(.top, 24)
            .padding(.bottom, 12)

          ForEach(currentRoutine.exercises) { exercise in
            sectionDivider

            ExerciseCard(
              exercise: exercise,
              completedSets: store.completedSets(for: exercise),
              isRestActive: restTimer.isActive && activeExercise?.id == exercise.id,
              onStartRest: {
                let completed = store.completedSets(for: exercise)
                store.logSet(
                  exercise: exercise,
                  setNumber: completed + 1,
                  reps: exercise.targetReps,
                  weightKg: exercise.targetWeightKg
                )
                beginLocalRest(exercise: exercise)
              },
              onSave: { updated in saveExercise(updated) }
            )
          }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 140)
      }

      if restTimer.isActive || restTimer.isFinished {
        RestOverlay(timer: restTimer) {
          restTimer.reset()
          activeExercise = nil
          pushLocalSession()
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
      }
    }
    .animation(.spring(duration: 0.3), value: restTimer.isActive || restTimer.isFinished)
    .sheet(isPresented: $showRoutineForm) {
      RoutineFormView(editing: currentRoutine)
        .environment(store)
    }
    .onAppear {
      PhoneSyncService.shared.activate()
      elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in elapsed += 1 }
      pushLocalSession()
    }
    .onDisappear { elapsedTimer?.invalidate() }
    .onChange(of: restTimer.isFinished) { _, finished in
      if finished { pushLocalSession() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
      guard let p = note.object as? SessionSyncPayload else { return }
      applyRemote(p)
    }
  }

  // MARK: - Header

  private var topBar: some View {
    HStack {
      CircleIconButton(systemName: "chevron.left") { onFinish() }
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

      Text(formattedElapsed)
        .font(.caption.bold())
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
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
    let restEx = (restTimer.isActive ? activeExercise?.id : nil)
    return SessionSyncPayload(
      routineId: routine.id,
      completedByExercise: counts,
      restRemaining: restRem,
      restExerciseId: restEx,
      sentAt: Date(),
      restGeneration: restGeneration
    )
  }

  private func beginLocalRest(exercise: ExerciseTemplate) {
    restTimer.reset()
    localRestStartedAt = Date()
    restGeneration += 1
    activeExercise = exercise
    let rest = min(max(exercise.restSeconds, 1), 3600)
    restTimer.start(duration: TimeInterval(rest))
    pushLocalSession()
  }

  private func pushLocalSession() {
    guard !isApplyingRemote else { return }
    PhoneSyncService.shared.pushSession(makeSessionPayload())
  }

  private func applyRemote(_ p: SessionSyncPayload) {
    guard p.routineId == routine.id else { return }
    let remoteGen = p.restGeneration ?? 0
    let sentAt = p.sentAt ?? .distantPast

    isApplyingRemote = true
    defer { isApplyingRemote = false }
    store.mergeRemoteSessionCounts(p.completedByExercise, routineId: routine.id, exercises: currentRoutine.exercises)

    if let rem = p.restRemaining, let exId = p.restExerciseId, rem >= 1,
       let ex = currentRoutine.exercises.first(where: { $0.id == exId }) {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      activeExercise = ex
      restTimer.start(duration: min(max(rem, 1), 3600))
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
      restTimer.reset()
      activeExercise = nil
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
  var onStartRest: () -> Void
  var onSave: (ExerciseTemplate) -> Void

  @State private var isEditing = false
  @State private var draftReps = 0
  @State private var draftWeight = 0.0
  @State private var draftSets = 0
  @State private var draftRest = 0

  private var allDone: Bool { completedSets >= exercise.targetSets }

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
      metric(label: "KGS", value: Self.kgText(exercise.targetWeightKg))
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
        .font(.system(size: 44, weight: .medium))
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
      Label("Rest \(exercise.restSeconds)s", systemImage: "play.fill")
        .font(.headline)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.brand.opacity(isRestActive || allDone ? 0.35 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .disabled(isRestActive || allDone)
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

        stepperMetric(label: "KGS", value: Self.kgText(draftWeight)) {
          draftWeight = max(0, draftWeight - 2.5)
        } onPlus: {
          draftWeight = min(500, draftWeight + 2.5)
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
          .font(.system(size: 32, weight: .medium))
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

  private static func kgText(_ value: Double) -> String {
    value.truncatingRemainder(dividingBy: 1) == 0
      ? String(Int(value))
      : String(format: "%.1f", value)
  }
}

struct RestOverlay: View {
  @Bindable var timer: RestTimerManager
  var onDismiss: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(timer.isFinished ? "Rest complete!" : "Resting…")
          .font(.subheadline).foregroundStyle(.white)
        Spacer()
        Button("", systemImage: "xmark.circle.fill") { onDismiss() }
          .foregroundStyle(.white.opacity(0.8)).font(.title3)
      }
      .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)

      Text(timer.formattedTime)
        .font(.system(size: 72, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: timer.formattedTime)
        .padding(.vertical, 8)

      Button {
        timer.skip()
        onDismiss()
      } label: {
        Label("Skip Rest", systemImage: "forward.fill")
          .frame(maxWidth: .infinity)
          .padding(.vertical, 14)
          .background(.white)
          .foregroundStyle(Color.brand)
          .clipShape(.rect(cornerRadius: 12))
          .font(.headline)
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 24)
    }
    .background(Color.brand)
    .clipShape(.rect(cornerRadius: 24))
    .shadow(color: .brand.opacity(0.3), radius: 20, y: -4)
  }
}
