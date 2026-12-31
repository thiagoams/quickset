import HealthKit
import SwiftUI
import UserNotifications

struct ContentView: View {
  @State private var watchStore = WatchStore()
  @StateObject private var hkManager = HealthKitManager()
  /// Coupon of the workout that just ended with every set done.
  @State private var finishStats: WorkoutFinishStats?
  @State private var celebrateWeekMark = false

  var body: some View {
    NavigationStack {
      if let finishStats {
        WorkoutFinishCelebrationView(stats: finishStats, onDone: { self.finishStats = nil })
          .toolbar(.hidden, for: .navigationBar)
      } else if let workout = watchStore.workout {
        WatchSessionView(
          workout: workout,
          onEnd: { endWorkout($0, isFinished: $1) },
          onDiscard: { endWorkout($0, isFinished: false, isDiscarded: true) }
        )
          .id(workout.id)
      } else {
        WatchHomeView(
          watchStore: watchStore,
          onStart: startWorkout,
          celebrateWeekMark: celebrateWeekMark,
          onWeekMarkConsumed: { celebrateWeekMark = false }
        )
      }
    }
    .environment(watchStore)
    .environmentObject(hkManager)
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionStart)) { note in
      guard let routine = note.object as? WorkoutRoutine else { return }
      if let workout = watchStore.workout {
        guard workout.routine.id != routine.id else { return }
        hkManager.stopWorkout()
      }
      watchStore.ensureRoutineFromRemote(routine)
      startWorkout(routine)
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
      guard let end = note.object as? SessionEndPayload, let workout = watchStore.workout,
        workout.routine.id == end.routineId,
        workout.startedAt <= end.endedAt ?? .distantFuture
      else { return }
      let isDiscarded = end.isDiscarded == true
      hkManager.stopWorkout(discarding: isDiscarded)
      closeWorkout(counts: !isDiscarded)
    }
    // iPhone called startWatchApp — system already brought us frontmost; ensure HK runs.
    // The routine comes right after, and opens the workout.
    .onReceive(NotificationCenter.default.publisher(for: .quickSetHandleWorkoutConfiguration)) { note in
      hkManager.startWorkout(configuration: note.object as? HKWorkoutConfiguration)
    }
    .onReceive(NotificationCenter.default.publisher(for: .quickSetRecoverActiveWorkout)) { _ in
      hkManager.recoverActiveWorkoutIfNeeded(startsIfGone: watchStore.workout != nil)
    }
    .task {
      // The app went away mid-workout: the sets are back on screen, bring the heart rate back too.
      if watchStore.workout != nil {
        WatchSyncService.shared.isWorkoutSessionPresented = true
        hkManager.recoverActiveWorkoutIfNeeded(startsIfGone: true)
      }
      WatchSyncService.shared.bind(store: watchStore)
      WatchSyncService.shared.activate()
      await requestPermissions()
    }
  }

  /// Over Home, the first time the app opens. After that the system asks nothing.
  private func requestPermissions() async {
    await hkManager.requestAuthorization()
    // A workout from the iPhone may have opened the app, and could not read the heart yet.
    if watchStore.workout != nil { hkManager.recoverActiveWorkoutIfNeeded(startsIfGone: true) }
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
  }

  private func startWorkout(_ routine: WorkoutRoutine) {
    finishStats = nil
    watchStore.startWorkout(routine, at: hkManager.workoutStartDate ?? Date())
    WatchSyncService.shared.isWorkoutSessionPresented = true
    // Tell the phone immediately. HealthKit prepare stays off this turn so
    // the workout can paint, and so a slow prepare cannot drop the start.
    WatchSyncService.shared.pushSessionStart(routine)
    Task { @MainActor in
      await Task.yield()
      hkManager.startWorkout()
    }
  }

  private func endWorkout(_ log: WatchWorkoutLog, isFinished: Bool, isDiscarded: Bool = false) {
    guard let workout = watchStore.workout else { return }
    let leavesNoTrace = isDiscarded || workout.isMistake(log)
    let routine = log.updated(workout.routine)
    var counts = log.counts
    for exercise in routine.exercises {
      counts[exercise.id] = log.completed(exercise)
    }
    WatchSyncService.shared.pushSessionEnd(
      routineId: workout.routine.id,
      activeCalories: hkManager.activeCalories,
      completedByExercise: counts,
      startedAt: workout.startedAt,
      loggedSets: log.loggedSets(in: routine),
      isDiscarded: leavesNoTrace,
      dropsLoggedSets: isDiscarded
    )
    if isFinished {
      finishStats = WorkoutFinishStats(
        duration: Date().timeIntervalSince(workout.startedAt),
        activeCalories: hkManager.activeCalories,
        averageHeartRate: hkManager.heartRate
      )
    }
    celebrateWeekMark = !leavesNoTrace
    hkManager.stopWorkout(discarding: leavesNoTrace)
    closeWorkout(counts: !leavesNoTrace)
  }

  private func closeWorkout(counts: Bool) {
    watchStore.endWorkout(counts: counts)
    WatchSyncService.shared.isWorkoutSessionPresented = false
  }
}
