import Foundation
#if DEBUG && canImport(WatchConnectivity)
import WatchConnectivity
#endif

@Observable
class WatchStore {
  var routines: [WorkoutRoutine] = []

  @ObservationIgnored private let storeURL: URL

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch.json")
    load()
    if routines.isEmpty { seedDefaults() }
    // #region agent log
    #if DEBUG
    Self.agentDebugNDJSON(
      hypothesisId: "H1_H2_H4",
      location: "Watch/WorkoutStore.swift:init",
      message: "watch_store_boot",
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
      location: "Watch/WorkoutStore.swift:init",
      message: "wc_session_watch",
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

  func markSessionStarted(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
      save()
    }
  }

  func replaceRoutinesFromPhone(_ new: [WorkoutRoutine]) {
    routines = new
    save()
  }

  func ensureRoutineFromRemote(_ r: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == r.id }) {
      routines[idx] = r
    } else {
      routines.append(r)
    }
    save()
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode([WorkoutRoutine].self, from: data)
    else { return }
    routines = stored
  }

  func save() {
    try? JSONEncoder().encode(routines).write(to: storeURL)
    // #region agent log
    #if DEBUG
    Self.agentDebugNDJSON(
      hypothesisId: "H1_H2",
      location: "Watch/WorkoutStore.swift:save",
      message: "watch_persisted",
      data: ["routineCount": "\(routines.count)"]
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
