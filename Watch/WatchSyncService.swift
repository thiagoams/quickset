import Foundation
import WatchConnectivity

// SessionSyncPayload, RoutinesWirePayload, and the shared quickSet* notification names
// live in Models.swift (shared with the iPhone target). quickSetSyncStatusChanged is
// Watch-only, so it stays here.
extension Notification.Name {
  static let quickSetSyncStatusChanged = Notification.Name("quickSet.syncStatusChanged")
}

final class WatchSyncService: NSObject, WCSessionDelegate {
  static let shared = WatchSyncService()

  weak var watchStore: WatchStore?
  /// When true, routine list from iPhone is not applied (avoids clobbering an in-flight workout).
  var isWorkoutSessionPresented = false
  private(set) var lastSyncStatus: String = "Waiting…"

  func bind(store: WatchStore) {
    watchStore = store
  }

  func activate() {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    if let delegate = session.delegate, !(delegate === self) { return }
    session.delegate = self
    if session.activationState != .activated {
      session.activate()
    } else {
      Task { @MainActor in self.syncRoutinesFromPhone() }
    }
  }

  @MainActor
  func syncRoutinesFromPhone() {
    setSyncStatus("Syncing…")
    // #region agent log
    QSAgentDebug.log(
      location: "WatchSyncService.syncRoutinesFromPhone",
      message: "watch pulling routines",
      data: [
        "activationState": WCSession.default.activationState.rawValue,
        "reachable": WCSession.default.isReachable,
        "sessionPresented": isWorkoutSessionPresented
      ],
      hypothesisId: "C"
    )
    // #endregion
    applyPendingApplicationContext()
    requestRoutinesFromPhone()
  }

  @MainActor
  private func applyPendingApplicationContext() {
    ingest(WCSession.default.receivedApplicationContext)
  }

  @MainActor
  private func requestRoutinesFromPhone() {
    guard WCSession.default.activationState == .activated else {
      setSyncStatus("Waiting for connection…")
      return
    }
    let request: [String: Any] = ["qsRequestRoutines": true]
    if WCSession.default.isReachable {
      WCSession.default.sendMessage(request, replyHandler: { [weak self] reply in
        self?.ingestOnMain(reply)
      }, errorHandler: { [weak self] _ in
        Task { @MainActor [weak self] in
          self?.setSyncStatus("Phone unreachable — using cached")
          self?.applyPendingApplicationContext()
        }
      })
    } else {
      setSyncStatus("Phone not reachable — using cached")
      applyPendingApplicationContext()
    }
  }

  func pushSession(_ payload: SessionSyncPayload) {
    guard WCSession.default.activationState == .activated else { return }
    guard let data = try? JSONEncoder().encode(payload) else { return }
    let msg: [String: Any] = ["qsSession": data]
    if WCSession.default.isReachable {
      WCSession.default.sendMessage(msg, replyHandler: nil) { _ in }
    }
    WCSession.default.transferUserInfo(msg)
  }

  func pushSessionStart(_ routine: WorkoutRoutine) {
    guard WCSession.default.activationState == .activated else { return }
    guard let data = try? JSONEncoder().encode(routine) else { return }
    let msg: [String: Any] = ["qsSessionStart": data]
    if WCSession.default.isReachable {
      WCSession.default.sendMessage(msg, replyHandler: nil) { _ in }
    }
    WCSession.default.transferUserInfo(msg)
  }

  func pushSessionEnd(routineId: UUID, activeCalories: Double? = nil) {
    guard WCSession.default.activationState == .activated else { return }
    let payload = SessionEndPayload(routineId: routineId, activeCalories: activeCalories)
    guard let data = try? JSONEncoder().encode(payload) else { return }
    let msg: [String: Any] = ["qsSessionEnd": data]
    if WCSession.default.isReachable {
      WCSession.default.sendMessage(msg, replyHandler: nil) { _ in }
    }
    WCSession.default.transferUserInfo(msg)
  }

