import SwiftUI

/// What a finished workout left behind, ready for the news cards. Everything here was
/// measured or logged: a fact that did not happen is nil, and the cards work without it.
struct NewsFacts {
  /// The number that goes in giant letters.
  struct Highlight {
    var value: Double
    /// BPM, KG, LB or REPS.
    var unit: String
    /// The exercise behind it. Nil when nobody knows when each set happened.
    var move: String?
  }

  /// One spot of the drawing, both from 0 to 1.
  struct Point {
    var x: Double
    var y: Double
    var color: Color
  }

  /// The part of the drawing an exercise takes, from 0 to 1.
  struct Move: Identifiable {
    var id: Int
    var name: String
    var from: Double
    var to: Double
    var isHighlight: Bool
  }

  struct Lift {
    var move: String
    var amount: String
  }

  var routine: String
  var finishedAt: Date
  /// A workout from another day. "Live" and "only today" would be a lie.
  var isRerun = false
  var duration: TimeInterval
  /// Zero for a workout imported from Apple Health, which knows nothing about sets.
  var sets: Int
  /// Weight moved in all, reps when nothing had weight, or calories when there are no sets.
  /// Zero means nobody knows, and the cards leave it out.
  var total: Double
  var totalUnit: String
  var highlight: Highlight?
  /// True when `points` is the heart rate. False draws one hill per set, by weight.
  var isHeart: Bool
  var points: [Point]
  /// Where the drawing starts counting up from.
  var lowest: Double
  var moves: [Move]
  var heaviestMove: String?
  var record: Lift?
  var longestRestMinutes: Int?
  var calories: Double?
  var sweatLiters: Double?

  var totalText: String? {
    total > 0 ? "\(NewsNumber.text(total.rounded())) \(totalUnit.lowercased())" : nil
  }

  var setsText: String? {
    sets > 0 ? "\(sets) \(sets == 1 ? "set" : "sets")" : nil
  }

  var peak: Point? { points.max { $0.y < $1.y } }
}

// MARK: - From the workout

extension NewsFacts {
  private static let quiet = Color(red: 0.96, green: 0.91, blue: 0.04)
  private static let loud = Color(red: 0.98, green: 0.04, blue: 0.36)

