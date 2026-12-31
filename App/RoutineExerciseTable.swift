import SwiftUI

/// Read-only overview: one card per exercise, with numbers big enough to read from the bench.
/// No numbered keycaps here: those mean a set of the workout in progress.
struct RoutineExerciseTable: View {
  let exercises: [ExerciseTemplate]

  static let surface = Color(red: 28 / 255, green: 29 / 255, blue: 32 / 255)

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    VStack(spacing: 10) {
      if exercises.isEmpty {
        VStack(spacing: 4) {
          Text("No exercises").font(.headline)
          Text("Tap Edit to add an exercise.").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .background(Self.surface, in: shape)
      }
      ForEach(exercises.supersetRows, id: \.[0].id) { group in
        VStack(alignment: .leading, spacing: 0) {
          if group.count == 2 {
            RoutineSupersetTag()
              .padding(.top, 16)
              .padding(.horizontal, 18)
            card(group[0])
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 18)
            card(group[1])
          } else {
            card(group[0])
          }
        }
        .background(Self.surface, in: shape)
      }
    }
  }

  private func card(_ exercise: ExerciseTemplate) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        BensoletaStyle.text(
          exercise.displayName.uppercased(),
          font: .headline.weight(.heavy),
          digits: .system(.headline, design: .rounded).weight(.heavy)
        )
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        if let rest = exercise.restSummary {
          HStack(spacing: 4) {
            Image(systemName: "timer")
            Text(rest).monospacedDigit()
          }
          .font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(.secondary)
          .fixedSize()
        }
      }

      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 4) {
        ForEach(Array((exercise.warmups ?? []).enumerated()), id: \.offset) { _, warmup in
          GridRow {
            load(warmup.sets, warmup.reps)
            weight(exercise.weightKg(of: warmup))
            RoutineSetTag(kind: .warmup)
          }
        }
        ForEach(exercise.setGroups) { group in
          GridRow {
            load(group.count, group.reps)
            weight(group.weightKg)
            if group.isDrop {
              RoutineSetTag(kind: .drop)
            }
          }
        }
      }
      .qsNumberFont(24, weight: .heavy)
      .foregroundStyle(.white)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(exercise.displayName)
    .accessibilityValue(exercise.spokenSummary(system))
  }

  private func load(_ sets: Int, _ reps: Int) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Text("\(sets)")
      Text("×").foregroundStyle(.secondary)
      Text("\(reps)")
    }
    // Wide enough for "8 × 15", so the weights line up from one card to the next.
    .frame(minWidth: 84, alignment: .leading)
  }

  @ViewBuilder
  private func weight(_ kg: Double) -> some View {
    if kg <= 0 {
      Text("Bodyweight").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(WeightFormatting.displayText(kg: kg, system: system))
        Text(system.unitText).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
      }
    }
  }
}

// MARK: - Summaries

extension SetTarget {
  static func restText(_ seconds: Int) -> String {
    seconds == 0 ? "–" : String(format: "%d:%02d", seconds / 60, seconds % 60)
  }
}

extension MeasurementSystem {
  var unitText: String { self == .metric ? "kg" : "lb" }
}

extension ExerciseTemplate {
  /// Consecutive sets with the same reps and weight.
  struct SetGroup: Identifiable {
    /// Index of its first set.
    let id: Int
    var count: Int
    let reps: Int
    let weightKg: Double
    let isDrop: Bool
  }

  func weightKg(of warmup: WarmupPlan) -> Double {
    warmup.weightKg(of: targetWeightKg, step: WeightFormatting.savedStepKg(for: name))
  }

  var displayName: String { name.isEmpty ? "Unnamed exercise" : name }

  var setGroups: [SetGroup] {
    var groups: [SetGroup] = []
    var previous: SetTarget?
    for (index, set) in plannedSets.enumerated() {
      if let last = previous, last.reps == set.reps, last.weightKg == set.weightKg {
        groups[groups.count - 1].count += 1
      } else {
        let isDrop = previous.map { $0.restSeconds == 0 && set.weightKg < $0.weightKg } ?? false
        groups.append(SetGroup(id: index, count: 1, reps: set.reps, weightKg: set.weightKg, isDrop: isDrop))
      }
      previous = set
    }
    return groups
  }

