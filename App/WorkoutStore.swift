import CryptoKit
import Foundation
import UIKit

enum RemoteFinishEffect {
  /// Another routine is in progress. Leave History and its Live Activity alone.
  case ignored
  /// This finish was written to History.
  case finished
  /// The same workout was already saved. Do not append it again.
  case alreadyRecorded
}

@Observable
class WorkoutStore {
  var routines: [WorkoutRoutine] = []
  var sessions: [WorkoutSession] = []
  var activeSession: WorkoutSession?
  /// When FINISH IT was tapped. The workout is only saved after the finish screen.
  @ObservationIgnored var activeSessionEndedAt: Date?

  @ObservationIgnored private let storeURL: URL
  @ObservationIgnored private static let clearedSeedKey = "quickset_clearedSeed_v1"
  @ObservationIgnored private var deletedRoutineIDs: [UUID] = []
  @ObservationIgnored private var deletedSessionIDs: [UUID] = []
  @ObservationIgnored private var historyGeneration: Int = 0

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_iphone.json")
    load()
    migrateClearSeedIfNeeded()
  }

#if DEBUG
  @ObservationIgnored private var isSandbox = false

  /// Dev demos: temp file, no Watch or iCloud push.
  init(sandbox routines: [WorkoutRoutine]) {
    storeURL = FileManager.default.temporaryDirectory.appendingPathComponent("quickset_sandbox.json")
    self.routines = routines
    isSandbox = true
  }

  /// Xcode canvas only — temp file, never the on-device save.
  init(previewRoutine: WorkoutRoutine) {
    storeURL = FileManager.default.temporaryDirectory.appendingPathComponent("quickset_preview.json")
    routines = [previewRoutine]
    activeSession = WorkoutSession(routineId: previewRoutine.id, routineName: previewRoutine.name)
  }
