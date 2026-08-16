import Foundation
import WatchConnectivity

// SessionSyncPayload, RoutinesWirePayload, and the quickSet* notification names
// live in Models.swift, shared with the Watch target.

final class PhoneSyncService: NSObject, WCSessionDelegate {
  static let shared = PhoneSyncService()

  private var routinesProvider: (() -> [WorkoutRoutine])?
  private var pendingRoutines: [WorkoutRoutine]?

  func bind(routinesProvider: @escaping () -> [WorkoutRoutine]) {
    self.routinesProvider = routinesProvider
    Task { @MainActor in
      self.pushRoutines(routinesProvider())
    }
  }

  func activate() {
    guard WCSession.isSupported() else { return }
    let s = WCSession.default
    if s.delegate != nil, !(s.delegate === self) { return }
    s.delegate = self
    s.activate()
  }

  func pushRoutines(_ routines: [WorkoutRoutine]) {
    pendingRoutines = routines
    Task { @MainActor in
      flushPendingRoutinesIfReady()
    }
  }

  private func flushPendingRoutinesIfReady() {
    guard WCSession.default.activationState == .activated else { return }
    let routines = pendingRoutines ?? routinesProvider?() ?? []
    guard let data = try? JSONEncoder().encode(RoutinesWirePayload(routines: routines)) else { return }
    var ctx: [String: Any] = ["qsRoutines": data]
    ctx.merge(Self.preferencesPayload()) { _, new in new }
    try? WCSession.default.updateApplicationContext(ctx)
    WCSession.default.transferUserInfo(ctx)
  }

  /// Sync Character (and future) prefs to Watch without waiting for a routines push.
  func pushPreferences() {
    guard WCSession.isSupported() else { return }
    activate()
    Task { @MainActor in
      flushPendingRoutinesIfReady()
      // CloudPrefsSync.push()
    }
  }

  private static func preferencesPayload() -> [String: Any] {
    let defaults = UserDefaults.standard
    let characterEnabled = defaults.object(forKey: AppPreferenceKey.characterEnabled) as? Bool ?? true
    let name = defaults.string(forKey: AppPreferenceKey.characterName) ?? CharacterDefaults.name
    let catchphrase = defaults.string(forKey: AppPreferenceKey.characterCatchphrase) ?? CharacterDefaults.catchphrase
    let category = defaults.string(forKey: AppPreferenceKey.characterCategory) ?? CharacterDefaults.category
    return [
      "qsCharacterEnabled": characterEnabled,
      "qsCharacterName": name,
      "qsCharacterCatchphrase": catchphrase,
      "qsCharacterCategory": category,
    ]
  }

  private func routinesWireReply() -> [String: Any] {
    let routines = routinesProvider?() ?? pendingRoutines ?? []
    guard let data = try? JSONEncoder().encode(RoutinesWirePayload(routines: routines)) else {
      return Self.preferencesPayload()
    }
    var reply: [String: Any] = ["qsRoutines": data]
    reply.merge(Self.preferencesPayload()) { _, new in new }
    return reply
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

  private func handleSessionData(_ data: Data) {
    guard let p = try? JSONDecoder().decode(SessionSyncPayload.self, from: data) else { return }
    NotificationCenter.default.post(name: .quickSetInboundSession, object: p)
  }

  private func ingest(_ dict: [String: Any]) {
    if let data = dict["qsSession"] as? Data {
      handleSessionData(data)
    }
    if let data = dict["qsSessionStart"] as? Data,
       let routine = try? JSONDecoder().decode(WorkoutRoutine.self, from: data) {
      NotificationCenter.default.post(name: .quickSetRemoteSessionStart, object: routine)
    }
    if let data = dict["qsSessionEnd"] as? Data {
      if let payload = try? JSONDecoder().decode(SessionEndPayload.self, from: data) {
        NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: payload)
      } else if let routineId = try? JSONDecoder().decode(UUID.self, from: data) {
        // Backward compatible with older Watch builds.
        NotificationCenter.default.post(
          name: .quickSetRemoteSessionEnd,
          object: SessionEndPayload(routineId: routineId, activeCalories: nil)
        )
      }
    }
  }

  private func ingestOnMain(_ dict: [String: Any]) {
    if Thread.isMainThread {
      ingest(dict)
    } else {
      DispatchQueue.main.async { [weak self] in self?.ingest(dict) }
    }
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    if message["qsRequestRoutines"] as? Bool == true {
      ingestOnMain(routinesWireReply())
      return
    }
    ingestOnMain(message)
  }

  func session(
    _ session: WCSession,
    didReceiveMessage message: [String: Any],
    replyHandler: @escaping ([String: Any]) -> Void
  ) {
    if message["qsRequestRoutines"] as? Bool == true {
      replyHandler(routinesWireReply())
      return
    }
    ingestOnMain(message)
    replyHandler([:])
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    ingestOnMain(userInfo)
  }

  func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    ingestOnMain(applicationContext)
  }

  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    guard activationState == .activated else { return }
    DispatchQueue.main.async { [weak self] in
      self?.flushPendingRoutinesIfReady()
    }
  }

  func sessionReachabilityDidChange(_ session: WCSession) {
    guard session.isReachable else { return }
    DispatchQueue.main.async { [weak self] in
      self?.flushPendingRoutinesIfReady()
    }
  }

  #if os(iOS)
  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    DispatchQueue.main.async {
      session.delegate = PhoneSyncService.shared
      session.activate()
    }
  }
  #endif //
}
