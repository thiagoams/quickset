import SwiftUI
import UIKit

// BENSOLETA: two windows, like split screen. The character and the stats on top, the sets
// below. The divider between them moves, and settles on one of three sizes.
//
// Everything here only draws and reports taps. `WorkoutSessionView` owns the session.

enum BensoletaStyle {
  static let windowFill = Color(red: 31 / 255, green: 31 / 255, blue: 35 / 255)
  static let activeFill = Color(red: 49 / 255, green: 49 / 255, blue: 55 / 255)
  static let wellFill = Color(red: 70 / 255, green: 70 / 255, blue: 77 / 255)
  /// The number that is open.
  static let openFill = Color(red: 91 / 255, green: 92 / 255, blue: 100 / 255)
  /// The bar with Done, its Type button and the pill above it.
  static let barFill = Color(red: 58 / 255, green: 59 / 255, blue: 65 / 255)
  static let typeFill = Color(red: 85 / 255, green: 86 / 255, blue: 93 / 255)
  static let pillFill = Color(red: 68 / 255, green: 69 / 255, blue: 76 / 255)
  /// The number being turned, in the same yellow as on the Watch.
  static let turning = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  static let tileFill = Color(red: 29 / 255, green: 30 / 255, blue: 34 / 255)
  static let tileLip = Color(red: 185 / 255, green: 185 / 255, blue: 189 / 255)
  static let divider = Color(red: 52 / 255, green: 52 / 255, blue: 58 / 255)
  static let secondary = Color(red: 174 / 255, green: 174 / 255, blue: 182 / 255)
  static let warmup = Color(red: 250 / 255, green: 226 / 255, blue: 76 / 255)
  static let mint = FocusedWorkoutChrome.sessionMint
  /// Back and the routine button. Dark enough for white text over white clouds.
  static let barTint = Color.black.opacity(0.45)
  static let barGlass = Glass.regular.tint(barTint)
  static let spring = Animation.spring(response: 0.36, dampingFraction: 0.86)

  /// A weight already in the person's unit.
  static func weight(_ value: Double) -> String {
    WeightFormatting.displayText(kg: value, system: .metric)
  }

  /// Numbers are always SF Rounded, also inside a name or a note.
  static func text(_ string: String, font: Font, digits: Font) -> Text {
    var result = AttributedString()
    for character in string {
      var piece = AttributedString(String(character))
      piece.font = character.isNumber ? digits : font
      result += piece
    }
    return Text(result)
  }
}

/// One row of the set list.
struct BensoletaSet: Identifiable, Equatable {
  enum ID: Hashable {
    case warmup(UUID)
    case working(Int)
  }

  enum Phase {
    case done, next, later
  }

  let id: ID
  var phase: Phase
  var target: SetTarget
  /// A later set has other numbers, so copying down would change something.
  var canCopyDown = false
  var canRemove = false

  var isWarmup: Bool {
    if case .warmup = id { return true }
    return false
  }

  var title: String {
    switch id {
    case .warmup: return "Warmup"
    case let .working(index): return "Set \(index + 1)"
    }
  }
}

/// One exercise of the workout: its sets while in focus, a row while it waits.
struct BensoletaExercise: Identifiable, Equatable {
  let id: UUID
  var name: String
  var completedSets: Int
  var totalSets: Int
  var isComplete: Bool
  var isSuperset: Bool
  var detail: String
  var note: String?
  var supersetText: String?
  var sets: [BensoletaSet]
}

struct BensoletaActions {
  var back: (() -> Void)?
  /// Nil once every set is done: the main button finishes the workout then.
  var finish: (() -> Void)?
  var select: (UUID) -> Void
  var addSet: () -> Void
  var addWarmup: () -> Void
  var edit: (BensoletaSet.ID, SetTarget) -> Void
  var copyDown: (BensoletaSet.ID) -> Void
  /// Copies one number to the sets still to do, and nothing else of the set.
  var copyNumber: (BensoletaNumber) -> Void
  var undoSet: (BensoletaSet.ID) -> Void
  var remove: (BensoletaSet.ID) -> Void
  var rename: (String) -> Void
  var saveNote: (String) -> Void
  /// Nil when there is nothing to undo.
  var undoLast: (() -> Void)?
  /// Nil for the only exercise of the workout.
  var deleteExercise: (() -> Void)?
}

/// Heart rate zone next to the character.
struct BensoletaZone: Equatable {
  var current: HeartRateZone?
  /// Intelligent Rest is on: zone 1 is when to lift.
  var marksLift: Bool
}

// MARK: - Screen

/// How the screen is shared between the two windows.
@MainActor @Observable
final class BensoletaSplit {
  enum Stop: CaseIterable {
    case sets, half, character

    var spoken: String {
      switch self {
      case .sets: return "More room for the sets"
      case .half: return "Half and half"
      case .character: return "More room for the character"
      }
    }
  }

  private(set) var stop = Stop.half
  /// Height of the top window under the finger. Nil at rest on a stop.
  private var held: CGFloat?
  @ObservationIgnored private var start: CGFloat?
  /// What is on screen right now, also halfway through an animation.
  @ObservationIgnored var shown: CGFloat = 0

  func top(_ metrics: BensoletaMetrics) -> CGFloat { held ?? metrics.top(stop) }

  func drag(by distance: CGFloat, _ metrics: BensoletaMetrics) {
    let from = start ?? shown
    start = from
    let next = from + distance
    let edge = min(max(next, metrics.top(.sets)), metrics.top(.character))
    // Past the ends it gives a little, then pulls back.
    held = edge + (next - edge) * 0.18
  }

  /// Settles on the stop the finger was heading to.
  func release(speed: CGFloat = 0, _ metrics: BensoletaMetrics, reduceMotion: Bool) {
    guard let held else { return }
    let speed = min(max(speed, -2600), 2600)
    let aim = held + speed * 0.16
    let next = Stop.allCases.min { abs(metrics.top($0) - aim) < abs(metrics.top($1) - aim) } ?? .half
    settle(next, speed: speed, from: held, metrics, reduceMotion: reduceMotion)
  }

  func settle(
    _ next: Stop,
    speed: CGFloat = 0,
    from: CGFloat? = nil,
    _ metrics: BensoletaMetrics,
    reduceMotion: Bool
  ) {
    let distance = metrics.top(next) - (from ?? shown)
    let push = abs(distance) < 1 ? 0 : min(max(speed / distance, -12), 12)
    start = nil
    withAnimation(reduceMotion ? nil : .interpolatingSpring(stiffness: 340, damping: 33, initialVelocity: push)) {
      stop = next
      held = nil
    }
  }

  func step(_ way: Int, _ metrics: BensoletaMetrics, reduceMotion: Bool) {
    let all = Stop.allCases
    let index = min(max((all.firstIndex(of: stop) ?? 1) + way, 0), all.count - 1)
    settle(all[index], metrics, reduceMotion: reduceMotion)
  }
}