#endif

  private func migrateClearSeedIfNeeded() {
    guard !UserDefaults.standard.bool(forKey: Self.clearedSeedKey) else { return }
    routines = []
    UserDefaults.standard.set(true, forKey: Self.clearedSeedKey)
    persistLocally()
  }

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

  /// Finished workouts. Runs under 15 minutes don't count.
  var countedSessions: [WorkoutSession] {
    sessions.filter { $0.endDate != nil && !$0.isTestSession }
  }

  /// Finished workouts with at least one working set. Imports from Apple Health have none,
  /// so they don't make the character grow.
  var lifetimeWorkouts: Int {
    countedSessions.count { $0.entries.contains { $0.kind != .warmup } }
  }

  /// Workouts since the week started, against the weekly goal.
  var workoutsThisWeek: Int {
    let start = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
    return sessions.filter { ($0.endDate ?? $0.startDate) >= start }.count
  }

  /// Sets from finished workouts, without the warm-ups.
  func workingSets(where isIncluded: (WorkoutSession) -> Bool = { _ in true }) -> [SetEntry] {
    countedSessions.filter(isIncluded).flatMap { $0.entries.filter { $0.kind != .warmup } }
  }

  func startSession(routine: WorkoutRoutine) {
    activeSessionEndedAt = nil
    activeSession = WorkoutSession(routineId: routine.id, routineName: routine.name)
    persistLocally()
  }

  func finishSession(activeCalories: Double? = nil) {
    guard var session = activeSession else { return }
    session.endDate = activeSessionEndedAt ?? Date()
    activeSessionEndedAt = nil
    session.activeCalories = activeCalories
    closeRoutine(after: session)
    sessions.append(session)
    activeSession = nil
    save()
  }

  /// Dates the routine and leaves in it the reps and weight of the workout that just ended.
  private func closeRoutine(after session: WorkoutSession) {
    guard let index = routines.firstIndex(where: { $0.id == session.routineId }) else { return }
    var routine = routines[index]
    routine.lastSessionDate = session.endDate
    routine.updatedAt = session.endDate
    for position in routine.exercises.indices {
      let id = routine.exercises[position].id
      routine.exercises[position].keepWarmups(
        of: session.entries.filter { $0.exerciseId == id && $0.kind == .warmup }
      )
      routine.exercises[position].keepNumbers(
        of: session.entries.filter { $0.exerciseId == id && $0.kind != .warmup }
      )
    }
    routines[index] = routine
  }

  func discardActiveSession() {
    guard let session = activeSession else { return }
    activeSession = nil
    SessionMedia.delete([session.id])
    persistLocally()
  }

  @discardableResult
  func logSet(exercise: ExerciseTemplate, setNumber: Int, reps: Int, weightKg: Double) -> UUID? {
    guard var session = activeSession else { return nil }
    let entry = SetEntry(
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      setNumber: setNumber,
      reps: reps,
      weightKg: weightKg
    )
    session.entries.append(entry)
    // Reassign so @Observable notices the optional struct mutation.
    activeSession = session
    persistLocally()
    return entry.id
  }

  @discardableResult
  func logWarmupSet(
    exercise: ExerciseTemplate,
    reps: Int,
    weightKg: Double,
    hasOwnWeight: Bool? = nil,
    id: UUID = UUID()
  ) -> UUID? {
    guard var session = activeSession else { return nil }
    let entry = SetEntry(
      id: id,
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      setNumber: warmupEntries(for: exercise).count + 1,
      reps: reps,
      weightKg: weightKg,
      kind: .warmup,
      hasOwnWeight: hasOwnWeight
    )
    session.entries.append(entry)
    activeSession = session
    persistLocally()
    return entry.id
  }

  func removeEntry(id: UUID) {
    guard var session = activeSession else { return }
    session.entries.removeAll { $0.id == id }
    activeSession = session
    persistLocally()
  }

  func completedSets(for exercise: ExerciseTemplate) -> Int {
    setEntries(for: exercise).count
  }

  func setEntries(for exercise: ExerciseTemplate) -> [SetEntry] {
    activeSession?.entries.filter { $0.exerciseId == exercise.id && $0.kind != .warmup } ?? []
  }

  func warmupEntries(for exercise: ExerciseTemplate) -> [SetEntry] {
    activeSession?.entries.filter { $0.exerciseId == exercise.id && $0.kind == .warmup } ?? []
  }

  /// Copies `reps` / `weightKg` onto every logged set of this exercise.
  func applySetValues(for exercise: ExerciseTemplate, reps: Int, weightKg: Double) {
    guard var session = activeSession else { return }
    session.entries = session.entries.map { entry in
      guard entry.exerciseId == exercise.id, entry.kind != .warmup else { return entry }
      var updated = entry
      updated.reps = reps
      updated.weightKg = weightKg
      return updated
    }
    activeSession = session
    persistLocally()
  }

  /// Drops the set at `index` (0-based) and renumbers the rest.
  func removeSet(for exercise: ExerciseTemplate, at index: Int) {
    guard var session = activeSession else { return }
    var seen = 0
    var next: [SetEntry] = []
    var number = 1
    for entry in session.entries {
      guard entry.exerciseId == exercise.id, entry.kind != .warmup else {
        next.append(entry)
        continue
      }
      if seen == index {
        seen += 1
        continue
      }
      var updated = entry
      updated.setNumber = number
      number += 1
      next.append(updated)
      seen += 1
    }
    session.entries = next
    activeSession = session
    persistLocally()
  }

  /// Sets completed count for an exercise (adds placeholder entries or trims from the end).
  ///
  /// `numbers` are the reps and weight each set had on the other device. Without them
  /// a new entry follows the routine's plan, and a weight typed once keeps flowing
  /// into the next sets until the plan changes it.
  func setCompletedCount(for exercise: ExerciseTemplate, count: Int, numbers: [SetTarget]? = nil) {
    guard activeSession != nil else { return }
    let target = max(0, min(count, exercise.targetSets))
    let local = completedSets(for: exercise)
    if target > local {
      for k in local..<target {
        let next = numbers?.dropFirst(k).first ?? nextSetTarget(for: exercise)
        logSet(
          exercise: exercise,
          setNumber: k + 1,
          reps: next.reps,
          weightKg: next.weightKg
        )
      }
    } else if target < local {
      trimSets(for: exercise, keeping: target)
    }
  }

  /// Numbers to offer for the next set: the plan, with whatever was typed on the
  /// set before still standing.
  func nextSetTarget(for exercise: ExerciseTemplate) -> SetTarget {
    let completed = completedSets(for: exercise)
    guard let last = setEntries(for: exercise).last, completed > 0 else {
      return exercise.plannedSet(completed)
    }
    return exercise.plannedSet(completed, carrying: last.reps, weightKg: last.weightKg, from: completed - 1)
  }

  /// Corrects one logged set. Auto-detection only knows a set happened, so the
  /// numbers get fixed up by hand before the workout is saved.
  func updateEntry(id: UUID, reps: Int, weightKg: Double) {
    guard var session = activeSession,
      let index = session.entries.firstIndex(where: { $0.id == id })
    else { return }
    if session.entries[index].kind == .warmup, session.entries[index].weightKg != max(0, weightKg) {
      session.entries[index].hasOwnWeight = true
    }
    session.entries[index].reps = max(1, reps)
    session.entries[index].weightKg = max(0, weightKg)
    activeSession = session
    persistLocally()
  }

  private func trimSets(for exercise: ExerciseTemplate, keeping count: Int) {
    guard var session = activeSession else { return }
    var kept = 0
    var next: [SetEntry] = []
    next.reserveCapacity(session.entries.count)
    for entry in session.entries {
      if entry.exerciseId == exercise.id, entry.kind != .warmup {
        if kept < count {
          next.append(entry)
          kept += 1
        }
      } else {
        next.append(entry)
      }
    }
    session.entries = next
    activeSession = session
    persistLocally()
  }

  /// Watch said the workout is over. Saves History once and tells the caller
  /// whether this routine's Live Activity should come down.
  func applyRemoteFinish(_ payload: SessionEndPayload) -> RemoteFinishEffect {
    if let active = activeSession {
      guard active.routineId == payload.routineId else { return .ignored }
      if let startedAt = payload.startedAt,
         abs(active.startDate.timeIntervalSince(startedAt)) > Self.sameWorkoutWindow {
        return .ignored
      }
      if payload.dropsLoggedSets == true || (payload.isDiscarded == true && active.entries.isEmpty) {
        discardActiveSession()
        return .alreadyRecorded
      }
      finishSession(activeCalories: payload.activeCalories ?? active.activeCalories)
      return .finished
    }
    if payload.isDiscarded == true || recentlyFinished(payload) { return .alreadyRecorded }
    guard recordSessionFromWatch(payload) else { return .alreadyRecorded }
    return .finished
  }

  func mergeRemoteSessionCounts(
    _ remote: [UUID: Int],
    numbers: [UUID: [SetTarget]]?,
    routineId: UUID,
    exercises: [ExerciseTemplate]
  ) {
    guard activeSession?.routineId == routineId else { return }
    for ex in exercises {
      let remoteCount = min(max(0, remote[ex.id] ?? 0), ex.targetSets)
      setCompletedCount(for: ex, count: remoteCount, numbers: numbers?[ex.id])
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
    var next = routine
    next.updatedAt = Date()
    deletedRoutineIDs.removeAll { $0 == next.id }
    routines.append(next)
    save()
  }

  func updateRoutine(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      var next = routine
      next.updatedAt = Date()
      routines[idx] = next
      save()
    }
  }

  func deleteRoutine(at offsets: IndexSet) {
    let ids = offsets.map { routines[$0].id }
    for id in ids where !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.remove(atOffsets: offsets)
    save()
  }

  func deleteSession(id: UUID) {
    deleteSessions(ids: [id], includingActive: true)
  }

  /// Drops finished workouts that started on or after `start`. Pass `nil` to drop all of them.
  /// The in-progress session stays. Deleted ids are remembered so iCloud does not restore them.
  func deleteSessions(startedOnOrAfter start: Date?) {
    let activeId = activeSession?.id
    let ids = sessions.compactMap { session -> UUID? in
      guard session.id != activeId else { return nil }
      guard let start else { return session.id }
      return session.startDate >= start ? session.id : nil
    }
    deleteSessions(ids: ids, includingActive: false)
  }

  private func deleteSessions(ids: [UUID], includingActive: Bool) {
    guard !ids.isEmpty else { return }
    for id in ids where !deletedSessionIDs.contains(id) {
      deletedSessionIDs.append(id)
    }
    let doomed = Set(ids)
    sessions.removeAll { doomed.contains($0.id) }
    if includingActive, let activeId = activeSession?.id, doomed.contains(activeId) {
      activeSession = nil
    }
    SessionMedia.delete(doomed)
    save()
  }

  func deleteRoutine(id: UUID) {
    if !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.removeAll { $0.id == id }
    save()
  }

  func deleteAllRoutines() {
    removeTestSessions()
    let keepActiveRoutine = shouldKeepActiveSession
    if activeSession != nil, !keepActiveRoutine {
      discardActiveSession()
    }
    let keepId = keepActiveRoutine ? activeSession?.routineId : nil
    for id in routines.map(\.id) where id != keepId && !deletedRoutineIDs.contains(id) {
      deletedRoutineIDs.append(id)
    }
    routines.removeAll { $0.id != keepId }
    save()
  }

  /// Adds new routines, or replaces exercises when the routine name already exists.
  func importRoutines(_ incoming: [WorkoutRoutine]) {
    for incoming in incoming {
      if let idx = routines.firstIndex(where: {
        $0.name.localizedCaseInsensitiveCompare(incoming.name) == .orderedSame
      }) {
        var existing = routines[idx]
        existing.exercises = incoming.exercises
        existing.updatedAt = Date()
        routines[idx] = existing
      } else {
        routines.append(incoming)
      }
    }
    save()
  }

  /// Merges HealthKit-imported sessions. Skips duplicates by `healthKitUUID` or start time.
  @discardableResult
  func importHealthSessions(_ incoming: [WorkoutSession]) -> Int {
    var added = 0
    for session in incoming {
      if let hk = session.healthKitUUID,
         sessions.contains(where: { $0.healthKitUUID == hk }) {
        continue
      }
      // Avoid double-counting a QuickSet session already finished locally.
      let nearDuplicate = sessions.contains {
        abs($0.startDate.timeIntervalSince(session.startDate)) < 120
      }
      if nearDuplicate { continue }
      sessions.append(session)
      added += 1
    }
    if added > 0 { save() }
    return added
  }

  func setActiveSessionSong(title: String, artist: String) {
    guard var session = activeSession else { return }
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let storedTitle = title.isEmpty ? nil : title
    let storedArtist = artist.isEmpty ? nil : artist
    guard session.songTitle != storedTitle || session.songArtist != storedArtist else { return }
    session.songTitle = storedTitle
    session.songArtist = storedArtist
    activeSession = session
    persistLocally()
  }

  func setSessionSong(id: UUID, title: String, artist: String) {
    guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let storedTitle = title.isEmpty ? nil : title
    let storedArtist = artist.isEmpty ? nil : artist
    guard sessions[idx].songTitle != storedTitle || sessions[idx].songArtist != storedArtist else { return }
    sessions[idx].songTitle = storedTitle
    sessions[idx].songArtist = storedArtist
    save()
  }

  func updateLatestSessionCalories(_ kcal: Double, matchingStart start: Date) {
    guard let idx = sessions.indices.reversed().first(where: {
      abs(sessions[$0].startDate.timeIntervalSince(start)) < 180
    }) else { return }
    if let existing = sessions[idx].activeCalories, existing > 0 { return }
    sessions[idx].activeCalories = kcal
    persistLocally()
  }

  func applyCaloriesUpdates(_ updates: [(UUID, Double)]) {
    guard !updates.isEmpty else { return }
    var changed = false
    for (id, kcal) in updates {
      guard let idx = sessions.firstIndex(where: { $0.id == id }) else { continue }
      if sessions[idx].activeCalories == nil {
        sessions[idx].activeCalories = kcal
        changed = true
      }
    }
    if changed { persistLocally() }
  }

  /// Removes past sessions only — routines and an in-progress session stay.
  /// Keeps workouts that ran 15 minutes or longer (likely real training).
  func clearHistory() {
    removeTestSessions()
    persistLocally()
  }

  var hasTestSessions: Bool {
    sessions.contains(where: \.isTestSession)
  }

  /// Drops in-app history shorter than 15 minutes. Longer sessions stay.
  private func removeTestSessions() {
    let before = sessions.count
    SessionMedia.delete(Set(sessions.filter(\.isTestSession).map(\.id)))
    sessions.removeAll(where: \.isTestSession)
    if sessions.count != before {
      historyGeneration += 1
    }
  }

  private var shouldKeepActiveSession: Bool {
    guard let active = activeSession else { return false }
    return !active.isTestSession
  }

  func cloudSnapshot() -> CloudStoreSnapshot {
    CloudStoreSnapshot(
      routines: routines,
      sessions: sessions,
      deletedRoutineIDs: deletedRoutineIDs,
      deletedSessionIDs: deletedSessionIDs,
      historyGeneration: historyGeneration,
      activeSession: activeSession
    )
  }

  func mergeCloudSnapshot(_ cloud: CloudStoreSnapshot) {
    let merged = CloudStoreSnapshot.merge(local: cloudSnapshot(), cloud: cloud)
    routines = merged.routines
    sessions = merged.sessions
    deletedRoutineIDs = merged.deletedRoutineIDs
    deletedSessionIDs = merged.deletedSessionIDs
    historyGeneration = merged.historyGeneration
    persistLocally(pushCloud: false)
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode(CloudStoreSnapshot.self, from: data)
    else { return }
    routines = stored.routines
    sessions = stored.sessions
    deletedRoutineIDs = stored.deletedRoutineIDs
    deletedSessionIDs = stored.deletedSessionIDs
    historyGeneration = stored.historyGeneration
    EvolutionStage.record(lifetimeWorkouts: lifetimeWorkouts)
    if let active = stored.activeSession,
       Date().timeIntervalSince(active.startDate) < Self.activeSessionLifetime {
      activeSession = active
    } else if stored.activeSession != nil {
      persistLocally()
    }
  }

  /// Drop a resumed workout that sat on disk overnight.
  private static let activeSessionLifetime: TimeInterval = 12 * 60 * 60
  /// Phone and Watch starts for one workout, or a late replay of the same one.
  private static let sameWorkoutWindow: TimeInterval = 15 * 60

  private func recentlyFinished(_ payload: SessionEndPayload) -> Bool {
    let now = Date()
    return sessions.contains { session in
      guard session.routineId == payload.routineId, session.endDate != nil else { return false }
      if let end = session.endDate, now.timeIntervalSince(end) < 120 { return true }
      if let startedAt = payload.startedAt,
         abs(session.startDate.timeIntervalSince(startedAt)) < Self.sameWorkoutWindow {
        return true
      }
      return false
    }
  }

  private func recordSessionFromWatch(_ payload: SessionEndPayload) -> Bool {
    guard let routine = routines.first(where: { $0.id == payload.routineId }) else { return false }
    let counts = payload.completedByExercise ?? [:]
    let start = payload.startedAt ?? Date()
    let now = Date()
    let end = now.timeIntervalSince(start) > Self.activeSessionLifetime
      ? start.addingTimeInterval(1)
      : now
    var session = WorkoutSession(
      routineId: routine.id,
      routineName: routine.name,
      startDate: start,
      endDate: end,
      activeCalories: payload.activeCalories
    )
    for exercise in routine.exercises {
      let count = min(max(0, counts[exercise.id] ?? 0), exercise.targetSets)
      for offset in 0..<count {
        let set = payload.loggedSets?[exercise.id]?.dropFirst(offset).first ?? exercise.plannedSet(offset)
        session.entries.append(
          SetEntry(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            setNumber: offset + 1,
            reps: set.reps,
            weightKg: set.weightKg
          )
        )
      }
    }
    closeRoutine(after: session)
    sessions.append(session)
    save()
    return true
  }

  func save() {
#if DEBUG
    if isSandbox { return }
#endif
    persistLocally()
    Task { @MainActor in
      PhoneSyncService.shared.pushRoutines(routines)
    }
  }

  private func persistLocally(pushCloud: Bool = true) {
#if DEBUG
    if isSandbox { return }
#endif
    EvolutionStage.record(lifetimeWorkouts: lifetimeWorkouts)
    let snapshot = cloudSnapshot()
    try? JSONEncoder().encode(snapshot).write(to: storeURL)
    if pushCloud {
      Task { @MainActor in
        CloudSyncService.shared.schedulePush()
      }
    }
  }
}

