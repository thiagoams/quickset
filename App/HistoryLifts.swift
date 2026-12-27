import SwiftUI

// MARK: - Exercises in a finished workout

/// One exercise from a finished workout, numbered in the order it was started.
struct LoggedExercise: Identifiable {
  /// The exercise's own id, shared by all of its sets.
  var id: UUID
  var number: Int
  var name: String
  var warmups: [SetEntry]
  var sets: [SetEntry]

  static func list(in session: WorkoutSession) -> [LoggedExercise] {
    var exercises: [LoggedExercise] = []
    for entry in session.entries.sorted(by: { $0.timestamp < $1.timestamp }) {
      let index = exercises.firstIndex { $0.id == entry.exerciseId } ?? {
        exercises.append(LoggedExercise(
          id: entry.exerciseId,
          number: exercises.count + 1,
          name: entry.exerciseName,
          warmups: [],
          sets: []
        ))
        return exercises.count - 1
      }()
      if entry.kind == .warmup {
        exercises[index].warmups.append(entry)
      } else {
        exercises[index].sets.append(entry)
      }
    }
    return exercises
  }

  /// Routines give the same lift different ids, so the name counts too.
  func isSameLift(as entry: SetEntry) -> Bool {
    entry.exerciseId == id || Self.key(entry.exerciseName) == Self.key(name)
  }

  private static func key(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }
}

// MARK: - This time against last time

struct LiftComparison: Identifiable {
  enum Change: Equatable {
    case first
    case same
    case up(String)
    case down(String)
  }

  var exercise: LoggedExercise
  var lastSession: WorkoutSession?
  var lastSets: [SetEntry]
  var change: Change
  var summary: String

  var id: UUID { exercise.id }

  init(exercise: LoggedExercise, history: [WorkoutSession], system: MeasurementSystem) {
    self.exercise = exercise
    let previous = history.first { session in
      session.entries.contains { $0.kind != .warmup && exercise.isSameLift(as: $0) }
    }
    lastSession = previous
    lastSets = (previous?.entries ?? [])
      .filter { $0.kind != .warmup && exercise.isSameLift(as: $0) }
      .sorted { $0.timestamp < $1.timestamp }
    change = Self.change(from: lastSets, to: exercise.sets, system: system)
    summary = Self.summary(of: exercise, system: system)
  }

  /// Heaviest set, then the one with the most reps at that weight.
  private static func best(_ sets: [SetEntry]) -> SetEntry? {
    sets.max { ($0.weightKg, $0.reps) < ($1.weightKg, $1.reps) }
  }

  private static func change(
    from old: [SetEntry],
    to new: [SetEntry],
    system: MeasurementSystem
  ) -> Change {
    guard let now = best(new), let then = best(old) else { return .first }
    let weight = WeightFormatting.displayValue(kg: now.weightKg - then.weightKg, system: system)
    if abs(weight) >= 0.05 {
      let label = "\(number(abs(weight))) \(system.shortWeightLabel)"
      return weight > 0 ? .up(label) : .down(label)
    }
    let reps = now.reps - then.reps
    if reps == 0 { return .same }
    let label = "\(abs(reps)) \(abs(reps) == 1 ? "rep" : "reps")"
    return reps > 0 ? .up(label) : .down(label)
  }

  private static func summary(of exercise: LoggedExercise, system: MeasurementSystem) -> String {
    let sets = exercise.sets
    guard let top = best(sets) else { return "Warmup only" }
    let hasWeight = top.weightKg > 0
    let weight = weightText(top.weightKg, system: system)
    if sets.allSatisfy({ $0.reps == top.reps && $0.weightKg == top.weightKg }) {
      return "\(sets.count) × \(top.reps)" + (hasWeight ? " at \(weight)" : "")
    }
    return "\(sets.count) sets, " + (hasWeight ? "top \(weight)" : "best \(top.reps) reps")
  }

  static func setText(_ entry: SetEntry, system: MeasurementSystem) -> String {
    guard entry.weightKg > 0 else { return "\(entry.reps) \(entry.reps == 1 ? "rep" : "reps")" }
    return "\(entry.reps) × \(weightText(entry.weightKg, system: system))"
  }

  private static func weightText(_ kg: Double, system: MeasurementSystem) -> String {
    "\(number(WeightFormatting.displayValue(kg: kg, system: system))) \(system.shortWeightLabel)"
  }

  /// One decimal, and none when it would be a zero.
  private static func number(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
  }
}

private extension MeasurementSystem {
  var shortWeightLabel: String {
    switch self {
    case .metric: return "kg"
    case .imperial: return "lb"
    }
  }
}

/// Every lift in the workout, plus what to say about them.
struct LiftBoard {
  var lifts: [LiftComparison]
  var title: String
  var subtitle: String

  init(
    session: WorkoutSession,
    exercises: [LoggedExercise],
    allSessions: [WorkoutSession],
    system: MeasurementSystem
  ) {
    let history = allSessions
      .filter { $0.id != session.id && $0.startDate < session.startDate }
      .sorted { $0.startDate > $1.startDate }
    lifts = exercises.map { LiftComparison(exercise: $0, history: history, system: system) }
    title = Self.title(for: lifts)
    subtitle = Self.subtitle(for: lifts, routineName: session.routineName)
  }