struct BensoletaScreen<Stats: View, MainAction: View>: View {
  var routineName: String
  var position: String
  var stage: WorkoutStageLabModel
  /// Nil without a Watch: there is no heart rate to show.
  var zone: BensoletaZone?
  /// The exercise the session is on. The sets follow it with an animation.
  var currentID: UUID
  var exercises: [BensoletaExercise]
  var actions: (UUID) -> BensoletaActions
  /// The workout, to count where the hint about the numbers was seen. Nil while it is not in front.
  var hintWorkout: UUID?
  /// Gets the size of the numbers, which grow with the character's window.
  @ViewBuilder var stats: (CGFloat) -> Stats
  @ViewBuilder var mainAction: MainAction

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var split = BensoletaSplit()
  @State private var dial = BensoletaDial()
  @State private var openSet: BensoletaSet.ID?
  /// Room under the sets to bring a number above the keyboard. Kept until the number closes,
  /// so going from one number to the next moves nothing.
  @State private var typingRoom: CGFloat = 0
  /// The keyboard took the character's place, who comes back after.
  @State private var returnsToHalf = false
  @State private var hinted: Set<HintMoment> = []
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  /// The exercise on screen. Trails `currentID` while the last one fades.
  @State private var focusID: UUID?
  @State private var isLeaving = false
  /// The first exercise is simply there. The ones after it come in line by line.
  @State private var animatesIn = false
  @State private var openedAt = Date.now
  @State private var loggedAt = Date.distantPast

  @State private var headingY: CGFloat = 0
  @State private var isListUp = false
  @State private var returnsToCharacter = false

  private enum Anchor: Hashable {
    case top, heading
  }

  private struct SetsState: Equatable {
    var exercise: UUID?
    var phases: [BensoletaSet.Phase]
  }

  /// Before the first set, and once more in the first rest.
  private enum HintMoment: Hashable {
    case start, rest
  }

  private var hintMoment: HintMoment? {
    guard hintWorkout != nil, scenePhase == .active, dial.open == nil, !NumberHint.shared.isLearned,
          focus?.sets.contains(where: { $0.phase == .next }) == true else { return nil }
    switch (exercises.reduce(0) { $0 + $1.sets.count { $0.phase == .done } }, stage.restTimerActive) {
    case (0, false): return .start
    case (1, true): return .rest
    default: return nil
    }
  }

  private func hint(at moment: HintMoment?) async {
    guard let moment, let hintWorkout, !hinted.contains(moment) else { return }
    // After his first line, or after the cheer for the set.
    try? await Task.sleep(for: .seconds(moment == .start ? 2.8 : 4.5))
    guard !Task.isCancelled else { return }
    hinted.insert(moment)
    let unit = MeasurementSystem(rawValue: measurementSystemRaw) == .imperial ? "LB" : "KG"
    await NumberHint.shared.show("TOO EASY? TAP THE \(unit)", in: hintWorkout, reduceMotion: reduceMotion)
  }

  private var focus: BensoletaExercise? {
    exercises.first { $0.id == focusID } ?? exercises.first { $0.id == currentID }
  }

  /// The set to do now, or the last one once all are done.
  private var nowID: BensoletaSet.ID? {
    (focus?.sets.first { $0.phase == .next } ?? focus?.sets.last)?.id
  }

  /// The sets still to do that have another value for this number.
  private func later(than number: BensoletaNumber) -> [BensoletaSet] {
    guard case let .working(index) = number.set, let sets = focus?.sets,
          let mine = sets.first(where: { $0.id == number.set })?.target else { return [] }
    return sets.filter { set in
      guard case let .working(other) = set.id, other > index, set.phase != .done else { return false }
      switch number {
      case .reps: return set.target.reps != mine.reps
      case .weight: return set.target.weightKg != mine.weightKg
      // No rest is a drop into the next set, so it stays put.
      case .rest: return set.target.restSeconds != mine.restSeconds && set.target.restSeconds > 0
      case .countdown, .planned: return false
      }
    }
  }

  private var spread: BensoletaSpread? {
    guard let source = dial.source, let value = dial.changed, let focus else { return nil }
    let count = later(than: source.number).count
    guard count > 0 else { return nil }
    var number = "\(source.text(value)) \(source.unit)"
    if case .rest = source.number { number += " rest" }
    return BensoletaSpread(text: "Use \(number) on the next \(count == 1 ? "set" : "\(count) sets")") {
      withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { actions(focus.id).copyNumber(source.number) }
    }
  }

  /// Room for the pill under the row that is open.
  private var needsPillRoom: Bool {
    guard case let .working(index) = dial.open?.set else { return false }
    return focus?.sets.contains {
      if case let .working(other) = $0.id { return other > index && $0.phase != .done }
      return false
    } ?? false
  }

  /// What comes after the one in focus, what was skipped, then what is done.
  private var groups: [(title: String, exercises: [BensoletaExercise])] {
    guard let focus, let index = exercises.firstIndex(where: { $0.id == focus.id }) else { return [] }
    let others = exercises[(index + 1)...] + exercises[..<index]
    return [
      ("Up next", others.filter { !$0.isComplete }),
      ("Done", exercises.filter { $0.isComplete && $0.id != focus.id })
    ].filter { !$0.1.isEmpty }
  }

  var body: some View {
    GeometryReader { geo in
      let metrics = BensoletaMetrics(
        width: geo.size.width,
        height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom,
        topInset: geo.safeAreaInsets.top,
        bottomInset: geo.safeAreaInsets.bottom
      )
      ScrollViewReader { scroll in
        BensoletaWindows(split: split, metrics: metrics) { top in
          BensoletaStage(model: stage, zone: zone, metrics: metrics, top: top, stats: stats)
            .contentShape(.rect)
            .onTapGesture { dial.close() }
        } sets: {
          setsWindow(metrics, scroll)
        }
        .frame(width: metrics.width, height: metrics.height)
        .overlayPreferenceValue(BensoletaDialAnchors.self) {
          BensoletaDialOverlay(dial: dial, anchors: $0, spread: spread)
        }
        .coordinateSpace(.named(BensoletaDialOverlay.space))
        .environment(dial)
        .ignoresSafeArea()
        .task(id: currentID) { await follow(currentID, scroll) }
        .task(id: hintMoment) { await hint(at: hintMoment) }
        .task(id: dial.open) {
          guard dial.open?.set != nil, !NumberHint.shared.isLearned else { return }
          try? await Task.sleep(for: .milliseconds(500))
          if !Task.isCancelled { dial.hop() }
        }
        .onChange(of: focus?.sets.count { $0.phase == .done } ?? 0) { before, after in
          if after > before { loggedAt = .now }
        }
        .onChange(of: SetsState(exercise: focus?.id, phases: focus?.sets.map(\.phase) ?? [])) { before, after in
          openSet = nil
          dial.close()
          // Another exercise starts from the top.
          if before.exercise == after.exercise { showNow(scroll) }
        }
        .onChange(of: split.stop) { _, stop in
          guard stop == .character else { return }
          dial.close()
          showNow(scroll)
        }
        .onChange(of: dial.open) { before, open in
          guard let open else {
            if returnsToHalf, split.stop == .sets { split.settle(.half, metrics, reduceMotion: reduceMotion) }
            returnsToHalf = false
            withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { typingRoom = 0 }
            return
          }
          guard let set = open.set, set != before?.set else { return }
          openSet = nil
          if split.stop == .character { split.settle(.half, metrics, reduceMotion: reduceMotion) }
          show(set, scroll)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
          guard dial.isTyping, let set = dial.open?.set,
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
          let button = BensoletaMetrics.buttonGap + BensoletaMetrics.buttonHeight + metrics.buttonBottom
          typingRoom = max(0, metrics.height - frame.minY - button)
          if split.stop != .sets {
            returnsToHalf = true
            split.settle(.sets, metrics, reduceMotion: reduceMotion)
          }
          // To the top of the list, which is the same place while the windows still move.
          show(set, scroll, anchor: .top)
        }
        .onChange(of: openSet) { _, open in
          guard let open else { return }
          dial.close()
          if split.stop == .character { split.settle(.half, metrics, reduceMotion: reduceMotion) }
          show(open, scroll)
        }
        .toolbar { toolbar(metrics, scroll) }
      }
    }
    // The alerts bring their own room for the keyboard. The windows stay where they are.
    .ignoresSafeArea(.keyboard)
    .background(Color.black.ignoresSafeArea())
    .navigationBarTitleDisplayMode(.inline)
    // Three numbers share a row. Past this size they no longer fit side by side.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .onAppear { openedAt = .now }
  }

