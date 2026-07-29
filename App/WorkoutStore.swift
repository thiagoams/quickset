import Foundation

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?

  @ObservationIgnored private let storeURL: URL
  @ObservationIgnored private static let clearedSeedKey = "quickset_clearedSeed_v1"
  static let maxRoutines = 3

  private struct StoreData: Codable {
    var routines: [WorkoutRoutine]
    var sessions: [WorkoutSession]
  }

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
    load()
    migrateClearSeedIfNeeded()
    // #region agent log
    #if DEBUG
    Self.agentDebugNDJSON(
      hypothesisId: "H1_H2_H4",
      location: "App/WorkoutStore.swift:init",
      message: "iphone_store_boot",
      data: [
        "storePath": storeURL.path,
        "routineCount": "\(routines.count)",
        "bundleId": Bundle.main.bundleIdentifier ?? "",
        "firstRoutineId": routines.first.map { $0.id.uuidString } ?? "none",
      ]
    )
    #endif
    // #endregion
  }

  private func migrateClearSeedIfNeeded() {
    guard !UserDefaults.standard.bool(forKey: Self.clearedSeedKey) else { return }
    routines = []
    UserDefaults.standard.set(true, forKey: Self.clearedSeedKey)
    persistLocally()
  }

  var canAddRoutine: Bool { routines.count < Self.maxRoutines }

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

  func finishSession() {
    guard var session = activeSession else { return }
    session.endDate = Date()
    sessions.append(session)
    activeSession = nil
    save()
  }

  func logSet(exercise: ExerciseTemplate, setNumber: Int, reps: Int, weightKg: Double) {
    let entry = SetEntry(
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      setNumber: setNumber,
      reps: reps,
      weightKg: weightKg
    )
    activeSession?.entries.append(entry)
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
    guard canAddRoutine else { return }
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
    // #region agent log
    #if DEBUG
    Self.agentDebugNDJSON(
      hypothesisId: "H1_H2",
      location: "App/WorkoutStore.swift:save",
      message: "iphone_persisted",
      data: [
        "routineCount": "\(routines.count)",
        "sessionHistoryCount": "\(sessions.count)",
      ]
    )
    #endif
    // #endregion
  }

  // #region agent log
  #if DEBUG
  private static func agentDebugNDJSON(hypothesisId: String, location: String, message: String, data: [String: String]) {
      let obj: [String: Any] = [
      "sessionId": "6e34f7",
      "hypothesisId": hypothesisId,
      "location": location,
      "message": message,
      "timestamp": Int(Date().timeIntervalSince1970),
      "data": data,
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
    print("[QuickSetAgent]", terminator: "")
    print(line.trimmingCharacters(in: .newlines))
  }
  #endif
  // #endregion
}