  private static func title(for lifts: [LiftComparison]) -> String {
    var ups = 0
    var downs: [String] = []
    for lift in lifts {
      switch lift.change {
      case .up: ups += 1
      case .down: downs.append(lift.exercise.name)
      case .same, .first: break
      }
    }
    if let worst = downs.first {
      let score = ups > 0 ? "\(ups) up, \(downs.count) down." : "\(downs.count) down."
      return "\(score) \(worst), we need to talk."
    }
    if ups > 0 { return "\(ups) up, none down. Suspicious." }
    if lifts.contains(where: { $0.change == .same }) { return "Same as last time. Bold." }
    return "First time. Now there's a number to beat."
  }

  private static func subtitle(for lifts: [LiftComparison], routineName: String) -> String {
    let past = lifts.compactMap(\.lastSession)
    guard let last = past.first else { return "Nothing to compare with yet" }
    guard past.allSatisfy({ $0.id == last.id }) else {
      return "Compared with the last time you did each one"
    }
    let day = dayFormatter.string(from: last.startDate)
    let workout = last.routineName == routineName ? "your last \(routineName)" : last.routineName
    return "Compared with \(workout), \(day)"
  }

  private static let dayFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMM d"
    return df
  }()
}

// MARK: - Section

struct WorkoutLiftsSection: View {
  var board: LiftBoard
  /// Nil when the workout has no heart rate, or no telling which set it belongs to.
  var efforts: WorkoutHeart.Efforts?
  var system: MeasurementSystem

  @State private var openLift: UUID?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(board.title)
        .qsNumberFont(26, weight: .black)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text(board.subtitle)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
        .padding(.bottom, 10)

      ForEach(board.lifts) { lift in
        Divider().overlay(.white.opacity(0.14))
        row(lift)
        if openLift == lift.id {
          setTable(lift)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func row(_ lift: LiftComparison) -> some View {
    let isOpen = openLift == lift.id

    return Button {
      withAnimation(.snappy(duration: 0.25)) {
        openLift = isOpen ? nil : lift.id
      }
    } label: {
      HStack(alignment: .top, spacing: 12) {
        if efforts != nil {
          Text("\(lift.exercise.number)")
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityHidden(true)
        }

        VStack(alignment: .leading, spacing: 3) {
          Text(lift.exercise.name.uppercased())
            .qsFont(22, weight: .black)
            .fontWidth(.compressed)
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 8) {
            Text(lift.summary)
              .qsNumberFont(16)
              .foregroundStyle(.white.opacity(0.78))
            Image(systemName: "chevron.down")
              .font(.system(size: 11, weight: .bold))
              .foregroundStyle(.secondary)
              .rotationEffect(.degrees(isOpen ? 180 : 0))
              .accessibilityHidden(true)
          }
        }

        Spacer(minLength: 8)

        VStack(alignment: .trailing, spacing: 5) {
          changeLabel(lift.change)
          if let effort = efforts?.byExercise[lift.id] {
            HStack(spacing: 5) {
              Image(systemName: "heart.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(effort.zone.curveColor)
              Text("\(effort.peak)")
                .qsNumberFont(16)
                .foregroundStyle(.white.opacity(0.78))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Max \(effort.peak) BPM")
          }
        }
      }
      .padding(.vertical, 13)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
    .accessibilityHint("Shows every set next to last time")
  }

  @ViewBuilder
  private func changeLabel(_ change: LiftComparison.Change) -> some View {
    switch change {
    case .first:
      Text("New")
        .qsNumberFont(16, weight: .heavy)
        .foregroundStyle(Color.brandYellow)
    case .same:
      Text("Same")
        .qsNumberFont(16, weight: .heavy)
        .foregroundStyle(.secondary)
    case .up(let amount):
      changeArrow("arrowtriangle.up.fill", amount, tint: .routineGreen)
        .accessibilityLabel("Up \(amount)")
    case .down(let amount):
      changeArrow("arrowtriangle.down.fill", amount, tint: Color(red: 1, green: 0.6, blue: 0.3))
        .accessibilityLabel("Down \(amount)")
    }
  }

  private func changeArrow(_ symbol: String, _ amount: String, tint: Color) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
        .font(.system(size: 10, weight: .bold))
      Text(amount)
        .qsNumberFont(16, weight: .heavy)
    }
    .foregroundStyle(tint)
    .accessibilityElement(children: .ignore)
  }

  private func setTable(_ lift: LiftComparison) -> some View {
    let sets = lift.exercise.sets
    let last = lift.lastSets

    return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
      GridRow {
        Text("Set")
        Text("This time")
        Text("Last time")
      }
      .font(.footnote.weight(.semibold))
      .foregroundStyle(.secondary)

      ForEach(lift.exercise.warmups) { warmup in
        setRow("Warmup", now: warmup, then: nil)
      }
      ForEach(0..<max(sets.count, last.count), id: \.self) { index in
        setRow(
          "\(index + 1)",
          now: index < sets.count ? sets[index] : nil,
          then: index < last.count ? last[index] : nil
        )
      }
    }
    .padding(14)
    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .padding(.bottom, 16)
    .transition(.opacity)
  }

  private func setRow(_ label: String, now: SetEntry?, then: SetEntry?) -> some View {
    GridRow {
      Text(label)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(now.map { LiftComparison.setText($0, system: system) } ?? "—")
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(then.map { LiftComparison.setText($0, system: system) } ?? "—")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .qsNumberFont(15)
    .monospacedDigit()
  }
}