  /// Brings all of a row that just grew, or just came in, into view.
  private func show(_ set: BensoletaSet.ID, _ scroll: ScrollViewProxy, anchor: UnitPoint? = nil) {
    Task { @MainActor in
      // It needs a layout pass first.
      try? await Task.sleep(for: .milliseconds(60))
      withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { scroll.scrollTo(set, anchor: anchor) }
    }
  }

  /// Brings the set to do now into view. With the character's window open it is the only one.
  private func showNow(_ scroll: ScrollViewProxy, animated: Bool = true) {
    guard let nowID else { return }
    withAnimation(reduceMotion || !animated ? nil : BensoletaStyle.spring) {
      scroll.scrollTo(nowID, anchor: split.stop == .character ? .top : nil)
    }
  }

  /// Moves the focus to `id`: the old lines fade, then the new ones come in one by one.
  /// A new change of exercise cancels this one.
  private func follow(_ id: UUID, _ scroll: ScrollViewProxy) async {
    guard focusID != id else {
      // Undone before the lines had left.
      withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { isLeaving = false }
      return
    }
    let last = exercises.first { $0.id == focusID }
    // The session settles on its exercise right after the screen opens.
    let animates = last != nil && !reduceMotion && Date.now.timeIntervalSince(openedAt) > 0.5
    if animates {
      if last?.isComplete == true, Date.now.timeIntervalSince(loggedAt) < 0.4 {
        // Lets the last check be seen.
        try? await Task.sleep(for: .milliseconds(520))
        guard !Task.isCancelled else { return }
      }
      dial.close()
      withAnimation(.easeOut(duration: 0.13)) { isLeaving = true }
      try? await Task.sleep(for: .milliseconds(130))
      guard !Task.isCancelled else { return }
    }
    animatesIn = animates
    focusID = id
    openSet = nil
    isLeaving = false
    isListUp = false
    returnsToCharacter = false
    guard split.stop == .character else { return }
    // The new sets need a layout pass before one of them can be brought up.
    try? await Task.sleep(for: .milliseconds(30))
    showNow(scroll, animated: false)
  }

  @ToolbarContentBuilder
  private func toolbar(_ metrics: BensoletaMetrics, _ scroll: ScrollViewProxy) -> some ToolbarContent {
    let actions = actions(currentID)
    if let back = actions.back {
      ToolbarItem(placement: .topBarLeading) {
        // The system's own button, like Finish: only the glass is darker.
        Button("Back", systemImage: "chevron.backward", action: back)
          .buttonStyle(.glassProminent)
          .tint(BensoletaStyle.barTint)
      }
    }
    ToolbarItem(placement: .principal) {
      Button { toggleList(metrics, scroll) } label: {
        HStack(spacing: 6) {
          BensoletaStyle.text(
            "\(routineName) · \(position)",
            font: .subheadline.weight(.semibold),
            digits: .system(.subheadline, design: .rounded, weight: .bold)
          )
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .contentTransition(.numericText())
          .animation(reduceMotion ? nil : BensoletaStyle.spring, value: position)
          if exercises.count > 1 {
            Image(systemName: "chevron.down")
              .font(.caption.weight(.bold))
              .rotationEffect(.degrees(isListUp ? 180 : 0))
              .animation(reduceMotion ? nil : BensoletaStyle.spring, value: isListUp)
          }
        }
        .foregroundStyle(.white)
      }
      .buttonStyle(.glass(BensoletaStyle.barGlass))
      .buttonBorderShape(.capsule)
      .allowsHitTesting(exercises.count > 1)
      .accessibilityLabel("\(routineName), \(position)")
      .accessibilityHint(isListUp ? "Goes back to the current exercise" : "Shows all exercises")
    }
    if let finish = actions.finish {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Finish", role: .destructive, action: finish)
          .buttonStyle(.glassProminent)
          .tint(.red)
      }
    }
  }

  /// Up to the other exercises and back, from the name of the workout.
  private func toggleList(_ metrics: BensoletaMetrics, _ scroll: ScrollViewProxy) {
    dial.close()
    if isListUp {
      withAnimation(reduceMotion ? nil : FocusedWorkoutChrome.pagerSpring) {
        scroll.scrollTo(Anchor.top, anchor: .top)
      }
      if returnsToCharacter { split.settle(.character, metrics, reduceMotion: reduceMotion) }
      returnsToCharacter = false
    } else {
      returnsToCharacter = split.stop == .character
      if returnsToCharacter { split.settle(.half, metrics, reduceMotion: reduceMotion) }
      withAnimation(reduceMotion ? nil : FocusedWorkoutChrome.pagerSpring) {
        scroll.scrollTo(Anchor.heading, anchor: .top)
      }
    }
  }

  // MARK: Sets window

  private func setsWindow(_ metrics: BensoletaMetrics, _ scroll: ScrollViewProxy) -> some View {
    VStack(spacing: 0) {
      if let focus {
        VStack(spacing: 0) {
          BensoletaTitle(exercise: focus, actions: actions(focus.id))
            .modifier(BensoletaEntrance(line: 0, animates: animatesIn))
            .id(focus.id)
            .opacity(isLeaving ? 0 : 1)
            .frame(height: BensoletaMetrics.titleHeight)
          list(focus, scroll)
        }
        .dialWindow()
      }
      mainAction
        .frame(height: BensoletaMetrics.buttonHeight)
        .dialBar()
        .padding(.horizontal, 16)
        .padding(.top, BensoletaMetrics.buttonGap)
        .padding(.bottom, metrics.buttonBottom)
        .background(BensoletaStyle.windowFill)
    }
    .background(BensoletaStyle.windowFill)
    .clipShape(.rect(
      topLeadingRadius: BensoletaMetrics.corner,
      topTrailingRadius: BensoletaMetrics.corner,
      style: .continuous
    ))
  }

  private func list(_ focus: BensoletaExercise, _ scroll: ScrollViewProxy) -> some View {
    let isSmall = split.stop == .character
    return ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Color.clear.frame(height: 0).id(Anchor.top)
        BensoletaSetList(
          exercise: focus,
          animatesIn: animatesIn,
          openSet: $openSet,
          onAdd: { show($0, scroll) },
          actions: actions(focus.id)
        )
        upNext(focus)
        Color.clear.frame(height: typingRoom)
      }
      .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: dial.open)
      .opacity(isLeaving ? 0 : 1)
      .coordinateSpace(.named("bensoleta.list"))
    }
    // A list of its own for each exercise, so none starts where the last was scrolled to.
    .id(focus.id)
    .scrollIndicators(.hidden)
    .scrollDisabled(isSmall)
    .contentMargins(.bottom, isSmall ? 0 : needsPillRoom ? 64 : 24, for: .scrollContent)
    .onScrollGeometryChange(for: Bool.self) { [headingY] scroll in
      let furthest = scroll.contentSize.height + scroll.contentInsets.bottom - scroll.containerSize.height
      let goal = min(headingY, furthest)
      return goal > 8 && scroll.contentOffset.y >= goal - 8
    } action: { _, isUp in
      isListUp = isUp
    }
    .overlay(alignment: .bottom) {
      LinearGradient(
        colors: [BensoletaStyle.windowFill.opacity(0), BensoletaStyle.windowFill],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 24)
      .opacity(isSmall ? 0 : 1)
      .allowsHitTesting(false)
    }
  }

  @ViewBuilder
  private func upNext(_ focus: BensoletaExercise) -> some View {
    let groups = groups
    let lines = focus.sets.count + 1
    VStack(alignment: .leading, spacing: 0) {
      ForEach(groups.indices, id: \.self) { index in
        Text(groups[index].title)
          .qsFont(19, weight: .bold)
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .padding(.top, 24)
          .padding(.bottom, 10)
          .accessibilityAddTraits(.isHeader)
        ForEach(groups[index].exercises) { exercise in
          Button { actions(currentID).select(exercise.id) } label: {
            BensoletaExerciseRow(exercise: exercise)
          }
          .buttonStyle(BensoletaRowPressStyle())
          .accessibilityLabel(exercise.name)
          .accessibilityValue("\(exercise.completedSets) of \(exercise.totalSets) sets done")
          .accessibilityHint("Makes this the current exercise")
        }
      }
    }
    .id(Anchor.heading)
    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("bensoleta.list")).minY } action: { headingY = $0 }
    .modifier(BensoletaEntrance(line: lines, animates: animatesIn))
  }
}

