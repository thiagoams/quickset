import Foundation
import WatchConnectivity

// SessionSyncPayload, RoutinesWirePayload, and the quickSet* notification names
// live in Models.swift, shared with the Watch target.

final class PhoneSyncService: NSObject, WCSessionDelegate {
  static let shared = PhoneSyncService()

  private var routinesProvider: (() -> [WorkoutRoutine])?
  private var weeklySessionsProvider: (() -> Int)?
  private var pendingRoutines: [WorkoutRoutine]?

  func bind(
    routinesProvider: @escaping () -> [WorkoutRoutine],
    weeklySessionsProvider: @escaping () -> Int
  ) {
    self.routinesProvider = routinesProvider
    self.weeklySessionsProvider = weeklySessionsProvider
    Task { @MainActor in
      self.pushRoutines(routinesProvider())
    }
  }

  static var isWatchAvailable: Bool {
    guard WCSession.isSupported() else { return false }
    let session = WCSession.default
    return session.isPaired && session.isWatchAppInstalled
  }

  func activate() {
    guard WCSession.isSupported() else {
      // #region agent log
      QSAgentDebug.log(location: "PhoneSyncService.activate", message: "WC not supported", hypothesisId: "A")
      // #endregion
      return
    }
    let s = WCSession.default
    let otherDelegate = s.delegate != nil && !(s.delegate === self)
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.activate",
      message: "activate called",
      data: [
        "activationState": s.activationState.rawValue,
        "otherDelegate": otherDelegate,
        "paired": s.isPaired,
        "watchAppInstalled": s.isWatchAppInstalled,
        "reachable": s.isReachable
      ],
      hypothesisId: "A"
    )
    // #endregion
    if otherDelegate { return }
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
    let state = WCSession.default.activationState
    guard state == .activated else {
      // #region agent log
      QSAgentDebug.log(
        location: "PhoneSyncService.flushPendingRoutinesIfReady",
        message: "skip flush not activated",
        data: ["activationState": state.rawValue],
        hypothesisId: "A"
      )
      // #endregion
      return
    }
    let routines = pendingRoutines ?? routinesProvider?() ?? []
    guard let data = try? JSONEncoder().encode(RoutinesWirePayload(routines: routines)) else { return }
    var ctx: [String: Any] = ["qsRoutines": data]
    ctx.merge(preferencesPayload()) { _, new in new }
    try? WCSession.default.updateApplicationContext(ctx)
    WCSession.default.transferUserInfo(ctx)
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.flushPendingRoutinesIfReady",
      message: "flushed routines",
      data: [
        "count": routines.count,
        "reachable": WCSession.default.isReachable,
        "paired": WCSession.default.isPaired,
        "watchAppInstalled": WCSession.default.isWatchAppInstalled
      ],
      hypothesisId: "B"
    )
    // #endregion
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

  private func preferencesPayload() -> [String: Any] {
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
      "qsWeeklySessionCount": max(0, weeklySessionsProvider?() ?? 0),
    ]
  }

  private func routinesWireReply() -> [String: Any] {
    let routines = routinesProvider?() ?? pendingRoutines ?? []
    guard let data = try? JSONEncoder().encode(RoutinesWirePayload(routines: routines)) else {
      return preferencesPayload()
    }
    var reply: [String: Any] = ["qsRoutines": data]
    reply.merge(preferencesPayload()) { _, new in new }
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
    let state = WCSession.default.activationState
    let reachable = WCSession.default.isReachable
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.pushSessionStart",
      message: "session start",
      data: [
        "activationState": state.rawValue,
        "reachable": reachable,
        "routine": routine.name
      ],
      hypothesisId: "D"
    )
    // #endregion
    guard state == .activated else { return }
    guard let data = try? JSONEncoder().encode(routine) else { return }
    let msg: [String: Any] = ["qsSessionStart": data]
    if reachable {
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
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.didReceiveMessage",
      message: "no-reply message",
      data: ["keys": Array(message.keys), "isRequestRoutines": message["qsRequestRoutines"] as? Bool ?? false],
      hypothesisId: "C"
    )
    // #endregion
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
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.didReceiveMessageReply",
      message: "reply-handler message",
      data: ["keys": Array(message.keys), "isRequestRoutines": message["qsRequestRoutines"] as? Bool ?? false],
      hypothesisId: "C"
    )
    // #endregion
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
    // #region agent log
    QSAgentDebug.log(
      location: "PhoneSyncService.activationDidComplete",
      message: "activation finished",
      data: [
        "activationState": activationState.rawValue,
        "error": error?.localizedDescription ?? "",
        "paired": session.isPaired,
        "watchAppInstalled": session.isWatchAppInstalled,
        "reachable": session.isReachable
      ],
      hypothesisId: "A"
    )
    // #endregion
    guard activationState == .activated else { return }
    DispatchQueue.main.async { [weak self] in
      self?.flushPendingRoutinesIfReady()
      NotificationCenter.default.post(name: .quickSetWatchAvailability, object: nil)
    }
  }

  #if os(iOS)
  func sessionWatchStateDidChange(_ session: WCSession) {
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: .quickSetWatchAvailability, object: nil)
    }
  }
  #endif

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
