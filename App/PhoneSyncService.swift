import Foundation
import WatchConnectivity

extension Notification.Name {
  static let quickSetInboundSession = Notification.Name("quickSet.inbound.session")
  static let quickSetRemoteSessionStart = Notification.Name("quickSet.remote.sessionStart")
  static let quickSetRemoteSessionEnd = Notification.Name("quickSet.remote.sessionEnd")
}

struct SessionSyncPayload: Codable, Equatable {
  var routineId: UUID
  var completedByExercise: [UUID: Int]
  var restRemaining: TimeInterval?
  var restExerciseId: UUID?
  /// When this payload was sent (drops stale WatchConnectivity messages).
  var sentAt: Date?
  /// Increments each time a device starts a new rest period.
  var restGeneration: UInt64?
}

struct RoutinesWirePayload: Codable {
  var routines: [WorkoutRoutine]
}

final class PhoneSyncService: NSObject, WCSessionDelegate {
  static let shared = PhoneSyncService()

  func activate() {
    guard WCSession.isSupported() else { return }
    let s = WCSession.default
    if s.delegate != nil, !(s.delegate === self) { return }
    s.delegate = self
    s.activate()
  }

  func pushRoutines(_ routines: [WorkoutRoutine]) {
    guard WCSession.default.activationState == .activated else { return }
    guard let data = try? JSONEncoder().encode(RoutinesWirePayload(routines: routines)) else { return }
    let ctx: [String: Any] = ["qsRoutines": data]
    try? WCSession.default.updateApplicationContext(ctx)
    WCSession.default.transferUserInfo(ctx)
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

  func pushSessionEnd(routineId: UUID) {
    guard WCSession.default.activationState == .activated else { return }
    guard let data = try? JSONEncoder().encode(routineId) else { return }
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
    if let data = dict["qsSessionEnd"] as? Data,
       let routineId = try? JSONDecoder().decode(UUID.self, from: data) {
      NotificationCenter.default.post(name: .quickSetRemoteSessionEnd, object: routineId)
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
    ingestOnMain(message)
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
  ) {}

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