/// The two windows with the divider between them. The only view that follows the finger, so
/// the sets are not rebuilt while it moves.
private struct BensoletaWindows<Stage: View, Sets: View>: View {
  var split: BensoletaSplit
  var metrics: BensoletaMetrics
  @ViewBuilder var stage: (CGFloat) -> Stage
  @ViewBuilder var sets: Sets

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var isHeld = false

  var body: some View {
    BensoletaWindowsLayout(top: split.top(metrics), stage: stage, sets: sets, grip: grip, drag: resize) {
      split.shown = $0
    }
    .onChange(of: isHeld) { _, held in
      // The system took the touch away. After a normal lift there is nothing left to let go.
      if !held { split.release(metrics, reduceMotion: reduceMotion) }
    }
  }

  private var resize: some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .global)
      .updating($isHeld) { _, held, _ in held = true }
      .onChanged { split.drag(by: $0.translation.height, metrics) }
      .onEnded { split.release(speed: $0.velocity.height, metrics, reduceMotion: reduceMotion) }
  }

  /// A tap does what a drag does: from the middle, more room for the sets. From the ends,
  /// back to the middle.
  private func toggle() {
    split.settle(split.stop == .half ? .sets : .half, metrics, reduceMotion: reduceMotion)
  }

  private var grip: some View {
    Capsule()
      .fill(.white)
      .frame(width: 44, height: 5)
      .scaleEffect(isHeld ? 1.25 : 1)
      .animation(reduceMotion ? nil : .spring(duration: 0.25), value: isHeld)
      .frame(width: 140, height: 44)
      .contentShape(.rect)
      .onTapGesture(perform: toggle)
      .gesture(resize)
      .accessibilityElement()
      .accessibilityLabel("Window size")
      .accessibilityValue(split.stop.spoken)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { toggle() }
      .accessibilityAdjustableAction { way in
        split.step(way == .increment ? 1 : -1, metrics, reduceMotion: reduceMotion)
      }
  }
}

/// Lays both windows out again on every frame of the animation, so the drawing and the
/// divider never come apart.
private struct BensoletaWindowsLayout<Stage: View, Sets: View, Grip: View, Resize: Gesture>: View, Animatable {
  var top: CGFloat
  var stage: (CGFloat) -> Stage
  var sets: Sets
  var grip: Grip
  var drag: Resize
  var onLayout: (CGFloat) -> Void

  var animatableData: CGFloat {
    get { top }
    set { top = newValue }
  }

  var body: some View {
    VStack(spacing: BensoletaMetrics.gap) {
      stage(top)
        .clipShape(.rect(
          bottomLeadingRadius: BensoletaMetrics.corner,
          bottomTrailingRadius: BensoletaMetrics.corner,
          style: .continuous
        ))
        .contentShape(.rect)
        .gesture(drag)
      sets
        .frame(maxHeight: .infinity, alignment: .top)
    }
    .overlay(alignment: .top) {
      grip.offset(y: top + BensoletaMetrics.gap / 2 - 22)
    }
    .onGeometryChange(for: CGFloat.self) { [top] _ in top } action: { onLayout($0) }
  }
}

/// Where things sit, scaled from a 390 × 844 screen.
struct BensoletaMetrics: Equatable {
  var width: CGFloat
  /// The whole screen, safe areas included.
  var height: CGFloat
  /// Status bar and navigation bar.
  var topInset: CGFloat
  /// Home indicator.
  var bottomInset: CGFloat

  /// The black line between the two windows.
  static let gap: CGFloat = 14
  static let corner: CGFloat = 30
  static let titleHeight: CGFloat = 72
  static let setHeight: CGFloat = 57
  static let buttonHeight: CGFloat = 52
  static let buttonGap: CGFloat = 10

  var scale: CGFloat { min(1.15, max(0.7, height / 844)) }
  var buttonBottom: CGFloat { max(16, bottomInset) }

  /// Height of the character's window on each stop.
  func top(_ stop: BensoletaSplit.Stop) -> CGFloat {
    switch stop {
    // The face and the stats, right under the bar.
    case .sets: return (topInset + 104).rounded()
    case .half: return max(top(.sets) + 60, (396 * scale).rounded())
    // Leaves the name, the set to do now and the button.
    case .character:
      let sets = Self.titleHeight + Self.setHeight + Self.buttonGap + Self.buttonHeight + buttonBottom
      return max(top(.half) + 60, (height - Self.gap - sets).rounded())
    }
  }

  /// A value for each stop, and everything in between.
  private func along(_ top: CGFloat, _ sets: CGFloat, _ half: CGFloat, _ character: CGFloat) -> CGFloat {
    let middle = self.top(.half)
    let (from, to, start, end) = top < middle
      ? (sets, half, self.top(.sets), middle)
      : (half, character, middle, self.top(.character))
    return from + (to - from) * min(1, max(0, (top - start) / (end - start)))
  }

  /// Everything drawn in the character's window when it is `top` tall.
  func scene(_ top: CGFloat) -> Scene {
    let stats = along(top, 46, 52, 88)
    let headroom = topInset - 8
    let roomy = max(120, top - stats - 22 - headroom)
    let half = max(120, self.top(.half) - 52 - 22 - headroom)
    // In the small window he keeps his size and only the face is left over the stats.
    let share: CGFloat = 1 - 23 / 300
    let size = min(width * 0.95, max(roomy, half * 0.86) / share)
    let floor = headroom + max(roomy, size * share)
    let height = max(width * 2159 / 1800, floor / 0.763, (top - floor) / 0.237)
    let bar = along(top, 90, 130, 226) * min(1, scale)
    return Scene(
      statsHeight: stats,
      numberSize: along(top, 18, 19, 36),
      shade: stats + along(top, 26, 48, 72),
      characterSize: size,
      characterTop: floor - size * share,
      floor: floor,
      sceneHeight: height,
      barHeight: bar,
      barsOpacity: min(1, max(0, (top - (self.top(.half) - 96)) / 70))
    )
  }

