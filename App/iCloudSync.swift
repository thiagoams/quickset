import Foundation
import Combine

/// iCloud Documents (JSON) + Key-Value Store (prefs). iPhone only.
@MainActor
final class CloudSyncService: ObservableObject {
  static let shared = CloudSyncService()

  enum Status: Equatable {
    case off
    case unavailable
    case syncing
    case synced
    case error(String)

    var label: String {
      switch self {
      case .off: return "Off"
      case .unavailable: return "Sign in to iCloud"
      case .syncing: return "Syncing…"
      case .synced: return "Synced"
      case .error(let message): return message
      }
    }
  }

  @Published private(set) var status: Status = .off

  private weak var store: WorkoutStore?
  private var query: NSMetadataQuery?
  private var pushTask: Task<Void, Never>?
  private var refreshTask: Task<Void, Never>?
  private var observers: [NSObjectProtocol] = []

  private static let containerID = "iCloud.app.quickset.new.91009669-db15-4f5d-8a81-4c618cb09501"
  private static let fileName = "quickset.json"

  nonisolated static var isEnabled: Bool {
    UserDefaults.standard.object(forKey: AppPreferenceKey.iCloudSyncEnabled) as? Bool ?? true
  }

  var isAccountAvailable: Bool {
    FileManager.default.ubiquityIdentityToken != nil
  }

  func bind(store: WorkoutStore) {
    self.store = store
    startObservers()
    CloudPrefsSync.push()
    Task { await refresh(store: store) }
  }

  func setEnabled(_ enabled: Bool) {
    UserDefaults.standard.set(enabled, forKey: AppPreferenceKey.iCloudSyncEnabled)
    guard let store else {
      status = enabled ? (isAccountAvailable ? .syncing : .unavailable) : .off
      return
    }
    Task { await refresh(store: store) }
  }

  /// Upload current local snapshot (debounced).
  func schedulePush() {
    guard Self.isEnabled else { return }
    pushTask?.cancel()
    pushTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(800))
      guard !Task.isCancelled, let self, let store = self.store else { return }
      await self.push(store.cloudSnapshot())
    }
  }

  func refreshFromCloud() {
    guard let store else { return }
    refreshTask?.cancel()
    refreshTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled, let self else { return }
      await self.refresh(store: store)
    }
  }

  private func refresh(store: WorkoutStore) async {
    guard Self.isEnabled else {
      status = .off
      stopQuery()
      return
    }
    guard isAccountAvailable, let url = cloudFileURL() else {
      status = .unavailable
      stopQuery()
      return
    }
    status = .syncing
    startQueryIfNeeded()
    CloudPrefsSync.pull()

    do {
      if FileManager.default.fileExists(atPath: url.path) || FileManager.default.isUbiquitousItem(at: url) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        try await downloadIfNeeded(url)
      }
      if FileManager.default.fileExists(atPath: url.path), let cloud = try await read(url) {
        store.mergeCloudSnapshot(cloud)
      }
      let snapshot = store.cloudSnapshot()
      let existing: CloudStoreSnapshot? = FileManager.default.fileExists(atPath: url.path)
        ? try? await read(url)
        : nil
      if existing != snapshot {
        let hasData = !snapshot.routines.isEmpty || !snapshot.sessions.isEmpty
        if hasData || existing != nil {
          try await write(snapshot, to: url)
        }
      }
      CloudPrefsSync.push()
      status = .synced
    } catch {
      status = .error("Couldn’t sync")
      print("iCloud sync failed: \(error)")
    }
  }

  private func push(_ snapshot: CloudStoreSnapshot) async {
    guard Self.isEnabled, isAccountAvailable, let url = cloudFileURL() else { return }
    do {
      try await write(snapshot, to: url)
      CloudPrefsSync.push()
      status = .synced
    } catch {
      status = .error("Couldn’t sync")
      print("iCloud push failed: \(error)")
    }
  }

  private func cloudFileURL() -> URL? {
    guard let root = FileManager.default.url(forUbiquityContainerIdentifier: Self.containerID) else {
      return nil
    }
    let docs = root.appendingPathComponent("Documents", isDirectory: true)
    try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    return docs.appendingPathComponent(Self.fileName)
  }

  private func downloadIfNeeded(_ url: URL) async throws {
    let values = try url.resourceValues(forKeys: [
      .isUbiquitousItemKey,
      .ubiquitousItemDownloadingStatusKey,
    ])
    guard values.isUbiquitousItem == true else { return }
    if values.ubiquitousItemDownloadingStatus == .notDownloaded {
      try FileManager.default.startDownloadingUbiquitousItem(at: url)
      for _ in 0..<20 {
        try? await Task.sleep(for: .milliseconds(200))
        let status = try url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
          .ubiquitousItemDownloadingStatus
        if status == .current { return }
      }
    }
  }

  private func read(_ url: URL) async throws -> CloudStoreSnapshot? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try await withCheckedThrowingContinuation { continuation in
      var error: NSError?
      NSFileCoordinator().coordinate(readingItemAt: url, error: &error) { readURL in
        do {
          let data = try Data(contentsOf: readURL)
          let snapshot = try JSONDecoder().decode(CloudStoreSnapshot.self, from: data)
          continuation.resume(returning: snapshot)
        } catch {
          continuation.resume(throwing: error)
        }
      }
      if let error {
        continuation.resume(throwing: error)
      }
    }
  }

  private func write(_ snapshot: CloudStoreSnapshot, to url: URL) async throws {
    let data = try JSONEncoder().encode(snapshot)
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      var error: NSError?
      NSFileCoordinator().coordinate(
        writingItemAt: url,
        options: .forReplacing,
        error: &error
      ) { writeURL in
        do {
          try data.write(to: writeURL, options: .atomic)
          continuation.resume()
        } catch {
          continuation.resume(throwing: error)
        }
      }
      if let error {
        continuation.resume(throwing: error)
      }
    }
  }

  private func startObservers() {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: .NSUbiquityIdentityDidChange,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.refreshFromCloud() }
    })
    observers.append(center.addObserver(
      forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
      object: NSUbiquitousKeyValueStore.default,
      queue: .main
    ) { _ in
      CloudPrefsSync.pull()
    })
    NSUbiquitousKeyValueStore.default.synchronize()
  }

  private func startQueryIfNeeded() {
    guard query == nil else { return }
    let query = NSMetadataQuery()
    query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
    query.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, Self.fileName)
    NotificationCenter.default.addObserver(
      forName: .NSMetadataQueryDidFinishGathering,
      object: query,
      queue: .main
    ) { [weak self] _ in
      self?.query?.disableUpdates()
      self?.refreshFromCloud()
      self?.query?.enableUpdates()
    }
    NotificationCenter.default.addObserver(
      forName: .NSMetadataQueryDidUpdate,
      object: query,
      queue: .main
    ) { [weak self] _ in
      self?.refreshFromCloud()
    }
    query.start()
    self.query = query
  }

  private func stopQuery() {
    query?.stop()
    query = nil
  }
}

