import Foundation

@MainActor
@Observable
class WatchStore {
  var routines: [WorkoutRoutine] = []

  @ObservationIgnored private let storeURL: URL

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch.json")
    load()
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
    #endif
    // #endregion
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