  struct Scene {
    var statsHeight: CGFloat
    var numberSize: CGFloat
    var shade: CGFloat
    var characterSize: CGFloat
    var characterTop: CGFloat
    /// Where the feet are. The art leaves 23 pt of every 300 under them.
    var floor: CGFloat
    var sceneHeight: CGFloat
    var barHeight: CGFloat
    var barsOpacity: CGFloat

    var sceneWidth: CGFloat { sceneHeight * 1800 / 2159 }
    /// The drawn floor sits at 76% of the scenes.
    var sceneTop: CGFloat { floor - sceneHeight * 0.763 }
  }
}

// MARK: - Stage

private struct BensoletaStage<Stats: View>: View {
  var model: WorkoutStageLabModel
  var zone: BensoletaZone?
  var metrics: BensoletaMetrics
  var top: CGFloat
  @ViewBuilder var stats: (CGFloat) -> Stats

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isLifting = false
  @State private var isSpeaking = false
  /// What the balloon says. A moment behind the model.
  @State private var spokenLine: String?

  /// Drawn once at this size and scaled, so the GIF is not laid out on every frame.
  private static var artSize: CGFloat { 300 }

  private var line: String { (NumberHint.shared.line ?? model.speechText).replacingOccurrences(of: "\n", with: " ") }

  private struct SpeechCue: Equatable {
    var line: String
    var restStartedAt: Date?
  }

  var body: some View {
    let scene = metrics.scene(top)
    ZStack(alignment: .top) {
      if model.character != nil {
        Ellipse()
          .fill(.black.opacity(0.3))
          .frame(width: scene.characterSize * 0.567, height: scene.characterSize * 0.067)
          .offset(y: scene.floor - scene.characterSize * 0.034)
      }

      SessionCharacterStage(
        characterAsset: model.character,
        restStartedAt: model.restStartedAt,
        restTimerActive: model.restTimerActive,
        restPose: model.restPose,
        hp: model.hp,
        height: Self.artSize,
        showsHPBar: false,
        characterDrop: 0,
        matchesAssetAspect: true
      )
      .scaleEffect(scene.characterSize / Self.artSize, anchor: .top)
      .offset(y: scene.characterTop)
      // Taller than the small window, where it would push the stats out below.
      .frame(height: 0, alignment: .top)

      // Only a shade, so the drawing goes on behind the stats.
      LinearGradient(
        stops: [
          .init(color: .black.opacity(0), location: 0),
          .init(color: .black.opacity(0.3), location: 0.22),
          .init(color: .black.opacity(0.68), location: 0.48),
          .init(color: .black.opacity(0.86), location: 1)
        ],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: scene.shade)
      .frame(maxHeight: .infinity, alignment: .bottom)
      .allowsHitTesting(false)

      HStack(alignment: .bottom) {
        SessionHPBar(progress: model.hp, barHeight: scene.barHeight)
        Spacer(minLength: 0)
        if let zone {
          BensoletaZoneBar(zone: zone, height: scene.barHeight)
        }
      }
      // Keeps the white HP and zone labels readable over light scenes.
      .shadow(color: .black, radius: 0.8)
      .shadow(color: .black.opacity(0.8), radius: 0.8)
      .padding(.horizontal, 14)
      .padding(.bottom, scene.statsHeight + 10)
      .frame(maxHeight: .infinity, alignment: .bottom)
      .opacity(scene.barsOpacity)

      if model.character != nil {
        // Beside the head, held by the tip of the tail at the mouth.
        Color.clear
          .frame(width: 1, height: 1)
          .overlay(alignment: .bottomLeading) {
            CharacterSpeechBalloon(
              line: spokenLine ?? line,
              isOut: isSpeaking,
              tail: .side,
              tailLength: 18,
              textWidth: metrics.width / 2 - 94
            )
            .alignmentGuide(.leading) { $0.width * SpeechBalloonTail.side.spot }
            .accessibilityHidden(!isSpeaking)
          }
          .position(
            x: metrics.width / 2 + scene.characterSize * 0.13,
            y: scene.characterTop + scene.characterSize * 0.22
          )
          .opacity(scene.barsOpacity)
          .allowsHitTesting(false)
      }

      stats(scene.numberSize)
        .frame(height: scene.statsHeight)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
    .frame(width: metrics.width, height: top, alignment: .top)
    // Wider than the screen, so it goes behind instead of setting the width.
    .background(alignment: .top) {
      Image(decorative: model.scene)
        .resizable()
        .frame(width: scene.sceneWidth, height: scene.sceneHeight)
        .scaleEffect(isLifting ? 1.07 : 1, anchor: UnitPoint(x: 0.5, y: 0.82))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: isLifting)
        .offset(y: scene.sceneTop)
    }
    .background(.black)
    .task(id: SpeechCue(line: line, restStartedAt: model.restStartedAt)) {
      // The first line waits for the screen to be there. The others wait for what the tap
      // changed on the rest of the screen, or that quick animation replaces the balloon's.
      try? await Task.sleep(for: .seconds(spokenLine == nil ? 0.5 : 0.15))
      guard !Task.isCancelled else { return }
      guard CharacterSpeechLine.isLogSetLine(line) else {
        spokenLine = line
        isSpeaking = true
        return
      }
      // A cheer goes with the lift. Once he sits down to rest, he has nothing to say.
      guard let remaining = CharacterArt.sessionRestPoseRemaining(since: model.restStartedAt) else {
        isSpeaking = false
        return
      }
      spokenLine = line
      isSpeaking = true
      try? await Task.sleep(for: .seconds(remaining))
      guard !Task.isCancelled else { return }
      isSpeaking = false
    }
    .task(id: model.restStartedAt) {
      guard let remaining = CharacterArt.sessionRestPoseRemaining(since: model.restStartedAt) else {
        isLifting = false
        return
      }
      isLifting = true
      try? await Task.sleep(for: .seconds(remaining))
      isLifting = false
    }
  }
}

/// Mirrors the HP bar: zone 5 on top, the current zone lit and larger.
private struct BensoletaZoneBar: View {
  var zone: BensoletaZone
  var height: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let inset = FocusedWorkoutChrome.hpBarInset
  private let gap: CGFloat = 2

  private var unit: CGFloat {
    let share = zone.current == nil ? 5 : 6.4
    return max(0, (height - inset * 2 - gap * 4) / share)
  }

  private func segmentHeight(_ item: HeartRateZone) -> CGFloat {
    item == zone.current ? unit * 2.4 : unit
  }

  var body: some View {
    VStack(spacing: 6) {
      VStack(spacing: gap) {
        ForEach(HeartRateZone.allCases.reversed()) { item in
          RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(item.restColor.opacity(item == zone.current ? 1 : 0.34))
            .frame(height: segmentHeight(item))
        }
      }
      .padding(inset)
      .frame(width: FocusedWorkoutChrome.hpBarWidth, height: height)
      .background(.black, in: .rect(cornerRadius: 5, style: .continuous))
      .overlay(alignment: .bottomTrailing) {
        if zone.marksLift {
          Text("LIFT")
            .qsFont(11, weight: .black)
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black, in: .rect(cornerRadius: 5, style: .continuous))
            // Left of the bar, level with the zone 1 segment.
            .padding(.trailing, FocusedWorkoutChrome.hpBarWidth + 3)
            .alignmentGuide(.bottom) { $0[VerticalAlignment.center] + inset + segmentHeight(.one) / 2 }
        }
      }

      Text(zone.current?.shortLabel ?? "Z–")
        .qsFont(11, weight: .black)
        .tracking(0.8)
        .foregroundStyle(.white)
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: zone)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Heart rate zone")
    .accessibilityValue(zone.current?.title ?? "Waiting for your Watch")
  }
}