struct CloudStoreSnapshot: Codable, Equatable {
  var routines: [WorkoutRoutine]
  var sessions: [WorkoutSession]
  var deletedRoutineIDs: [UUID]
  var deletedSessionIDs: [UUID]
  var historyGeneration: Int
  /// In-progress workout. Nil on files saved before this field existed.
  var activeSession: WorkoutSession?

  init(
    routines: [WorkoutRoutine],
    sessions: [WorkoutSession],
    deletedRoutineIDs: [UUID] = [],
    deletedSessionIDs: [UUID] = [],
    historyGeneration: Int = 0,
    activeSession: WorkoutSession? = nil
  ) {
    self.routines = routines
    self.sessions = sessions
    self.deletedRoutineIDs = deletedRoutineIDs
    self.deletedSessionIDs = deletedSessionIDs
    self.historyGeneration = historyGeneration
    self.activeSession = activeSession
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    routines = try c.decode([WorkoutRoutine].self, forKey: .routines)
    sessions = try c.decode([WorkoutSession].self, forKey: .sessions)
    deletedRoutineIDs = try c.decodeIfPresent([UUID].self, forKey: .deletedRoutineIDs) ?? []
    deletedSessionIDs = try c.decodeIfPresent([UUID].self, forKey: .deletedSessionIDs) ?? []
    historyGeneration = try c.decodeIfPresent(Int.self, forKey: .historyGeneration) ?? 0
    activeSession = try c.decodeIfPresent(WorkoutSession.self, forKey: .activeSession)
  }