/// What a workout's share card was dressed with: the choices, the album cover and the selfie. They stay on this
/// iPhone, out of iCloud sync, and go away with the workout.
enum SessionMedia {
  private static let folder = URL.documentsDirectory.appending(path: "ShareMedia", directoryHint: .isDirectory)

  static func face(of id: UUID) -> UIImage? {
    (try? Data(contentsOf: faceURL(id))).flatMap { UIImage(data: $0, scale: 3) }
  }

  /// Nil takes the selfie off.
  static func keep(face: UIImage?, of id: UUID) {
    if let data = face?.pngData() {
      write(data, to: faceURL(id))
    } else {
      try? FileManager.default.removeItem(at: faceURL(id))
    }
  }

  /// Nothing when the song has changed since the cover was kept.
  static func cover(of id: UUID, title: String, artist: String) -> UIImage? {
    (try? Data(contentsOf: coverURL(id, title, artist))).flatMap { UIImage(data: $0) }
  }

  static func keep(cover: UIImage, of id: UUID, title: String, artist: String) {
    guard let data = cover.jpegData(compressionQuality: 0.9) else { return }
    files(of: [id]).filter { $0.lastPathComponent.contains("-cover-") }
      .forEach { try? FileManager.default.removeItem(at: $0) }
    write(data, to: coverURL(id, title, artist))
  }

  /// Which card was chosen, and how it was dressed.
  static func look(of id: UUID) -> Data? { try? Data(contentsOf: lookURL(id)) }

  static func keep(look: Data, of id: UUID) { write(look, to: lookURL(id)) }

  static func delete(_ ids: Set<UUID>) {
    files(of: ids).forEach { try? FileManager.default.removeItem(at: $0) }
  }

  private static func lookURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString)-look.json") }

  private static func faceURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString)-face.png") }

  private static func coverURL(_ id: UUID, _ title: String, _ artist: String) -> URL {
    let song = [title, artist].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n")
    let key = SHA256.hash(data: Data(song.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    return folder.appending(path: "\(id.uuidString)-cover-\(key).jpg")
  }

  private static func files(of ids: Set<UUID>) -> [URL] {
    let names = Set(ids.map(\.uuidString))
    let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    return all.filter { names.contains(String($0.lastPathComponent.prefix(36))) }
  }

  private static func write(_ data: Data, to url: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
  }
}