  /// "1:30", or "1:00–2:00" when it varies. Skips the zeros inside a drop set.
  var restSummary: String? {
    let rests = plannedSets.map(\.restSeconds).filter { $0 > 0 }
    guard let low = rests.min(), let high = rests.max() else { return nil }
    return low == high ? SetTarget.restText(low) : "\(SetTarget.restText(low))–\(SetTarget.restText(high))"
  }

  /// One line: "4 × 8  ·  40–60 kg  ·  1:30 rest".
  func shortSummary(_ system: MeasurementSystem) -> String {
    let sets = plannedSets
    let weights = sets.map(\.weightKg)
    let low = WeightFormatting.displayText(kg: weights.min() ?? 0, system: system)
    let high = WeightFormatting.displayText(kg: weights.max() ?? 0, system: system)
    let load = (weights.max() ?? 0) <= 0
      ? "Bodyweight"
      : low == high ? "\(high) \(system.unitText)" : "\(low)–\(high) \(system.unitText)"
    let count = Set(sets.map(\.reps)).count == 1 ? "\(sets.count) × \(sets[0].reps)" : "\(sets.count) sets"
    return ([count, load] + [restSummary.map { "\($0) rest" }].compactMap(\.self)).joined(separator: "  ·  ")
  }

  func spokenSummary(_ system: MeasurementSystem) -> String {
    let unit = system == .metric ? "kilograms" : "pounds"
    let warmups = (warmups ?? []).map { warmup in
      let kg = weightKg(of: warmup)
      let load = kg <= 0 ? "bodyweight" : "\(WeightFormatting.displayText(kg: kg, system: system)) \(unit)"
      return "\(warmup.sets) warmup \(warmup.sets == 1 ? "set" : "sets") of \(warmup.reps), \(load)"
    }
    let lines = setGroups.map { group in
      let load = group.weightKg <= 0 ? "bodyweight" : "\(WeightFormatting.displayText(kg: group.weightKg, system: system)) \(unit)"
      return "\(group.count) \(group.count == 1 ? "set" : "sets") of \(group.reps), \(load)\(group.isDrop ? ", drop set" : "")"
    }
    let rest = restSummary.map { "Rest \($0)" }
    return (warmups + lines + [rest, supersetGroupId == nil ? nil : "Superset"].compactMap(\.self)).joined(separator: ". ")
  }
}

extension Array where Element == ExerciseTemplate {
  /// Three seconds per rep, 15 to get in position for each set and the rests, except the
  /// one after the last set. In a superset the first exercise only rests once its partner
  /// has run out of sets. A guess, so from 10 minutes up it goes in steps of five.
  var estimatedMinutes: Int? {
    var total = 0
    var lastRest = 0
    func perform(_ index: Int, of sets: [SetTarget], rests: Bool) {
      let set = sets[index]
      // A drop goes straight on from the set before it.
      let isDrop = index > 0 && sets[index - 1].restSeconds == 0
      lastRest = rests ? set.restSeconds : 0
      total += (isDrop ? 0 : 15) + Swift.max(1, set.reps) * 3 + lastRest
    }
    for row in supersetRows {
      for warmup in row.flatMap({ $0.warmups ?? [] }) {
        total += warmup.sets * (15 + warmup.reps * 3 + warmup.restSeconds)
      }
      let sets = row[0].plannedSets
      let partner = row.count == 2 ? row[1].plannedSets : []
      for index in 0..<Swift.max(sets.count, partner.count) {
        if sets.indices.contains(index) { perform(index, of: sets, rests: !partner.indices.contains(index)) }
        if partner.indices.contains(index) { perform(index, of: partner, rests: true) }
      }
    }
    guard total > 0 else { return nil }
    let minutes = Double(total - lastRest) / 60
    return minutes < 10 ? Swift.max(1, Int(minutes.rounded())) : Int((minutes / 5).rounded()) * 5
  }

  var totals: LocalizedStringKey {
    let sets = reduce(0) { $0 + $1.targetSets }
    return "^[\(count) exercise](inflect: true) · ^[\(sets) set](inflect: true) · about \(estimatedMinutes ?? 0) min"
  }
}
