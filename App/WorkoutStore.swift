import Foundation

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?

  @ObservationIgnored private let storeURL: URL
  @ObservationIgnored private static let clearedSeedKey = "quickset_clearedSeed_v1"
  @ObservationIgnored private var deletedRoutineIDs: [UUID] = []
  @ObservationIgnored private var historyGeneration: Int = 0

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
    load()
    migrateClearSeedIfNeeded()
  }

#if DEBUG
  /// Xcode canvas only — temp file, never the on-device save.
  init(previewRoutine: WorkoutRoutine) {
    storeURL = FileManager.default.temporaryDirectory.appendingPathComponent("quickset_preview.json")
    routines = [previewRoutine]
    activeSession = WorkoutSession(routineId: previewRoutine.id, routineName: previewRoutine.name)
  }
#endif

  private func migrateClearSeedIfNeeded() {
    guard !UserDefaults.standard.bool(forKey: Self.clearedSeedKey) else { return }
    routines = []
    UserDefaults.standard.set(true, forKey: Self.clearedSeedKey)
    persistLocally()
  }

  static func nextRoutine(in routines: [WorkoutRoutine]) -> WorkoutRoutine? {
    guard !routines.isEmpty else { return nil }
    guard let lastIdx = routines.indices.max(by: {
      (routines[$0].lastSessionDate ?? .distantPast) <
      (routines[$1].lastSessionDate ?? .distantPast)
    }), routines[lastIdx].lastSessionDate != nil else {
      return routines.first
    }
    return routines[(lastIdx + 1) % routines.count]
  }

  func startSession(routine: WorkoutRoutine) {
    activeSession = WorkoutSession(routineId: routine.id, routineName: routine.name)
    persistLocally()
  }

  func finishSession(activeCalories: Double? = nil) {
    guard var session = activeSession else { return }
    session.endDate = Date()
    session.activeCalories = activeCalories
    if let idx = routines.firstIndex(where: { $0.id == session.routineId }) {
      routines[idx].lastSessionDate = session.endDate
      routines[idx].updatedAt = session.endDate
    }
    sessions.append(session)
    activeSession = nil
    save()
  }

  func discardActiveSession() {
    guard activeSession != nil else { return }
    activeSession = nil
    persistLocally()
  }

  func logSet(exercise: ExerciseTemplate, setNumber: Int, reps: Int, weightKg: Double) {
    guard var session = activeSession else { return }
    session.entries.append(
      SetEntry(
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        setNumber: setNumber,
        reps: reps,
        weightKg: weightKg
      )
    )
    // Reassign so @Observable notices the optional struct mutation.
    activeSession = session
  }

  func completedSets(for exercise: ExerciseTemplate) -> Int {
    activeSession?.entries.filter { $0.exerciseId == exercise.id }.count ?? 0
  }

  func setEntries(for exercise: ExerciseTemplate) -> [SetEntry] {
    activeSession?.entries.filter { $0.exerciseId == exercise.id } ?? []
  }

  /// Copies `reps` / `weightKg` onto every logged set of this exercise.
  func applySetValues(for exercise: ExerciseTemplate, reps: Int, weightKg: Double) {
    guard var session = activeSession else { return }
    session.entries = session.entries.map { entry in
      guard entry.exerciseId == exercise.id else { return entry }
      var updated = entry
      updated.reps = reps
      updated.weightKg = weightKg
      return updated
    }
    activeSession = session
  }

  /// Drops the set at `index` (0-based) and renumbers the rest.
  func removeSet(for exercise: ExerciseTemplate, at index: Int) {
    guard var session = activeSession else { return }
    var seen = 0
    var next: [SetEntry] = []
    var number = 1
    for entry in session.entries {
      guard entry.exerciseId == exercise.id else {
        next.append(entry)
        continue
      }
      if seen == index {
        seen += 1
        continue
      }
      var updated = entry
      updated.setNumber = number
      number += 1
      next.append(updated)
      seen += 1
    }
    session.entries = next
    activeSession = session
  }

  /// Sets completed count for an exercise (adds placeholder entries or trims from the end).
  func setCompletedCount(for exercise: ExerciseTemplate, count: Int) {
    guard activeSession != nil else { return }
    let target = max(0, min(count, exercise.targetSets))
    let local = completedSets(for: exercise)
    if target > local {
      for k in local..<target {
        logSet(
          exercise: exercise,
          setNumber: k + 1,
          reps: exercise.targetReps,
          weightKg: exercise.targetWeightKg
        )
      }
    } else if target < local {
      trimSets(for: exercise, keeping: target)
    }
  }

  private func trimSets(for exercise: ExerciseTemplate, keeping count: Int) {
    guard var session = activeSession else { return }
    var kept = 0
    var next: [SetEntry] = []
    next.reserveCapacity(session.entries.count)
    for entry in session.entries {
      if entry.exerciseId == exercise.id {
        if kept < count {
          next.append(entry)
          kept += 1
        }
      } else {
        next.append(entry)
      }
    }
    session.entries = next
    activeSession = session
  }

  func mergeRemoteSessionCounts(_ remote: [UUID: Int], routineId: UUID, exercises: [ExerciseTemplate]) {
    guard activeSession?.routineId == routineId else { return }
    for ex in exercises {
      let remoteCount = min(max(0, remote[ex.id] ?? 0), ex.targetSets)
      setCompletedCount(for: ex, count: remoteCount)
    }
  }

  func ensureRoutineFromRemote(_ r: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == r.id }) {
      routines[idx] = r
    } else {
      routines.append(r)
    }
    save()
  }

  func addRoutine(_ routine: WorkoutRoutine) {
    var next = routine
    next.updatedAt = Date()
    deletedRoutineIDs.removeAll { $0 == next.id }
    routines.append(next)
    save()
  }

  func updateRoutine(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      var next = routine
      next.updatedAt = Date()
      routines[idx] = next
      save()
    }
  }

  func deleteRoutine(at offsets: IndexSet) {
    let ids = offsets.map { routines[$0].id }
    for id in ids where !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.remove(atOffsets: offsets)
    save()
  }

  func deleteRoutine(id: UUID) {
    if !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.removeAll { $0.id == id }
    save()
  }

  func deleteAllRoutines() {
    removeTestSessions()
    let keepActiveRoutine = shouldKeepActiveSession
    if activeSession != nil, !keepActiveRoutine {
      discardActiveSession()
    }
    let keepId = keepActiveRoutine ? activeSession?.routineId : nil
    for id in routines.map(\.id) where id != keepId && !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.removeAll { $0.id != keepId }
    save()
  }

  /// Adds new routines, or replaces exercises when the routine name already exists.
  func importRoutines(_ incoming: [WorkoutRoutine]) {
    for incoming in incoming {
      if let idx = routines.firstIndex(where: {
        $0.name.localizedCaseInsensitiveCompare(incoming.name) == .orderedSame
      }) {
        var existing = routines[idx]
        existing.exercises = incoming.exercises
        existing.updatedAt = Date()
        routines[idx] = existing
      } else {
        routines.append(incoming)
      }
    }
    save()
  }

  /// Merges HealthKit-imported sessions. Skips duplicates by `healthKitUUID` or start time.
  @discardableResult
  func importHealthSessions(_ incoming: [WorkoutSession]) -> Int {
    var added = 0
    for session in incoming {
      if let hk = session.healthKitUUID,
         sessions.contains(where: { $0.healthKitUUID == hk }) {
        continue
      }
      // Avoid double-counting a QuickSet session already finished locally.
      let nearDuplicate = sessions.contains {
        abs($0.startDate.timeIntervalSince(session.startDate)) < 120
      }
      if nearDuplicate { continue }
      sessions.append(session)
      added += 1
    }
    if added > 0 { save() }
    return added
  }

  func updateLatestSessionCalories(_ kcal: Double, matchingStart start: Date) {
    guard let idx = sessions.indices.reversed().first(where: {
      abs(sessions[$0].startDate.timeIntervalSince(start)) < 180
    }) else { return }
    if let existing = sessions[idx].activeCalories, existing > 0 { return }
    sessions[idx].activeCalories = kcal
    persistLocally()
  }

  func applyCaloriesUpdates(_ updates: [(UUID, Double)]) {
    guard !updates.isEmpty else { return }
    var changed = false
    for (id, kcal) in updates {
      guard let idx = sessions.firstIndex(where: { $0.id == id }) else { continue }
      if sessions[idx].activeCalories == nil {
        sessions[idx].activeCalories = kcal
        changed = true
      }
    }
    if changed { persistLocally() }
  }

  /// Removes past sessions only — routines and an in-progress session stay.
  /// Keeps workouts that ran 15 minutes or longer (likely real training).
  func clearHistory() {
    removeTestSessions()
    persistLocally()
  }

  var hasTestSessions: Bool {
    sessions.contains(where: \.isTestSession)
  }

  /// Drops in-app history shorter than 15 minutes. Longer sessions stay.
  private func removeTestSessions() {
    let before = sessions.count
    sessions.removeAll(where: \.isTestSession)
    if sessions.count != before {
      historyGeneration += 1
    }
  }

  private var shouldKeepActiveSession: Bool {
    guard let active = activeSession else { return false }
    return !active.isTestSession
  }

  func cloudSnapshot() -> CloudStoreSnapshot {
    CloudStoreSnapshot(
      routines: routines,
      sessions: sessions,
      deletedRoutineIDs: deletedRoutineIDs,
      historyGeneration: historyGeneration
    )
  }

  func mergeCloudSnapshot(_ cloud: CloudStoreSnapshot) {
    let merged = CloudStoreSnapshot.merge(local: cloudSnapshot(), cloud: cloud)
    routines = merged.routines
    sessions = merged.sessions
    deletedRoutineIDs = merged.deletedRoutineIDs
    historyGeneration = merged.historyGeneration
    persistLocally(pushCloud: false)
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode(CloudStoreSnapshot.self, from: data)
    else { return }
    routines = stored.routines
    sessions = stored.sessions
    deletedRoutineIDs = stored.deletedRoutineIDs
    historyGeneration = stored.historyGeneration
  }

  func save() {
    persistLocally()
    Task { @MainActor in
      PhoneSyncService.shared.pushRoutines(routines)
    }
  }

  private func persistLocally(pushCloud: Bool = true) {
    let snapshot = cloudSnapshot()
    try? JSONEncoder().encode(snapshot).write(to: storeURL)
    // if pushCloud {
    //   Task { @MainActor in
    //     CloudSyncService.shared.schedulePush()
    //   }
    // }
  }
}