  static func merge(local: CloudStoreSnapshot, cloud: CloudStoreSnapshot) -> CloudStoreSnapshot {
    let deleted = Array(Set(local.deletedRoutineIDs + cloud.deletedRoutineIDs))
    let deletedSessions = Set(local.deletedSessionIDs + cloud.deletedSessionIDs)
    var byID: [UUID: WorkoutRoutine] = [:]
    for routine in local.routines + cloud.routines {
      guard !deleted.contains(routine.id) else { continue }
      if let existing = byID[routine.id] {
        byID[routine.id] = pickRoutine(existing, routine)
      } else {
        byID[routine.id] = routine
      }
    }

    let historyGeneration = max(local.historyGeneration, cloud.historyGeneration)
    let sessions: [WorkoutSession]
    if local.historyGeneration != cloud.historyGeneration {
      sessions = local.historyGeneration >= cloud.historyGeneration ? local.sessions : cloud.sessions
    } else {
      sessions = unionSessions(local.sessions, cloud.sessions)
    }

    return CloudStoreSnapshot(
      routines: Array(byID.values).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending },
      sessions: sessions.filter { !deletedSessions.contains($0.id) }.sorted { $0.startDate > $1.startDate },
      deletedRoutineIDs: deleted,
      deletedSessionIDs: Array(deletedSessions),
      historyGeneration: historyGeneration,
      activeSession: local.activeSession
    )
  }

  private static func pickRoutine(_ a: WorkoutRoutine, _ b: WorkoutRoutine) -> WorkoutRoutine {
    let aDate = a.updatedAt ?? a.lastSessionDate ?? .distantPast
    let bDate = b.updatedAt ?? b.lastSessionDate ?? .distantPast
    if aDate != bDate { return aDate > bDate ? a : b }
    if a.exercises.count != b.exercises.count { return a.exercises.count >= b.exercises.count ? a : b }
    return a
  }

  private static func unionSessions(_ a: [WorkoutSession], _ b: [WorkoutSession]) -> [WorkoutSession] {
    var byID: [UUID: WorkoutSession] = [:]
    var byHealth: [UUID: UUID] = [:]
    for session in a + b {
      if let hk = session.healthKitUUID, let existingID = byHealth[hk], existingID != session.id {
        continue
      }
      if let existing = byID[session.id] {
        byID[session.id] = pickSession(existing, session)
      } else {
        byID[session.id] = session
      }
      if let hk = session.healthKitUUID {
        byHealth[hk] = session.id
      }
    }
    return Array(byID.values)
  }

  private static func pickSession(_ a: WorkoutSession, _ b: WorkoutSession) -> WorkoutSession {
    if a.entries.count != b.entries.count { return a.entries.count >= b.entries.count ? a : b }
    let aEnd = a.endDate ?? a.startDate
    let bEnd = b.endDate ?? b.startDate
    return aEnd >= bEnd ? a : b
  }
}

enum CloudPrefsSync {
  private static let keys: [String] = [
    AppPreferenceKey.measurementSystem,
    AppPreferenceKey.soundEnabled,
    AppPreferenceKey.hapticsEnabled,
    AppPreferenceKey.restNotificationsEnabled,
    AppPreferenceKey.characterEnabled,
    AppPreferenceKey.characterName,
    AppPreferenceKey.characterCatchphrase,
    AppPreferenceKey.characterCategory,
    AppPreferenceKey.characterMonthlySetGoal,
    AppPreferenceKey.intelligentRestEnabled,
    AppPreferenceKey.workoutSessionStyle,
  ]

  /// "Seen" comes first, so a new iPhone doesn't replay a scene already watched.
  private static let stageKeys = [AppPreferenceKey.evolutionSeen, AppPreferenceKey.evolutionStage]

  static func push() {
    guard CloudSyncService.isEnabled,
          FileManager.default.ubiquityIdentityToken != nil
    else { return }
    let kvs = NSUbiquitousKeyValueStore.default
    let ud = UserDefaults.standard
    for key in keys {
      if let value = ud.object(forKey: key) {
        kvs.set(value, forKey: key)
      }
    }
    // An earned stage only goes up, so the highest one wins on both sides.
    for key in stageKeys where ud.integer(forKey: key) > Int(kvs.longLong(forKey: key)) {
      kvs.set(Int64(ud.integer(forKey: key)), forKey: key)
    }
    kvs.synchronize()
  }

  static func pull() {
    guard CloudSyncService.isEnabled else { return }
    let kvs = NSUbiquitousKeyValueStore.default
    let ud = UserDefaults.standard
    for key in keys {
      if let value = kvs.object(forKey: key) {
        ud.set(value, forKey: key)
      }
    }
    for key in stageKeys where Int(kvs.longLong(forKey: key)) > ud.integer(forKey: key) {
      ud.set(Int(kvs.longLong(forKey: key)), forKey: key)
    }
  }
}
