import ActivityKit
import Foundation
import os

@MainActor
final class WorkoutLiveActivityController {
  static let shared = WorkoutLiveActivityController()

  private var observer: UnsafeMutableRawPointer?

  private init() {
    startDarwinObserver()
  }

  /// `Activity.request` only succeeds in the foreground. Call this when the
  /// phone is on screen so a start that failed in the background still appears.
  func ensureActivity(routine: WorkoutRoutine, completed: [UUID: Int]) {
    guard Activity<WorkoutLiveAttributes>.activities.isEmpty else { return }
    start(routine: routine, completed: completed)
  }

  private static let log = Logger(subsystem: "com.thiagoaugusto.gymset", category: "live-activity")

  /// `nil` means a Live Activity is running. The error text is the system reason
  /// `Activity.request` refused, including "Target is not foreground".
  @discardableResult
  func start(routine: WorkoutRoutine, completed: [UUID: Int]) -> Error? {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      let error = LiveActivityStartError.disabled
      Self.log.error("Activity.request skipped: \(error.localizedDescription, privacy: .public)")
      return error
    }
    let snap = makeSnapshot(routine: routine, completed: completed, rest: nil)
    WorkoutLiveSnapshot.save(snap)
    let attributes = WorkoutLiveAttributes(routineId: routine.id, routineName: routine.name)
    let state = snap.contentState()
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(4 * 3600))

    if Activity<WorkoutLiveAttributes>.activities.isEmpty {
      do {
        _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
        Self.log.log("Activity.request succeeded for \(routine.name, privacy: .public)")
        return nil
      } catch {
        Self.log.error("Activity.request failed: \(error.localizedDescription, privacy: .public)")
        return error
      }
    } else {
      Task { await publish(state) }
      return nil
    }
  }

  func publish(
    routine: WorkoutRoutine,
    completed: [UUID: Int],
    restExerciseId: UUID?,
    restEndDate: Date?,
    restDuration: TimeInterval,
    isResting: Bool,
    isRestFinished: Bool,
    restCaption: String? = nil,
    heartRateZone: HeartRateZone? = nil,
    round: IntelligentRestRound? = nil,
    followsHeart: Bool = false
  ) {
    var snap = makeSnapshot(
      routine: routine,
      completed: completed,
      rest: round?.stage == .recovering ? round?.exerciseId : restExerciseId
    )
    snap.recovery = round.map(Self.recovery(for:))
    snap.followsHeart = followsHeart
    if let existing = WorkoutLiveSnapshot.load() {
      snap.restCopyCount = existing.restCopyCount
      snap.nextRestEggAt = existing.nextRestEggAt
      snap.lastRestEgg = existing.lastRestEgg
      snap.restCaption = existing.restCaption
    }
    snap.heartRateZoneRaw = heartRateZone?.rawValue ?? snap.heartRateZoneRaw

    if isResting, let end = restEndDate {
      snap.restEndDate = end
      snap.restStartDate = end.addingTimeInterval(-max(restDuration, 1))
      snap.isResting = true
      snap.isRestFinished = false
      if let id = restExerciseId { snap.currentExerciseId = id }
      if let restCaption, !restCaption.isEmpty {
        snap.restCaption = restCaption
      } else if let existing = WorkoutLiveSnapshot.load(),
                existing.isResting,
                existing.currentExerciseId == snap.currentExerciseId,
                !existing.restCaption.isEmpty
      {
        snap.restCaption = existing.restCaption
      } else {
        snap.rollRestCaption()
      }
    } else if isRestFinished, let id = restExerciseId {
      snap.currentExerciseId = id
      snap.isResting = false
      snap.isRestFinished = true
      snap.restEndDate = nil
      snap.restStartDate = nil
      snap.restCaption = RestTimerCopy.plain
      if let cur = snap.current, cur.completedSets >= cur.targetSets {
        if let next = snap.exercises.first(where: { $0.completedSets < $0.targetSets }) {
          snap.currentExerciseId = next.id
          snap.isRestFinished = false
        }
      }
    } else {
      snap.isResting = false
      snap.isRestFinished = false
      snap.restEndDate = nil
      snap.restStartDate = nil
      snap.restCaption = RestTimerCopy.plain
    }
    WorkoutLiveSnapshot.save(snap)
    Task { await publish(snap.contentState()) }
  }

  private static func recovery(for round: IntelligentRestRound) -> WorkoutLiveRecovery {
    let stage: WorkoutLiveRecovery.Stage =
      switch round.stage {
      case .done: .done
      case .recovering: round.introRemaining() > 0 ? .started : .recovering
      }
    return WorkoutLiveRecovery(stage: stage, startedAt: round.startedAt)
  }

  /// Ends only the activity for this routine. A late "finish" for workout A
  /// must not dismiss the Live Activity of workout B.
  func end(routineId: UUID) {
    let activities = Activity<WorkoutLiveAttributes>.activities.filter {
      $0.attributes.routineId == routineId
    }
    guard !activities.isEmpty else { return }
    if activities.count == Activity<WorkoutLiveAttributes>.activities.count {
      WorkoutLiveSnapshot.clear()
    }
    Task {
      for activity in activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  private func publish(_ state: WorkoutLiveAttributes.ContentState) async {
    let stale = state.restEndDate?.addingTimeInterval(30) ?? Date().addingTimeInterval(4 * 3600)
    let content = ActivityContent(state: state, staleDate: stale)
    // The system budgets updates. The Watch sends a heart rate every few seconds, and
    // most of them change nothing that is on the Lock Screen.
    for activity in Activity<WorkoutLiveAttributes>.activities
    where activity.content.state != state {
      await activity.update(content)
    }
  }

  private func makeSnapshot(
    routine: WorkoutRoutine,
    completed: [UUID: Int],
    rest: UUID?
  ) -> WorkoutLiveSnapshot.Payload {
    let exercises = routine.exercises.map {
      WorkoutLiveSnapshot.Payload.Exercise(
        id: $0.id,
        name: $0.name,
        targetSets: $0.targetSets,
        restSeconds: $0.restSeconds,
        completedSets: completed[$0.id] ?? 0,
        setRests: $0.setTargets == nil ? nil : $0.plannedSets.map(\.restSeconds)
      )
    }
    let currentId = rest
      ?? exercises.first(where: { $0.completedSets < $0.targetSets })?.id
      ?? exercises.last?.id
      ?? UUID()
    return .init(
      routineId: routine.id,
      routineName: routine.name,
      exercises: exercises,
      currentExerciseId: currentId,
      restStartDate: nil,
      restEndDate: nil,
      isResting: false,
      isRestFinished: false
    )
  }

  private enum LiveActivityStartError: LocalizedError {
    case disabled

    var errorDescription: String? {
      switch self {
      case .disabled: "Live Activities are disabled"
      }
    }
  }

  private func startDarwinObserver() {
    let observer = Unmanaged.passUnretained(self).toOpaque()
    self.observer = observer
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      observer,
      { _, _, _, _, _ in
        DispatchQueue.main.async {
          NotificationCenter.default.post(name: .quickSetLiveStartRest, object: nil)
        }
      },
      WorkoutLiveSnapshot.darwinName,
      nil,
      .deliverImmediately
    )
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      observer,
      { _, _, _, _, _ in
        DispatchQueue.main.async {
          NotificationCenter.default.post(name: .quickSetLiveSkipRest, object: nil)
        }
      },
      WorkoutLiveSnapshot.skipDarwinName,
      nil,
      .deliverImmediately
    )
  }
}
