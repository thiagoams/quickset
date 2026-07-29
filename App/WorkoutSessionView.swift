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

  var body: some View {
    NavigationStack {
      ZStack(alignment: .bottom) {
        ScrollView {
          VStack(spacing: 16) {
            ForEach(routine.exercises) { exercise in
              ExerciseCard(
                exercise: exercise,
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
                }
              )
            }
          }
          .padding()
          .padding(.bottom, 80)
        }
        .background(Color(.systemGroupedBackground))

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
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("", systemImage: "chevron.left") { onFinish() }
        }
        ToolbarItem(placement: .principal) {
          VStack(spacing: 1) {
            Text(routine.name).font(.headline)
            Text(formattedElapsed).font(.caption2).foregroundStyle(.secondary)
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Finish") { onFinish() }
            .bold()
            .foregroundStyle(Color.brand)
        }
      }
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

  private func makeSessionPayload() -> SessionSyncPayload {
    var counts: [UUID: Int] = [:]
    for ex in routine.exercises {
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
    // #region agent log
    #if DEBUG
    restAgentLog("local_rest_start", gen: restGeneration, rem: rest)
    #endif
    // #endregion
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
    store.mergeRemoteSessionCounts(p.completedByExercise, routineId: routine.id, exercises: routine.exercises)

    if let rem = p.restRemaining, let exId = p.restExerciseId, rem >= 1,
       let ex = routine.exercises.first(where: { $0.id == exId }) {
      if remoteGen < lastAppliedRestGeneration { return }
      if restTimer.isActive, sentAt < localRestStartedAt { return }
      lastAppliedRestGeneration = max(lastAppliedRestGeneration, remoteGen)
      activeExercise = ex
      restTimer.start(duration: min(max(rem, 1), 3600))
    } else if restTimer.isActive, sentAt < localRestStartedAt {
      return
    } else if restTimer.isActive || restTimer.isFinished {
      // #region agent log
      #if DEBUG
      restAgentLog("remote_rest_clear", gen: remoteGen, rem: 0)
      #endif
      // #endregion
      restTimer.reset()
      activeExercise = nil
    }
  }

  // #region agent log
  #if DEBUG
  private func restAgentLog(_ message: String, gen: UInt64, rem: Int) {
      let obj: [String: Any] = [
      "sessionId": "6e34f7",
      "hypothesisId": "H_stale_sync",
      "location": "WorkoutSessionView",
      "message": message,
      "timestamp": Int(Date().timeIntervalSince1970 * 1000),
      "data": ["gen": "\(gen)", "rem": "\(rem)", "active": "\(restTimer.isActive)"],
    ]
    guard JSONSerialization.isValidJSONObject(obj),
          let json = try? JSONSerialization.data(withJSONObject: obj),
          var line = String(data: json, encoding: .utf8) else { return }
    line.append("\n")
    let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("quickset_debug_6e34f7.ndjson")
    if !FileManager.default.fileExists(atPath: url.path) {
      FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    guard let h = try? FileHandle(forWritingTo: url) else { return }
    defer { try? h.close() }
    h.seekToEndOfFile()
    if let d = line.data(using: .utf8) { h.write(d) }
  }
  #endif 
  // #endregion

  private var formattedElapsed: String {
    let m = Int(elapsed) / 60
    let s = Int(elapsed) % 60
    return String(format: "%d:%02d ELAPSED", m, s)
  }
}

struct ExerciseCard: View {
  let exercise: ExerciseTemplate
  var isRestActive: Bool
  var onStartRest: () -> Void

  @Environment(WorkoutStore.self) private var store

  var completedSets: Int { store.completedSets(for: exercise) }
  var allDone: Bool { completedSets >= exercise.targetSets }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(exercise.name).font(.title3).bold()
        Spacer()
        Image(systemName: "square.and.pencil").foregroundStyle(.secondary)
      }
      .padding(.horizontal).padding(.top, 16).padding(.bottom, 12)

      Divider()

      HStack {
        Text("Sets").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
        Text("Reps").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        Text("Weight (Kg)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
      }
      .padding(.horizontal).padding(.vertical, 8)

      ForEach(0..<exercise.targetSets, id: \.self) { i in
        SetRow(
          setNumber: i + 1,
          reps: exercise.targetReps,
          weight: exercise.targetWeightKg,
          isActive: i == completedSets && !allDone,
          isCompleted: i < completedSets
        )
      }

      Divider()

      HStack {
        Text("Rest").foregroundStyle(.secondary)
        Spacer()
        Text(formattedRest).monospacedDigit()
        Spacer()
        if allDone {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
        } else {
          Button(isRestActive ? "Pause" : "Start", systemImage: isRestActive ? "pause.fill" : "play.fill") {
            if !isRestActive { onStartRest() }
          }
          .buttonStyle(.borderedProminent)
          .tint(.brand)
          .controlSize(.small)
          .disabled(isRestActive)
        }
      }
      .padding()
    }
    .background(.background)
    .clipShape(.rect(cornerRadius: 16))
    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
  }

  private var formattedRest: String {
    String(format: "%02d:%02d", exercise.restSeconds / 60, exercise.restSeconds % 60)
  }
}

struct SetRow: View {
  let setNumber: Int
  let reps: Int
  let weight: Double
  let isActive: Bool
  let isCompleted: Bool

  var body: some View {
    HStack {
      ZStack {
        Circle()
          .fill(isActive ? Color.brand : Color(.systemGray5))
          .frame(width: 28, height: 28)
        if isCompleted {
          Image(systemName: "checkmark").font(.caption2).bold().foregroundStyle(.secondary)
        } else {
          Text("\(setNumber)").font(.caption).bold()
            .foregroundStyle(isActive ? .white : .brand)
        }
      }
      .frame(width: 44, alignment: .leading)

      Text("\(reps)").frame(maxWidth: .infinity)

      Text(weight == 0 ? "BW" : "\(Int(weight))").frame(maxWidth: .infinity)
    }
    .padding(.horizontal)
    .padding(.vertical, 9)
    .background(isActive ? Color.brand.opacity(0.07) : .clear)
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

