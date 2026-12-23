import SwiftUI

/// Read-only overview: one card per exercise, a keycap in its muscle's color and
/// numbers big enough to read from the bench.
struct RoutineExerciseTable: View {
  let exercises: [ExerciseTemplate]
  var onEdit: () -> Void

  static let surface = Color(red: 28 / 255, green: 29 / 255, blue: 32 / 255)

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }

  var body: some View {
    let order = Dictionary(exercises.enumerated().map { ($1.id, $0 + 1) }) { first, _ in first }
    VStack(spacing: 10) {
      if exercises.isEmpty {
        ContentUnavailableView {
          Text("No exercises").font(.headline)
        } description: {
          Text("Tap Edit routine to add an exercise.").font(.subheadline)
        }
        .background(Self.surface, in: .rect(cornerRadius: 22, style: .continuous))
      }
      ForEach(exercises.supersetRows, id: \.[0].id) { group in
        if group.count == 2 {
          superset(group, order: order)
        } else {
          card(group[0], number: order[group[0].id] ?? 0)
            .background(Self.surface, in: .rect(cornerRadius: 22, style: .continuous))
        }
      }

      Button(action: onEdit) {
        Label("Edit routine", systemImage: "pencil")
          .font(.subheadline.bold())
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(.white.opacity(0.1), in: .capsule)
          .contentShape(.capsule)
      }
      .buttonStyle(TilePressStyle())
      .padding(.top, 8)
    }
  }

  private func superset(_ pair: [ExerciseTemplate], order: [UUID: Int]) -> some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    return VStack(spacing: 0) {
      HStack(spacing: 6) {
        Image(systemName: "link")
        Text("SUPERSET").tracking(1)
      }
      .font(.caption.weight(.heavy))
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, minHeight: 30)
      .background(Color.brand)

      card(pair[0], number: order[pair[0].id] ?? 0)
      Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 74)
      card(pair[1], number: order[pair[1].id] ?? 0)
    }
    .background(Self.surface)
    .clipShape(shape)
    .overlay { shape.strokeBorder(Color.brand, lineWidth: 2).allowsHitTesting(false) }
  }

  private func card(_ exercise: ExerciseTemplate, number: Int) -> some View {
    HStack(alignment: .top, spacing: 14) {
      SessionSetMark(phase: .active, number: number, size: 44, fill: MuscleGroup.of(exercise.name)?.color ?? .white)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(exercise.displayName)
            .textCase(.uppercase)
            .font(.headline.weight(.heavy))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          if let rest = exercise.restSummary {
            HStack(spacing: 4) {
              Image(systemName: "timer")
              Text(rest).monospacedDigit()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .fixedSize()
          }
        }

        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 4) {
          ForEach(exercise.setGroups) { group in
            GridRow {
              HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(group.count)")
                Text("×").foregroundStyle(.secondary)
                Text("\(group.reps)")
              }
              weight(group.weightKg)
              if group.isDrop {
                Text("DROP")
                  .font(.caption2.weight(.heavy))
                  .tracking(0.8)
                  .foregroundStyle(.black)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 3)
                  .background(Color.brandYellow, in: .capsule)
              }
            }
          }
        }
        .qsNumberFont(24, weight: .heavy)
        .foregroundStyle(.white)
      }
    }
    .padding(16)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(exercise.displayName)
    .accessibilityValue(exercise.spokenSummary(system))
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
    let lines = setGroups.map { group in
      let load = group.weightKg <= 0 ? "bodyweight" : "\(WeightFormatting.displayText(kg: group.weightKg, system: system)) \(unit)"
      return "\(group.count) \(group.count == 1 ? "set" : "sets") of \(group.reps), \(load)\(group.isDrop ? ", drop set" : "")"
    }
    let rest = restSummary.map { "Rest \($0)" }
    return (lines + [rest, supersetGroupId == nil ? nil : "Superset"].compactMap(\.self)).joined(separator: ". ")
  }
}

extension Array where Element == ExerciseTemplate {
  /// Three seconds per rep plus the rests, except the one after the last set. In a
  /// superset the first exercise only rests once its partner has run out of sets.
  var estimatedMinutes: Int? {
    var total = 0
    var lastRest = 0
    func perform(_ set: SetTarget, rests: Bool) {
      lastRest = rests ? set.restSeconds : 0
      total += Swift.max(1, set.reps) * 3 + lastRest
    }
    for row in supersetRows {
      let sets = row[0].plannedSets
      let partner = row.count == 2 ? row[1].plannedSets : []
      for index in 0..<Swift.max(sets.count, partner.count) {
        if sets.indices.contains(index) { perform(sets[index], rests: !partner.indices.contains(index)) }
        if partner.indices.contains(index) { perform(partner[index], rests: true) }
      }
    }
    return total > 0 ? Swift.max(1, Int((Double(total - lastRest) / 60).rounded())) : nil
  }

  var totals: LocalizedStringKey {
    let sets = reduce(0) { $0 + $1.targetSets }
    return "^[\(count) exercise](inflect: true) · ^[\(sets) set](inflect: true) · about \(estimatedMinutes ?? 0) min"
  }
}
