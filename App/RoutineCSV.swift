import Foundation
import UniformTypeIdentifiers

enum RoutineCSV {
  static let header = "routine,exercise,sets,reps,kg,rest"
  static let contentType = UTType.commaSeparatedText

  static func exportString(from routines: [WorkoutRoutine]) -> String {
    var lines = [header]
    for routine in routines {
      let routineName = csvField(routine.name)
      if routine.exercises.isEmpty {
        lines.append("\(routineName),,3,12,16,60")
        continue
      }
      for ex in routine.exercises {
        lines.append([
          routineName,
          csvField(ex.name),
          "\(clamp(ex.targetSets, 1, 20))",
          "\(clamp(ex.targetReps, 1, 100))",
          weightText(ex.targetWeightKg),
          "\(clamp(ex.restSeconds, 0, 600))",
        ].joined(separator: ","))
      }
    }
    return lines.joined(separator: "\n") + "\n"
  }

  static func writeTemporaryFile(from routines: [WorkoutRoutine]) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("QuickSet-routines.csv")
    try exportString(from: routines).write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  static func parse(_ text: String) throws -> [WorkoutRoutine] {
    let raw = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    var lines = raw.split(separator: "\n", omittingEmptySubsequences: false)
      .map { String($0).trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard !lines.isEmpty else { throw ParseError.empty }

    let separator = detectSeparator(lines[0])
    if isHeader(lines[0], separator: separator) {
      lines.removeFirst()
    }
    guard !lines.isEmpty else { throw ParseError.empty }

    var order: [String] = []
    var grouped: [String: [ExerciseTemplate]] = [:]

    for line in lines {
      let cols = splitCSV(line, separator: separator)
      guard cols.count >= 2 else { continue }
      let routineName = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
      let exerciseName = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
      guard !routineName.isEmpty, !exerciseName.isEmpty else { continue }

      let exercise = ExerciseTemplate(
        name: exerciseName,
        targetSets: intValue(cols, 2, fallback: 3, min: 1, max: 20),
        targetReps: intValue(cols, 3, fallback: 12, min: 1, max: 100),
        targetWeightKg: weightValue(cols, 4),
        restSeconds: intValue(cols, 5, fallback: 60, min: 0, max: 600)
      )
      if grouped[routineName] == nil {
        order.append(routineName)
        grouped[routineName] = []
      }
      grouped[routineName, default: []].append(exercise)
    }

    let routines = order.compactMap { name -> WorkoutRoutine? in
      guard let exercises = grouped[name], !exercises.isEmpty else { return nil }
      return WorkoutRoutine(name: name, exercises: exercises)
    }
    guard !routines.isEmpty else { throw ParseError.noExercises }
    return routines
  }

  enum ParseError: LocalizedError {
    case empty
    case noExercises

    var errorDescription: String? {
      switch self {
      case .empty: return "This file doesn’t contain any routines."
      case .noExercises: return "Couldn’t find valid exercise rows in this file."
      }
    }
  }

  private static func detectSeparator(_ header: String) -> Character {
    let commas = header.filter { $0 == "," }.count
    let semis = header.filter { $0 == ";" }.count
    return semis > commas ? ";" : ","
  }

  private static func isHeader(_ line: String, separator: Character) -> Bool {
    let first = splitCSV(line, separator: separator).first?.lowercased() ?? ""
    return first == "routine" || first == "workout" || first == "name"
  }

  private static func intValue(_ cols: [String], _ index: Int, fallback: Int, min: Int, max: Int) -> Int {
    guard index < cols.count else { return fallback }
    let parsed = Int(cols[index].trimmingCharacters(in: .whitespaces)) ?? fallback
    return clamp(parsed, min, max)
  }

  private static func weightValue(_ cols: [String], _ index: Int) -> Double {
    guard index < cols.count else { return 16 }
    let raw = cols[index].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    let parsed = Double(raw) ?? 16
    return min(500, max(0, parsed))
  }

  private static func weightText(_ kg: Double) -> String {
    kg.truncatingRemainder(dividingBy: 1) == 0
      ? String(Int(kg.rounded()))
      : String(format: "%.1f", kg)
  }

  private static func clamp(_ value: Int, _ minV: Int, _ maxV: Int) -> Int {
    min(maxV, max(minV, value))
  }

  private static func csvField(_ value: String) -> String {
    if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == ";" }) {
      return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
    return value
  }

  private static func splitCSV(_ line: String, separator: Character) -> [String] {
    var fields: [String] = []
    var current = ""
    var inQuotes = false
    var i = line.startIndex
    while i < line.endIndex {
      let ch = line[i]
      if inQuotes {
        if ch == "\"" {
          let next = line.index(after: i)
          if next < line.endIndex, line[next] == "\"" {
            current.append("\"")
            i = next
          } else {
            inQuotes = false
          }
        } else {
          current.append(ch)
        }
      } else if ch == "\"" {
        inQuotes = true
      } else if ch == separator {
        fields.append(current)
        current = ""
      } else {
        current.append(ch)
      }
      i = line.index(after: i)
    }
    fields.append(current)
    return fields
  }
}
