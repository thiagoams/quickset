import Foundation

struct SetEntry: Codable, Identifiable {
  var id: UUID = UUID()
  var exerciseId: UUID
  var setNumber: Int
  var reps: Int
  var weightKg: Double
  var timestamp: Date = Date()
}

struct Exercise: Codable, Identifiable {
  var id: UUID = UUID()
  var name: String
}

struct WorkoutSession: Codable, Identifiable {
  var id: UUID = UUID()
  var date: Date = Date()
  var sets: [SetEntry] = []
}