// MARK: - Exercise in focus

/// Brings one line in when the exercise changes.
private struct BensoletaEntrance: ViewModifier {
  var line: Int
  @State private var isIn: Bool

  init(line: Int, animates: Bool) {
    self.line = line
    _isIn = State(initialValue: !animates)
  }

  func body(content: Content) -> some View {
    content
      .offset(y: isIn ? 0 : 14)
      .opacity(isIn ? 1 : 0)
      .onAppear {
        guard !isIn else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86).delay(0.032 * Double(min(line, 9)))) { isIn = true }
      }
  }
}

/// The name of the exercise and what can be done with it. Stays put over the sets.
private struct BensoletaTitle: View {
  var exercise: BensoletaExercise
  var actions: BensoletaActions

  @State private var isRenaming = false
  @State private var isWritingNote = false
  @State private var confirmsDelete = false
  @State private var draft = ""

  var body: some View {
    HStack(spacing: 10) {
      BensoletaStyle.text(
        exercise.name.uppercased(),
        font: .system(size: 40, weight: .black).width(.compressed),
        digits: .system(size: 38, weight: .black, design: .rounded)
      )
      .lineLimit(2)
      .minimumScaleFactor(0.4)
      .multilineTextAlignment(.leading)
      .foregroundStyle(.white)
      .padding(.top, 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .accessibilityLabel(exercise.name)
      .accessibilityAddTraits(.isHeader)

      menu.padding(.top, 6)
    }
    .padding(.leading, 16)
    .padding(.trailing, 14)
    .alert("Rename exercise", isPresented: $isRenaming) {
      TextField("Exercise name", text: $draft)
      Button("Cancel", role: .cancel) {}
      Button("Save") { actions.rename(draft) }
    }
    .alert("Workout note", isPresented: $isWritingNote) {
      TextField("Knees out, slow on the way down", text: $draft)
      Button("Cancel", role: .cancel) {}
      Button("Save") { actions.saveNote(draft) }
    } message: {
      Text("Stays with \(exercise.name).")
    }
    .alert("Delete \(exercise.name)?", isPresented: $confirmsDelete) {
      Button("Delete", role: .destructive) { actions.deleteExercise?() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("It leaves this routine too. Sets you already logged stay in this workout.")
    }
  }

  private var menu: some View {
    Menu {
      Section {
        Button {
          draft = exercise.note ?? ""
          isWritingNote = true
        } label: {
          Text("Workout note")
          if let note = exercise.note { Text(note) }
          Image(systemName: "note.text")
        }
        Button("Rename", systemImage: "pencil") {
          draft = exercise.name
          isRenaming = true
        }
        Button("Undo", systemImage: "arrow.uturn.backward") { actions.undoLast?() }
          .disabled(actions.undoLast == nil)
      }
      Section {
        Button("Delete exercise", systemImage: "trash", role: .destructive) { confirmsDelete = true }
          .disabled(actions.deleteExercise == nil)
      }
    } label: {
      Label("Exercise options", systemImage: "ellipsis")
        .labelStyle(.iconOnly)
        .font(.headline.bold())
        .foregroundStyle(.white)
        .frame(width: 44, height: 44)
        .contentShape(.circle)
        .glassEffect(.regular.tint(.white.opacity(0.12)).interactive(), in: .circle)
    }
    .menuOrder(.fixed)
  }
}

// MARK: - Sets

private struct BensoletaSetList: View {
  var exercise: BensoletaExercise
  var animatesIn: Bool
  @Binding var openSet: BensoletaSet.ID?
  var onAdd: (BensoletaSet.ID) -> Void
  var actions: BensoletaActions

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var sets: [BensoletaSet] { exercise.sets }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        if let superset = exercise.supersetText {
          BensoletaStyle.text(
            superset,
            font: .footnote.weight(.semibold),
            digits: .system(.footnote, design: .rounded, weight: .bold)
          )
          .foregroundStyle(BensoletaStyle.secondary)
        }
        if let note = exercise.note {
          BensoletaStyle.text(note, font: .subheadline, digits: .system(.subheadline, design: .rounded))
            .foregroundStyle(Color(white: 0.79))
            .accessibilityLabel("Workout note: \(note)")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .padding(.bottom, exercise.supersetText == nil && exercise.note == nil ? 0 : 12)
      .modifier(BensoletaEntrance(line: 0, animates: animatesIn))

      header
        .modifier(BensoletaEntrance(line: 0, animates: animatesIn))
      ForEach(sets) { set in
        BensoletaSetRow(
          item: set,
          exerciseName: exercise.name,
          isOpen: openSet == set.id,
          onToggle: { toggle(set.id) },
          actions: actions
        )
        .id(set.id)
        .modifier(BensoletaEntrance(
          line: 1 + (sets.firstIndex { $0.id == set.id } ?? 0),
          animates: animatesIn
        ))
      }
    }
  }

  private var header: some View {
    HStack(spacing: 8) {
      Button(action: actions.addWarmup) {
        Label {
          Text("Warmup")
        } icon: {
          Image(systemName: "flame.fill").foregroundStyle(BensoletaStyle.warmup)
        }
      }
      .accessibilityLabel("Add a warmup set")

      Button("Set", systemImage: "plus") {
        let added = sets.count { !$0.isWarmup }
        actions.addSet()
        onAdd(.working(added))
      }
      .accessibilityLabel("Add a set")
    }
    .buttonStyle(BensoletaPillStyle())
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 14)
    .padding(.bottom, 10)
  }

  private func toggle(_ id: BensoletaSet.ID) {
    withAnimation(reduceMotion ? nil : BensoletaStyle.spring) {
      openSet = openSet == id ? nil : id
    }
  }
}

/// Small glass capsule whose touch area is still 44 pt tall.
private struct BensoletaPillStyle: ButtonStyle {
  private struct Icon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
      HStack(spacing: 5) {
        configuration.icon
        configuration.title
      }
    }
  }

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .labelStyle(Icon())
      .font(.subheadline.weight(.bold))
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .padding(.horizontal, 11)
      .frame(minHeight: 32)
      .glassEffect(.regular.tint(.white.opacity(0.12)).interactive(), in: .capsule)
      .frame(minHeight: 44)
      .contentShape(.rect)
  }
}

/// Each number is its own target: a tap opens it in the drum. The arrow has the rest.
struct BensoletaSetRow: View {
  let item: BensoletaSet
  /// Tells how far apart its weights are.
  let exerciseName: String
  var isOpen: Bool
  /// Only reps and weight, and only by dragging. For the onboarding.
  var isShort = false
  var onToggle: () -> Void
  var actions: BensoletaActions

