import Foundation
#if DEBUG && canImport(WatchConnectivity)
import WatchConnectivity
#endif

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?

  @ObservationIgnored private let storeURL: URL

  private struct StoreData: Codable {
    var routines: [WorkoutRoutine]
    var sessions: [WorkoutSession]
  }

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
    load()
    if routines.isEmpty { seedDefaults() }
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
    #if canImport(WatchConnectivity)
    let wc = WCSession.default
    Self.agentDebugNDJSON(
      hypothesisId: "H4",
      location: "App/WorkoutStore.swift:init",
      message: "wc_session_iphone",
      data: [
        "isSupported": "\(WCSession.isSupported())",
        "activationState": "\(wc.activationState.rawValue)",
        "delegateIsNil": "\(wc.delegate == nil)",
      ]
    )
    #endif
    #endif
    // #endregion
  }

  private func seedDefaults() {
    routines = [
      WorkoutRoutine(name: "Chest", exercises: [
        ExerciseTemplate(name: "Bench Press", targetSets: 3, targetReps: 12, targetWeightKg: 16),
        ExerciseTemplate(name: "Incline Bench Press with Dumbbell", targetSets: 3, targetReps: 12, targetWeightKg: 16),
      ]),
      WorkoutRoutine(name: "Back day", exercises: [
        ExerciseTemplate(name: "Pull-ups", targetSets: 3, targetReps: 10, targetWeightKg: 0),
        ExerciseTemplate(name: "Barbell Row", targetSets: 3, targetReps: 12, targetWeightKg: 40),
      ]),
      WorkoutRoutine(name: "Upper body", exercises: [
        ExerciseTemplate(name: "Overhead Press", targetSets: 3, targetReps: 10, targetWeightKg: 30),
        ExerciseTemplate(name: "Lateral Raises", targetSets: 3, targetReps: 15, targetWeightKg: 8),
      ]),
    ]
    save()
  }

  func startSession(routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
    }
    activeSession = WorkoutSession(routineId: routine.id, routineName: routine.name)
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
    Task { @MainActor in
      PhoneSyncService.shared.pushRoutines(routines)
    }
  }

  // #region agent log
  #if DEBUG
  private static func agentDebugNDJSON(hypothesisId: String, location: String, message: String, data: [String: String]) {
    var obj: [String: Any] = [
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
