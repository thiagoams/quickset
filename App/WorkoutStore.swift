import Foundation

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?

  @ObservationIgnored private let storeURL: URL
  @ObservationIgnored private static let clearedSeedKey = "quickset_clearedSeed_v1"

  private struct StoreData: Codable {
    var routines: [WorkoutRoutine]
    var sessions: [WorkoutSession]
  }

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
    load()
    migrateClearSeedIfNeeded()
  }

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
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
    }
    activeSession = WorkoutSession(routineId: routine.id, routineName: routine.name)
    save()
  }

  func finishSession(activeCalories: Double? = nil) {
    guard var session = activeSession else { return }
    session.endDate = Date()
    session.activeCalories = activeCalories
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

  func mergeRemoteSessionCounts(_ remote: [UUID: Int], routineId: UUID, exercises: [ExerciseTemplate]) {
    guard activeSession?.routineId == routineId else { return }
    for ex in exercises {
      let remoteCount = remote[ex.id] ?? 0
      let local = completedSets(for: ex)
      guard remoteCount > local else { continue }
      let delta = remoteCount - local
      for k in 0..<delta {
        logSet(exercise: ex, setNumber: local + k + 1, reps: ex.targetReps, weightKg: ex.targetWeightKg)
      }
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
    routines.append(routine)
    save()
  }

  func updateRoutine(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx] = routine
      save()
    }
  }

  func deleteRoutine(at offsets: IndexSet) {
    routines.remove(atOffsets: offsets)
    save()
  }

  func deleteRoutine(id: UUID) {
    routines.removeAll { $0.id == id }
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
        routines[idx] = existing
      } else {
        routines.append(incoming)
      }
    }
    save()
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode(StoreData.self, from: data)
    else { return }
    routines = stored.routines
    sessions = stored.sessions
  }

  func save() {
    persistLocally()
    Task { @MainActor in
      PhoneSyncService.shared.pushRoutines(routines)
    }
  }

  private func persistLocally() {
    let data = StoreData(routines: routines, sessions: sessions)
    try? JSONEncoder().encode(data).write(to: storeURL)
  }
}