  @Environment(BensoletaDial.self) private var dial
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }
  private var unit: String { system == .metric ? "kg" : "lb" }
  private var isNext: Bool { item.phase == .next }
  private var isDialing: Bool { dial.open?.set == item.id }
  /// Another number is open, so a tap here only closes that one.
  private var isAway: Bool { dial.open != nil && !isDialing }
  /// The keyboard over the weight needs some room.
  private var openHeight: CGFloat { isShort ? 128 : 170 }
  private var hasOptions: Bool { item.canCopyDown || item.phase == .done || item.canRemove }
  private var ink: Color { item.phase == .done ? Color(white: 0.73) : .white }

  var body: some View {
    VStack(spacing: 0) {
      Rectangle()
        .fill(BensoletaStyle.divider)
        .frame(height: 1)
      summary
      if isOpen {
        editor
          .transition(.opacity)
      }
    }
    .background(isNext ? BensoletaStyle.activeFill : .clear)
    .overlay(alignment: .leading) {
      if isNext {
        Rectangle()
          .fill(BensoletaStyle.mint)
          .frame(width: 5)
      }
    }
  }

  private var summary: some View {
    HStack(spacing: 4) {
      BensoletaSetTile(item: item)
        .padding(.trailing, 2)
      number(reps, width: isShort ? nil : 86)
      number(weight, width: nil)
      if !isShort {
        number(rest, width: 78)
        more
      }
    }
    .foregroundStyle(ink)
    .padding(.leading, 14)
    .padding(.trailing, isShort ? 14 : 0)
    .frame(height: isDialing ? openHeight + 16 : 56)
    .opacity(isAway ? 0.45 : 1)
  }

  private var more: some View {
    Button(action: onToggle) {
      Image(systemName: "chevron.down")
        .font(.caption.weight(.bold))
        .foregroundStyle(BensoletaStyle.secondary)
        .rotationEffect(.degrees(isOpen ? 180 : 0))
        .frame(width: 44, height: 56)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(item.title)\(item.phase == .done ? ", done" : ""), more")
    .accessibilityHint(isOpen ? "Closes the options" : "Copy, undo or remove")
    .opacity(hasOptions ? 1 : 0)
    .disabled(!hasOptions)
  }

  // MARK: Numbers

  private var reps: BensoletaDialSource {
    BensoletaDialSource(
      number: .reps(item.id),
      name: "Reps, \(item.title)",
      unit: "reps",
      step: 1,
      range: 1...999,
      value: { Double(item.target.reps) },
      text: { "\(Int($0))" },
      write: { value in change { $0.reps = Int(value) } }
    )
  }

  private var weight: BensoletaDialSource {
    BensoletaDialSource(
      number: .weight(item.id),
      name: "Weight, \(item.title)",
      unit: unit,
      step: WeightFormatting.step(system: system, exercise: exerciseName),
      isWeight: true,
      canType: !isShort,
      range: 0...999,
      value: { WeightFormatting.displayValue(kg: item.target.weightKg, system: system) },
      text: BensoletaStyle.weight,
      write: { value in change { $0.weightKg = WeightFormatting.kgValue(display: value, system: system) } }
    )
  }

  private var rest: BensoletaDialSource {
    BensoletaDialSource(
      number: .rest(item.id),
      name: "Rest, \(item.title)",
      unit: "s",
      step: 15,
      range: 0...600,
      value: { Double(item.target.restSeconds) },
      text: { "\(Int($0))" },
      write: { value in change { $0.restSeconds = Int(value) } }
    )
  }

  private func number(_ source: BensoletaDialSource, width: CGFloat?) -> some View {
    let isOpen = dial.open == source.number
    return Group {
      if isOpen {
        // The overlay has the taps and the drags.
        BensoletaWheel(
          dial: dial,
          source: source,
          caption: source.number == .rest(item.id) ? "rest (s)" : source.unit,
          hasTop: !isShort
        )
        .frame(height: openHeight)
        .background(BensoletaStyle.openFill, in: .rect(cornerRadius: 14, style: .continuous))
      } else {
        Button { dial.tap(source) } label: {
          label(source)
            .background(isNext || isDialing ? BensoletaStyle.wellFill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
    }
    .frame(width: width)
    .dialNumber(source, isTyping: isOpen && dial.isTyping)
  }

  private func label(_ source: BensoletaDialSource) -> some View {
    let value = source.value()
    let isNoRest = source.number == .rest(item.id) && value == 0
    let isHinted = isNext && source.number == .weight(item.id)
    return HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text(isNoRest ? "–" : source.text(value))
        .qsNumberFont(isNext ? 23 : 20, weight: .heavy)
        .monospacedDigit()
        .contentTransition(.numericText())
        .numberHintRoll(
          Text(source.text(source.moved(value, by: 1)))
            .font(.system(size: 23, weight: .heavy, design: .rounded))
            .foregroundStyle(BensoletaStyle.turning),
          travel: 27,
          alignment: .leading,
          isOn: isHinted
        )
      if !isNoRest {
        Text(source.unit)
          .qsNumberFont(13, weight: .heavy)
          .foregroundStyle(BensoletaStyle.secondary)
          // Out of the way of the number that peeks in, which can be longer.
          .opacity(isHinted ? max(0, 1 - NumberHint.shared.roll * 5) : 1)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .padding(.horizontal, 7)
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: isDialing ? openHeight : 40)
    .clipShape(.rect(cornerRadius: 12, style: .continuous))
  }

  // MARK: Options

  private var editor: some View {
    HStack(spacing: 16) {
      if item.canCopyDown {
        Button("Copy to next sets") { actions.copyDown(item.id) }
          .tint(BensoletaStyle.mint)
      }
      if item.phase == .done {
        Button("Undo this set", role: .destructive) { actions.undoSet(item.id) }
      }
      if item.canRemove {
        Button("Remove", role: .destructive) { actions.remove(item.id) }
      }
    }
    .buttonStyle(BensoletaTextButtonStyle())
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 12)
    .padding(.bottom, 6)
  }

  /// Always sent, also when it is back to the number it opened with.
  private func change(_ update: (inout SetTarget) -> Void) {
    var target = item.target
    update(&target)
    actions.edit(item.id, target)
  }
}

/// The set square: mint once done or next, dark with a white outline while it waits.
struct BensoletaSetTile: View {
  var item: BensoletaSet

  @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

  private var accent: Color { item.isWarmup ? BensoletaStyle.warmup : BensoletaStyle.mint }
  private var isLit: Bool { item.phase != .later }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
    glyph
      .font(.system(size: size * 0.44, weight: .black, design: .rounded))
      .foregroundStyle(isLit ? .black : item.isWarmup ? accent : .white)
      .frame(width: size, height: size)
      .background(isLit ? accent : BensoletaStyle.tileFill, in: shape)
      .overlay { shape.strokeBorder(.white, lineWidth: 2.5) }
      .background { shape.fill(BensoletaStyle.tileLip).offset(y: 4) }
      .offset(y: -2)
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private var glyph: some View {
    if item.phase == .done {
      Image(systemName: "checkmark")
    } else if case let .working(index) = item.id {
      Text("\(index + 1)")
    } else {
      Image(systemName: "flame.fill")
    }
  }
}

private struct BensoletaRowPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(.white.opacity(configuration.isPressed ? 0.08 : 0))
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// Plain text action with a full 44 pt touch area.
private struct BensoletaTextButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .padding(.horizontal, 6)
      .frame(minHeight: 44)
      .contentShape(.rect)
      .opacity(configuration.isPressed ? 0.5 : 1)
  }
}

// MARK: - Exercise row

