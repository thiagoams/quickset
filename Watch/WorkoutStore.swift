import Foundation

@MainActor
@Observable
class WatchStore {
  var routines: [WorkoutRoutine] = []

  @ObservationIgnored private let storeURL: URL

  init() {
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    storeURL = docs.appendingPathComponent("quickset_watch.json")
    load()
  }

  func markSessionStarted(_ routine: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
      routines[idx].lastSessionDate = Date()
      save()
    }
  }

  func replaceRoutinesFromPhone(_ new: [WorkoutRoutine]) {
    routines = new
    save()
  }

  func ensureRoutineFromRemote(_ r: WorkoutRoutine) {
    if let idx = routines.firstIndex(where: { $0.id == r.id }) {
      routines[idx] = r
    } else {
      routines.append(r)
    }
    save()
  }

  private func load() {
    guard let data = try? Data(contentsOf: storeURL),
          let stored = try? JSONDecoder().decode([WorkoutRoutine].self, from: data)
    else { return }
    routines = stored
  }

  func save() {
    try? JSONEncoder().encode(routines).write(to: storeURL)
  }
}
