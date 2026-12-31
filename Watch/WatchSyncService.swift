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
    } else if !isWorkoutSessionPresented {
      Task { @MainActor in self.syncRoutinesFromPhone() }
    }
  }

  @MainActor
  func syncRoutinesFromPhone() {
    setSyncStatus("Syncing…")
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

  private var latestCounts: [UUID: Int] = [:]
  private var latestRoutineId: UUID?

  func pushSession(_ payload: SessionSyncPayload) {
    latestCounts = payload.completedByExercise
    latestRoutineId = payload.routineId
    guard WCSession.default.activationState == .activated else { return }
    guard let data = try? JSONEncoder().encode(payload) else { return }
    let msg: [String: Any] = ["qsSession": data]
    if WCSession.default.isReachable {
      WCSession.default.sendMessage(msg, replyHandler: nil) { _ in }
    }
    WCSession.default.transferUserInfo(msg)
  }

  private func resolvedCounts(_ counts: [UUID: Int]?, routineId: UUID) -> [UUID: Int]? {
    if let counts, !counts.isEmpty { return counts }
    if latestRoutineId == routineId, !latestCounts.isEmpty { return latestCounts }
    return counts
  }

  func pushSessionStart(_ routine: WorkoutRoutine) {
    guard let data = try? JSONEncoder().encode(routine) else { return }
    sendWhenActivated(["qsSessionStart": data])
  }

  private var pendingOutbound: [[String: Any]] = []
  private var outboundFlushScheduled = false

  /// Queues until WCSession is activated, then sends once. Retries do not
  /// call transferUserInfo again.
  private func sendWhenActivated(_ msg: [String: Any]) {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    if session.activationState == .activated {
      deliver(msg, on: session)
      return
    }
    pendingOutbound.append(msg)
    activate()
    guard !outboundFlushScheduled else { return }
    outboundFlushScheduled = true
    flushPendingOutbound(attempt: 1)
  }

  private func flushPendingOutbound(attempt: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
      guard let self else { return }
      let session = WCSession.default
      guard session.activationState == .activated else {
        if attempt >= 8 {
          self.pendingOutbound.removeAll()
          self.outboundFlushScheduled = false
          return
        }
        self.flushPendingOutbound(attempt: attempt + 1)
        return
      }
      let queued = self.pendingOutbound
      self.pendingOutbound.removeAll()
      self.outboundFlushScheduled = false
      for msg in queued {
        self.deliver(msg, on: session)
      }
    }
  }

  private func deliver(_ msg: [String: Any], on session: WCSession) {
    if session.isReachable {
      session.sendMessage(msg, replyHandler: nil) { _ in }
    }
    session.transferUserInfo(msg)
  }

  func pushSessionEnd(
    routineId: UUID,
    activeCalories: Double? = nil,
    completedByExercise: [UUID: Int]? = nil,
    startedAt: Date? = nil,
    loggedSets: [UUID: [SetTarget]]? = nil,
    isDiscarded: Bool = false,
    dropsLoggedSets: Bool = false
  ) {
    guard WCSession.default.activationState == .activated else { return }
    let counts = resolvedCounts(completedByExercise, routineId: routineId)
    let payload = SessionEndPayload(
      routineId: routineId,
      activeCalories: activeCalories,
      completedByExercise: counts,
      startedAt: startedAt,
      loggedSets: loggedSets,
      endedAt: Date(),
      isDiscarded: isDiscarded,
      dropsLoggedSets: dropsLoggedSets
    )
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
    guard !isWorkoutSessionPresented,
          let p = decoded
    else { return }
    watchStore?.replaceRoutinesFromPhone(p.routines)
    setSyncStatus(p.routines.isEmpty ? "Synced — no routines on iPhone" : "Synced with iPhone")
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
    if let goal = dict["qsWeeklyGoal"] as? Int, goal > 0 {
      UserDefaults.standard.set(goal, forKey: AppPreferenceKey.weeklyGoal)
    }
    if let stage = dict["qsEvolutionStage"] as? Int {
      UserDefaults.standard.set(stage, forKey: AppPreferenceKey.evolutionStage)
    }
    if let intelligentRest = dict["qsIntelligentRest"] as? Bool {
      UserDefaults.standard.set(intelligentRest, forKey: AppPreferenceKey.intelligentRestEnabled)
    }
    if let debugHeartZones = dict["qsDebugHeartZones"] as? Bool {
      UserDefaults.standard.set(debugHeartZones, forKey: HeartRateZoneDebug.cyclingStorageKey)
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
        NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: payload)
      } else if let routineId = try? JSONDecoder().decode(UUID.self, from: data) {
        NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: SessionEndPayload(routineId: routineId))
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
    if isWorkoutSessionPresented {
      NotificationCenter.default.post(name: .quickSetResendWatchSession, object: nil)
      return
    }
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