private struct BensoletaExerciseRow: View {
  var exercise: BensoletaExercise

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          BensoletaStyle.text(
            exercise.name,
            font: .system(.body, weight: .semibold),
            digits: .system(.body, design: .rounded, weight: .semibold)
          )
          .multilineTextAlignment(.leading)
          .lineLimit(2)
          if exercise.isSuperset {
            Image(systemName: "link")
              .font(.caption.weight(.bold))
              .foregroundStyle(BensoletaStyle.secondary)
          }
        }
        .foregroundStyle(exercise.isComplete ? Color(white: 0.73) : .white)

        Text(exercise.detail)
        .font(.system(.subheadline, design: .rounded))
        .foregroundStyle(BensoletaStyle.secondary)
        .lineLimit(1)
      }
      Spacer(minLength: 0)
      pips
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .frame(minHeight: 66)
    .overlay(alignment: .top) { BensoletaStyle.divider.frame(height: 1) }
    .contentShape(.rect)
  }

  @ViewBuilder
  private var pips: some View {
    if exercise.totalSets > 6 {
      Text("\(exercise.completedSets)/\(exercise.totalSets)")
        .qsNumberFont(15, weight: .heavy)
        .foregroundStyle(exercise.completedSets > 0 ? BensoletaStyle.mint : BensoletaStyle.secondary)
    } else {
      HStack(spacing: 4) {
        ForEach(0..<max(0, exercise.totalSets), id: \.self) { index in
          let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
          if index < exercise.completedSets {
            shape.fill(BensoletaStyle.mint).frame(width: 12, height: 12)
          } else {
            shape.fill(Color(white: 0.3)).frame(width: 12, height: 12)
          }
        }
      }
    }
  }
}

// MARK: - Main button

/// Log Set, Log Warmup and Next exercise, plus Start, Save and Add on the routine screens.
/// In a workout the rest takes the same spot with `BensoletaRestButton` and
/// `WorkoutInlineRecovery`.
struct BensoletaMainButton: View {
  var title: String
  var systemImage: String?
  var detail: String?
  var tint = FocusedWorkoutChrome.liftGreen
  var ink = Color.black
  var action: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 18

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        let name = BensoletaStyle.text(
          title,
          font: .system(size: titleSize, weight: .heavy),
          digits: .system(size: titleSize, weight: .heavy, design: .rounded)
        )
        if let systemImage {
          Label { name } icon: { Image(systemName: systemImage) }
            .qsFont(18, weight: .heavy)
        } else {
          name
        }
        if let detail {
          Text(detail)
            .qsNumberFont(16, weight: .heavy)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : BensoletaStyle.spring, value: detail)
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(ink)
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.capsule)
    .controlSize(.large)
    .tint(tint)
  }
}

/// The countdown in the place of Log Set. The caption skips it and the time is a number like
/// the others: tap it or drag it right away, since nothing scrolls under it.
struct BensoletaRestButton: View {
  var timer: RestTimerManager
  var caption: String
  var onSkip: () -> Void
  var onAdjust: (TimeInterval) -> Void

  @Environment(BensoletaDial.self) private var dial
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var isHeld = false

  private var countdown: BensoletaDialSource {
    BensoletaDialSource(
      number: .countdown,
      name: "Rest left",
      step: 5,
      range: 5...3600,
      value: { max(0, timer.timeRemaining.rounded(.up)) },
      isLive: true,
      text: { String(format: "%d:%02d", Int($0) / 60, Int($0) % 60) },
      write: onAdjust
    )
  }

  var body: some View {
    let finished = timer.isFinished
    HStack(spacing: 0) {
      Button(action: onSkip) {
        Label {
          Text(finished ? "Go lift" : WorkoutInlineExerciseAction.sentenceCase(caption))
        } icon: {
          Image(systemName: finished ? "checkmark" : "forward.fill")
        }
        .qsFont(15, weight: .bold)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .foregroundStyle(Color.brand)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(.white, in: .capsule)
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(finished ? "Go lift" : "Skip rest")

      Text(timer.formattedTime)
        .qsNumberFont(24, weight: .black)
        .monospacedDigit()
        .lineLimit(1)
        .contentTransition(.numericText(countsDown: true))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: timer.formattedTime)
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(tapOrTurn, isEnabled: timer.isActive)
        .dialNumber(countdown)
    }
    .padding(.leading, 6)
    .frame(maxHeight: .infinity)
    .background(Color.brand, in: .capsule)
    .onChange(of: timer.isActive) { _, active in
      if !active { closeCountdown() }
    }
    .onDisappear(perform: closeCountdown)
    .onChange(of: isHeld) { _, held in
      if !held, dial.open == .countdown { dial.release() }
    }
  }

  private func closeCountdown() {
    if dial.open == .countdown { dial.close() }
  }

  private var tapOrTurn: some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .global)
      .updating($isHeld) { _, held, _ in held = true }
      .onChanged { drag in
        if dial.open != .countdown {
          guard abs(drag.translation.height) >= BensoletaDial.slack else { return }
          dial.open(countdown)
        }
        dial.drag(up: -drag.translation.height)
      }
      .onEnded { drag in
        // A tap opens it, or closes whatever is open.
        if dial.open == .countdown, dial.release(speedUp: -drag.velocity.height) { return }
        if dial.open == nil { dial.open(countdown) } else { dial.close() }
      }
  }
}

// MARK: - Preview

#if DEBUG
/// The real screen with a made-up workout. Its buttons do nothing, except picking an exercise.
private struct BensoletaPreview: View {
  var hasWatch = true

  private static let ids = (0..<4).map { _ in UUID() }
  @State private var currentID = Self.ids[0]

  private var exercises: [BensoletaExercise] {
    let names = ["Squat", "Romanian Deadlift", "Incline Bench Press with Barbells", "Calf Raise"]
    return names.indices.map { index in
      let done = index == 0 ? 1 : 0
      return BensoletaExercise(
        id: Self.ids[index],
        name: names[index],
        completedSets: done,
        totalSets: 3,
        isComplete: false,
        isSuperset: false,
        detail: "10 × 40 kg",
        sets: (0..<3).map { set in
          BensoletaSet(
            id: .working(set),
            phase: set < done ? .done : set == done ? .next : .later,
            target: SetTarget(reps: 10, weightKg: 40, restSeconds: 90)
          )
        }
      )
    }
  }

  var body: some View {
    NavigationStack {
      BensoletaScreen(
        routineName: "Leg day",
        position: "\((Self.ids.firstIndex(of: currentID) ?? 0) + 1) of 4",
        stage: WorkoutStageLabModel(
          scene: CharacterArt.stageBackground,
          character: CharacterArt.home,
          restStartedAt: nil,
          restTimerActive: false,
          restPose: CharacterArt.rest,
          speechToken: 0,
          speechText: CharacterSpeechLine.start,
          hp: 0.4
        ),
        zone: hasWatch ? BensoletaZone(current: .three, marksLift: false) : nil,
        currentID: currentID,
        exercises: exercises,
        actions: { _ in
          BensoletaActions(
            back: {},
            finish: {},
            select: { currentID = $0 },
            addSet: {},
            addWarmup: {},
            edit: { _, _ in },
            copyDown: { _ in },
            copyNumber: { _ in },
            undoSet: { _ in },
            remove: { _ in },
            rename: { _ in },
            saveNote: { _ in }
          )
        }
      ) { size in
        SessionLiveStats(
          startedAt: Date.now.addingTimeInterval(-627),
          bpm: hasWatch ? "128" : "—",
          kcal: hasWatch ? "86" : "—",
          hasWatch: hasWatch,
          numberSize: size
        )
      } mainAction: {
        BensoletaMainButton(title: "Log Set", systemImage: "play.fill", detail: "10 × 40 kg", action: {})
      }
    }
    .environmentObject(HealthKitManager())
    .preferredColorScheme(.dark)
  }
}

#Preview("Treino") {
  BensoletaPreview()
}

#Preview("Sem Watch") {
  BensoletaPreview(hasWatch: false)
}
#endif