  init(
    session: WorkoutSession,
    history: [WorkoutSession],
    stats: WorkoutFinishStats,
    breakdown: HeartRateZoneBreakdown?,
    system: MeasurementSystem,
    countsSweat: Bool
  ) {
    let exercises = LoggedExercise.list(in: session)
    let working = session.entries
      .filter { $0.kind != .warmup }
      .sorted { $0.timestamp < $1.timestamp }
    let weightUnit = system == .metric ? "KG" : "LB"
    func shown(_ kg: Double) -> Double { WeightFormatting.displayValue(kg: kg, system: system) }

    routine = stats.workoutTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    finishedAt = session.endDate ?? stats.endedAt ?? Date()
    duration = stats.duration
    sets = working.count

    let volume = working.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
    let reps = working.reduce(0) { $0 + $1.reps }
    calories = stats.activeCalories.flatMap { $0 >= 1 ? $0 : nil }
    if working.isEmpty {
      total = calories?.rounded() ?? 0
      totalUnit = "KCAL"
    } else {
      total = volume > 0 ? shown(volume) : Double(reps)
      totalUnit = volume > 0 ? weightUnit : "REPS"
    }

    let heaviest = working.filter { $0.weightKg > 0 }.max { $0.weightKg < $1.weightKg }
    heaviestMove = heaviest.map { Self.clean($0.exerciseName) }
    record = Self.record(in: exercises, history: history, system: system, unit: weightUnit)
    longestRestMinutes = Self.longestRest(in: session.entries)

    var sweaty = session
    sweaty.activeCalories = calories
    sweatLiters = countsSweat ? SweatEstimate.liters(for: sweaty) : nil

    if let breakdown, let heart = WorkoutHeart(breakdown: breakdown, session: session, exercises: exercises) {
      isHeart = true
      let bpms = heart.curve.map(\.bpm)
      let low = bpms.min() ?? 0
      let high = heart.peak.bpm
      let room = max(high - low, 20)
      let length = heart.end.timeIntervalSince(heart.start)
      func place(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(heart.start) / length))
      }
      lowest = low
      points = heart.curve.map {
        Point(
          x: place($0.date),
          y: ($0.bpm - low) / room,
          color: breakdown.zone(for: $0.bpm).curveColor
        )
      }
      let hardest = heart.efforts?.hardest.map(\.id)
      highlight = Highlight(
        value: high.rounded(),
        unit: "BPM",
        move: heart.efforts.map { $0.hardest.map { Self.clean($0.name) }.joined(separator: " + ") }
      )
      moves = (heart.efforts?.stretches ?? []).enumerated().map { index, stretch in
        Move(
          id: index,
          name: stretch.exercises.map { Self.clean($0.name) }.joined(separator: " + "),
          from: place(stretch.start),
          to: place(stretch.end),
          isHighlight: stretch.key == hardest
        )
      }
      return
    }

    // No heart rate: the sets themselves are the drawing.
    isHeart = false
    lowest = 0
    guard !working.isEmpty else {
      // Neither heart rate nor sets. The time inside is all there is, and the line stays flat.
      highlight = Highlight(value: max(1, (duration / 60).rounded()), unit: "MIN", move: nil)
      points = (0..<14).map { Point(x: (Double($0) + 0.5) / 14, y: 0.05, color: Self.quiet) }
      moves = []
      return
    }
    let strongest = heaviest ?? working.max { $0.reps < $1.reps }
    highlight = strongest.map {
      Highlight(
        value: $0.weightKg > 0 ? shown($0.weightKg) : Double($0.reps),
        unit: $0.weightKg > 0 ? weightUnit : "REPS",
        move: Self.clean($0.exerciseName)
      )
    }
    func size(_ entry: SetEntry) -> Double { heaviest == nil ? Double(entry.reps) : entry.weightKg }
    let top = max(working.map(size).max() ?? 1, 1)
    let step = 1 / Double(max(working.count, 1))
    points = working.enumerated().map { index, entry in
      Point(
        x: (Double(index) + 0.5) * step,
        y: 0.12 + 0.88 * size(entry) / top,
        color: entry.id == strongest?.id ? Self.loud : Self.quiet
      )
    }
    var moves: [Move] = []
    for (index, entry) in working.enumerated() {
      let name = Self.clean(entry.exerciseName)
      let isHighlight = entry.exerciseId == strongest?.exerciseId
      if let last = moves.indices.last, moves[last].name == name {
        moves[last].to = Double(index + 1) * step
      } else {
        moves.append(Move(
          id: moves.count,
          name: name,
          from: Double(index) * step,
          to: Double(index + 1) * step,
          isHighlight: isHighlight
        ))
      }
    }
    self.moves = moves
  }

  private static func clean(_ name: String) -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? "Something heavy" : name
  }

  /// The biggest jump over everything lifted before. A first time is not a record.
  private static func record(
    in exercises: [LoggedExercise],
    history: [WorkoutSession],
    system: MeasurementSystem,
    unit: String
  ) -> Lift? {
    let past = history.flatMap(\.entries).filter { $0.kind != .warmup && $0.weightKg > 0 }
    let jumps = exercises.compactMap { exercise -> (name: String, kg: Double)? in
      guard let now = exercise.sets.map(\.weightKg).max(),
            let before = past.filter({ exercise.isSameLift(as: $0) }).map(\.weightKg).max(),
            now - before >= 0.1
      else { return nil }
      return (exercise.name, now - before)
    }
    return jumps.max { $0.kg < $1.kg }.map {
      let gain = WeightFormatting.displayValue(kg: $0.kg, system: system)
      return Lift(move: clean($0.name), amount: "\(NewsNumber.text(gain)) \(unit)")
    }
  }

  /// Time between two sets, minus about half a minute of lifting. Only the long ones are news.
  private static func longestRest(in entries: [SetEntry]) -> Int? {
    let times = entries.map(\.timestamp).sorted()
    guard let gap = zip(times, times.dropFirst()).map({ $1.timeIntervalSince($0) }).max() else { return nil }
    let minutes = Int((gap - 30) / 60)
    return minutes >= 4 ? minutes : nil
  }
}

// MARK: - Headlines

/// One rule per kind of news. Each needs its fact, so the list is as long as the workout allows.
struct NewsStory: Identifiable, Equatable {
  enum Kind: String, Codable { case seen, heart, noise, record, rest, total }

  var id: Kind
  var text: String
  var reason: String
  var isRumor = false

