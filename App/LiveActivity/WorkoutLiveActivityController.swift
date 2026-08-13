import ActivityKit
import Foundation

@MainActor
final class WorkoutLiveActivityController {
  static let shared = WorkoutLiveActivityController()

  private var observer: UnsafeMutableRawPointer?

  private init() {
    startDarwinObserver()
  }

  func start(routine: WorkoutRoutine, completed: [UUID: Int]) {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let snap = makeSnapshot(routine: routine, completed: completed, rest: nil)
    WorkoutLiveSnapshot.save(snap)
    let attributes = WorkoutLiveAttributes(routineId: routine.id, routineName: routine.name)
    let state = snap.contentState()
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(4 * 3600))

    if Activity<WorkoutLiveAttributes>.activities.isEmpty {
      _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
    } else {
      Task { await publish(state) }
    }
  }

  func publish(
    routine: WorkoutRoutine,
    completed: [UUID: Int],
    restExerciseId: UUID?,
    restEndDate: Date?,
    restDuration: TimeInterval,
    isResting: Bool,
    isRestFinished: Bool
  ) {
    var snap = makeSnapshot(routine: routine, completed: completed, rest: restExerciseId)
    if isResting, let end = restEndDate {
      snap.restEndDate = end
      snap.restStartDate = end.addingTimeInterval(-max(restDuration, 1))
      snap.isResting = true
      snap.isRestFinished = false
      if let id = restExerciseId { snap.currentExerciseId = id }
    } else if isRestFinished, let id = restExerciseId {
      snap.currentExerciseId = id
      snap.isResting = false
      snap.isRestFinished = true
      snap.restEndDate = nil
      snap.restStartDate = nil
      // After the last set's rest, jump to the next incomplete exercise.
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
    }
    WorkoutLiveSnapshot.save(snap)
    Task { await publish(snap.contentState()) }
  }

  func end() {
    WorkoutLiveSnapshot.clear()
    let activities = Activity<WorkoutLiveAttributes>.activities
    Task {
      for activity in activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

  private func publish(_ state: WorkoutLiveAttributes.ContentState) async {
    let stale = state.restEndDate?.addingTimeInterval(30) ?? Date().addingTimeInterval(4 * 3600)
    let content = ActivityContent(state: state, staleDate: stale)
    for activity in Activity<WorkoutLiveAttributes>.activities {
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
        completedSets: completed[$0.id] ?? 0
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