  @MainActor
  private func applyRoutinesData(_ data: Data) {
    let decoded = try? JSONDecoder().decode(RoutinesWirePayload.self, from: data)
    // #region agent log
    QSAgentDebug.log(
      location: "WatchSyncService.applyRoutinesData",
      message: "watch applying routines",
      data: [
        "sessionPresented": isWorkoutSessionPresented,
        "decodedCount": decoded?.routines.count ?? -1
      ],
      hypothesisId: "E"
    )
    // #endregion
    guard !isWorkoutSessionPresented,
          let p = decoded
    else { return }
    watchStore?.replaceRoutinesFromPhone(p.routines)
    setSyncStatus(p.routines.isEmpty ? "Synced — no routines on iPhone" : "Synced \(p.routines.count) routine(s)")
  }

  private func handleSessionData(_ data: Data) {
    guard let p = try? JSONDecoder().decode(SessionSyncPayload.self, from: data) else { return }
    NotificationCenter.default.post(name: .quickSetInboundSession, object: p)
  }

  @MainActor
  private func ingest(_ dict: [String: Any]) {
    if let enabled = dict["qsCharacterEnabled"] as? Bool {
      UserDefaults.standard.set(enabled, forKey: AppPreferenceKey.characterEnabled)
    }
    if let name = dict["qsCharacterName"] as? String, !name.isEmpty {
      UserDefaults.standard.set(name, forKey: AppPreferenceKey.characterName)
    }
    if let catchphrase = dict["qsCharacterCatchphrase"] as? String, !catchphrase.isEmpty {
      UserDefaults.standard.set(catchphrase, forKey: AppPreferenceKey.characterCatchphrase)
    }
    if let category = dict["qsCharacterCategory"] as? String, !category.isEmpty {
      UserDefaults.standard.set(category, forKey: AppPreferenceKey.characterCategory)
    }
    if let weeklySessions = dict["qsWeeklySessionCount"] as? Int {
      UserDefaults.standard.set(max(0, weeklySessions), forKey: AppPreferenceKey.weeklySessionCount)
    }
    if let data = dict["qsRoutines"] as? Data {
      applyRoutinesData(data)
    }
    if let data = dict["qsSession"] as? Data {
      handleSessionData(data)
    }
    if let data = dict["qsSessionStart"] as? Data,
       let routine = try? JSONDecoder().decode(WorkoutRoutine.self, from: data) {
      NotificationCenter.default.post(name: .quickSetRemoteSessionStart, object: routine)
    }
    if let data = dict["qsSessionEnd"] as? Data {
      if let payload = try? JSONDecoder().decode(SessionEndPayload.self, from: data) {
        NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: payload.routineId)
      } else if let routineId = try? JSONDecoder().decode(UUID.self, from: data) {
        NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: routineId)
      }
    }
  }

  private func ingestOnMain(_ dict: [String: Any]) {
    Task { @MainActor [weak self] in
      self?.ingest(dict)
    }
  }

  @MainActor
  private func setSyncStatus(_ status: String) {
    lastSyncStatus = status
    NotificationCenter.default.post(name: .quickSetSyncStatusChanged, object: status)
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    ingestOnMain(message)
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    ingestOnMain(userInfo)
  }

  func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    ingestOnMain(applicationContext)
  }

  func sessionReachabilityDidChange(_ session: WCSession) {
    guard session.isReachable else { return }
    Task { @MainActor [weak self] in
      self?.syncRoutinesFromPhone()
    }
  }

  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    Task { @MainActor [weak self] in
      guard let self else { return }
      // #region agent log
      QSAgentDebug.log(
        location: "WatchSyncService.activationDidComplete",
        message: "watch WC activation",
        data: [
          "activationState": activationState.rawValue,
          "error": error?.localizedDescription ?? "",
          "reachable": session.isReachable
        ],
        hypothesisId: "A"
      )
      // #endregion
      guard activationState == .activated else {
        self.setSyncStatus(error?.localizedDescription ?? "WC not activated")
        return
      }
      self.syncRoutinesFromPhone()
    }
  }

  #if os(iOS)
  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    DispatchQueue.main.async {
      session.delegate = WatchSyncService.shared
      session.activate()
    }
  }
  #endif
}
