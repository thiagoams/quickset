import ActivityKit
import AppIntents
import Foundation

struct StartRestLiveIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Log Set"
  static var description: IntentDescription = "Log the set and start the rest timer."
  static var openAppWhenRun: Bool = false
  static var isDiscoverable: Bool = false

  func perform() async throws -> some IntentResult {
    await WorkoutLiveBridge.startRestFromLiveActivity()
    return .result()
  }
}

struct SkipRestLiveIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Skip Rest"
  static var description: IntentDescription = "Skip the rest timer and continue."
  static var openAppWhenRun: Bool = false
  static var isDiscoverable: Bool = false

  func perform() async throws -> some IntentResult {
    await WorkoutLiveBridge.skipRestFromLiveActivity()
    return .result()
  }
}

enum WorkoutLiveBridge {
  /// Runs in the widget extension (and in-app). Updates the Live Activity
  /// immediately, then pings the iPhone app to log the set and start its timer.
  @MainActor
  static func startRestFromLiveActivity() async {
    guard var snap = WorkoutLiveSnapshot.load(),
          let idx = snap.exercises.firstIndex(where: { $0.id == snap.currentExerciseId })
    else {
      WorkoutLiveSnapshot.pingApp()
      return
    }

    guard !snap.isResting else {
      WorkoutLiveSnapshot.pingApp()
      return
    }

    guard snap.exercises[idx].completedSets < snap.exercises[idx].targetSets else {
      WorkoutLiveSnapshot.pingApp()
      return
    }

    let seconds = TimeInterval(snap.exercises[idx].nextRestSeconds)
    snap.exercises[idx].completedSets += 1
    let start = Date()
    // Zero is a drop set: the next set comes right away.
    let followsHeart = seconds > 0 && snap.followsHeart == true
    let countsDown = seconds > 0 && !followsHeart
    snap.restStartDate = countsDown ? start : nil
    snap.restEndDate = countsDown ? start.addingTimeInterval(seconds) : nil
    snap.isResting = countsDown
    snap.isRestFinished = false
    snap.recovery = followsHeart ? WorkoutLiveRecovery(stage: .started, startedAt: Date()) : nil
    if countsDown { snap.rollRestCaption() }
    WorkoutLiveSnapshot.save(snap)

    let state = snap.contentState()
    let stale = snap.restEndDate?.addingTimeInterval(30) ?? Date().addingTimeInterval(4 * 3600)
    for activity in Activity<WorkoutLiveAttributes>.activities {
      let content = ActivityContent(state: state, staleDate: stale)
      await activity.update(content)
    }

    WorkoutLiveSnapshot.pingApp()
  }

  @MainActor
  static func skipRestFromLiveActivity() async {
    guard var snap = WorkoutLiveSnapshot.load(), snap.isResting || snap.recovery != nil else {
      WorkoutLiveSnapshot.pingAppSkip()
      return
    }

    snap.recovery = nil
    snap.isResting = false
    snap.isRestFinished = false
    snap.restStartDate = nil
    snap.restEndDate = nil
    snap.restCaption = RestTimerCopy.plain
    if let cur = snap.current, cur.completedSets >= cur.targetSets,
       let next = snap.exercises.first(where: { $0.completedSets < $0.targetSets }) {
      snap.currentExerciseId = next.id
    }
    WorkoutLiveSnapshot.save(snap)

    let state = snap.contentState()
    for activity in Activity<WorkoutLiveAttributes>.activities {
      let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(4 * 3600))
      await activity.update(content)
    }

    WorkoutLiveSnapshot.pingAppSkip()
  }
}