  static func list(for facts: NewsFacts, name: String) -> [NewsStory] {
    var list = [NewsStory(id: .seen, text: "\(name) seen leaving the gym", reason: "Every workout")]
    if let highlight = facts.highlight, let move = highlight.move, facts.isHeart {
      list.append(.init(
        id: .heart,
        text: "\(move) blamed for \(NewsNumber.text(highlight.value))\u{a0}bpm",
        reason: "Highest heart rate"
      ))
    }
    if let move = facts.heaviestMove {
      list.append(.init(id: .noise, text: "Loud noise heard on \(move)", reason: "Heaviest set", isRumor: true))
    }
    if let record = facts.record {
      let amount = record.amount.replacingOccurrences(of: " ", with: "\u{a0}")
      list.append(.init(id: .record, text: "\(record.move) up \(amount), \(name) down", reason: "New record"))
    }
    if let minutes = facts.longestRestMinutes {
      list.append(.init(
        id: .rest,
        text: "\(name) rests \(minutes)\u{a0}min, claims it was\u{a0}2",
        reason: "Longest rest"
      ))
    }
    if facts.sets == 0, facts.total > 0 {
      list.append(.init(
        id: .total,
        text: "\(name) burns \(NewsNumber.text(facts.total))\u{a0}kcal, orders pizza",
        reason: "Calories"
      ))
    } else if facts.total > 0 {
      let verb = facts.totalUnit == "REPS" ? "does" : "moves"
      list.append(.init(
        id: .total,
        text: "\(name) \(verb) \(NewsNumber.text(facts.total.rounded()))\u{a0}\(facts.totalUnit), goes nowhere",
        reason: facts.totalUnit == "REPS" ? "Total reps" : "Total weight"
      ))
    }
    return list.map {
      var story = $0
      story.text = story.text.uppercased()
      return story
    }
  }
}

/// The three headless bodies of the Market card.
enum NewsBody: String, CaseIterable, Identifiable, Codable {
  case beast, chicken, squat

  var id: String { rawValue }

  var title: String {
    switch self {
    case .beast: return "The Beast"
    case .chicken: return "The Chicken"
    case .squat: return "The Squat"
    }
  }

  /// Two lines each. The first ones only make sense on this body.
  func headlines(name: String, facts: NewsFacts) -> [(String, String)] {
    let name = name.uppercased()
    let own: [(String, String)]
    switch self {
    case .beast: own = [("\(name) SKIPS", "LEG DAY AGAIN"), ("\(name) CAN'T", "REACH OWN BACK")]
    case .chicken: own = [("\(name) IS NOW", "80% CHICKEN"), ("\(name) LAYS", "A NEW RECORD")]
    case .squat: own = [("\(name) BLAMES", "THE BARBELL"), ("\(name) SWEARS", "IT WAS THE SHOES")]
    }
    var lines = [own[0], ("\(name) CLAIMS", "TO BE FINE"), own[1], ("THE FACE OF", "REGRET")]
    if let move = facts.highlight?.move {
      lines.append(("\(move.uppercased()) BLAMED", "FOR THIS FACE"))
    }
    lines.append(("\(name) SEEN", "LEAVING THE GYM"))
    return lines
  }
}

/// What the person did, right after their name and right before "LISTENING TO".
enum NewsPhrase {
  /// Workouts keep the number of their phrase: add new ones at the end.
  static let lines = [
    "PRETENDED TO BE ALIVE",
    "CONTEMPLATED LIFE",
    "SWEATED BULLETS",
    "BARGAINED HARD",
    "HELD IT TOGETHER",
    "CRIED BETWEEN SETS",
    "BLAMED THE PRE-WORKOUT",
    "FLEXED AT NOBODY",
    "MADE BARNYARD NOISES",
    "LOST COUNT ON PURPOSE",
    "BEGGED THE BARBELL FOR MERCY",
    "ALMOST TEXTED THE EX",
    "FOUGHT GRAVITY AND LOST",
    "SANG OUT LOUD BY ACCIDENT",
    "LEFT A SUSPICIOUS PUDDLE",
    "SAID LAST SET AND LIED",
    "LIFTED OUT OF PURE SPITE",
    "MADE EYE CONTACT MID-GRUNT",
    "FAKED A PHONE CALL TO REST",
    "WALKED LIKE A NEWBORN GIRAFFE",
    "TRUSTED A FART AND LOST",
    "STARED INTO THE VOID",
    "WINKED AT THE MIRROR",
    "AGED TEN YEARS",
    "DESCENDED INTO MADNESS",
    "BECAME ONE WITH THE FLOOR",
    "PRAYED TO THE PROTEIN GODS",
    "RAN ON CAFFEINE AND DENIAL",
    "WENT FULL GOBLIN",
    "DIED DURING THE WARMUP",
    "SAW THE LIGHT",
  ]

  static func text(_ line: Int) -> String { lines[line % lines.count] }

  /// Looks random, but it is always the same for the same workout.
  static func first(for id: UUID) -> Int { Int(id.uuid.3) % lines.count }

  /// Jumps around the list. As long as it does not hold a multiple of 7 phrases, all of them
  /// show up before one comes back.
  static func next(after line: Int) -> Int { (line + 7) % lines.count }
}

/// The cards are in English, so the numbers are too.
enum NewsNumber {
  static func text(_ value: Double) -> String {
    let isWhole = abs(value - value.rounded()) < 0.05
    return value.formatted(
      .number.precision(.fractionLength(isWhole ? 0 : 1)).locale(Locale(identifier: "en_US"))
    )
  }

  static func date(_ date: Date, _ format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    return formatter.string(from: date)
  }
}
