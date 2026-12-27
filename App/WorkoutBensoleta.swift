import SwiftUI
import UIKit

// BENSOLETA: the drawn scene fills the top of the screen and one exercise at a time
// slides over it, set by set, with the whole workout listed below.
//
// Everything here only draws and reports taps. `WorkoutSessionView` owns the session.

enum BensoletaStyle {
  static let cardFill = Color(red: 26 / 255, green: 26 / 255, blue: 29 / 255)
  static let activeFill = Color(red: 44 / 255, green: 44 / 255, blue: 49 / 255)
  static let wellFill = Color(red: 63 / 255, green: 63 / 255, blue: 68 / 255)
  static let tileFill = Color(red: 29 / 255, green: 30 / 255, blue: 34 / 255)
  static let tileLip = Color(red: 185 / 255, green: 185 / 255, blue: 189 / 255)
  static let divider = Color(red: 46 / 255, green: 46 / 255, blue: 50 / 255)
  static let secondary = Color(red: 174 / 255, green: 174 / 255, blue: 182 / 255)
  static let warmup = Color(red: 250 / 255, green: 226 / 255, blue: 76 / 255)
  static let mint = FocusedWorkoutChrome.sessionMint
  static let cardRadius: CGFloat = 26
  static let plateHeight: CGFloat = 62
  static let spring = Animation.spring(response: 0.36, dampingFraction: 0.86)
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

/// One row of the workout list under the sets.
struct BensoletaExercise: Identifiable, Equatable {
  let id: UUID
  var name: String
  var completedSets: Int
  var totalSets: Int
  var isCurrent: Bool
  var isComplete: Bool
  var isSuperset: Bool
  /// Where the current exercise stands, as in "Set 2 of 3".
  var progress: String?
  var detail: String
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

struct BensoletaScreen<Stats: View, MainAction: View>: View {
  var routineName: String
  var position: String
  var stage: WorkoutStageLabModel
  /// Nil without a Watch: there is no heart rate to show.
  var zone: BensoletaZone?
  var exercise: ExerciseTemplate
  var supersetText: String?
  var sets: [BensoletaSet]
  var exercises: [BensoletaExercise]
  var actions: BensoletaActions
  @ViewBuilder var stats: Stats
  @ViewBuilder var mainAction: MainAction

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var statsHeight: CGFloat = 36
  @State private var openSet: BensoletaSet.ID?
  /// Black behind the top bars, 0...1. Comes in as the sheet slides under them.
  @State private var veil: CGFloat = 0

  private enum Anchor: Hashable {
    case top, exercises
  }

  private static var space: String { "bensoleta" }

  var body: some View {
    GeometryReader { geo in
      let metrics = BensoletaMetrics(
        width: geo.size.width,
        height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom,
        topInset: geo.safeAreaInsets.top,
        statsHeight: statsHeight
      )
      ScrollViewReader { scroll in
        ScrollView {
          page(metrics: metrics, scroll: scroll)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        // The system effect would blur the drawing at the top as soon as the page moves.
        // The veil above and the fade below take its place.
        .scrollEdgeEffectHidden(true, for: .vertical)
        .onScrollGeometryChange(for: CGFloat.self) { scroll in
          metrics.veil(scrolled: scroll.contentOffset.y + scroll.contentInsets.top)
        } action: { _, value in
          veil = value
        }
        .safeAreaBar(edge: .top, spacing: 0) {
          stats
            // The row brings 24 pt of its own. On a small iPhone that cuts the BPM.
            .padding(.horizontal, -12)
            .padding(.vertical, 5)
            .background(.black, in: .capsule)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 6)
            .background {
              LinearGradient(
                stops: [.init(color: .black, location: 0.85), .init(color: .black.opacity(0), location: 1)],
                startPoint: .top,
                endPoint: .bottom
              )
              .padding(.bottom, -14)
              .ignoresSafeArea(edges: .top)
              .opacity(veil)
              .allowsHitTesting(false)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { statsHeight = $0 }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
          mainAction
            .padding(.horizontal, 16)
            .padding(.top, 24)
            .padding(.bottom, 4)
            .background {
              LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
            // The keyboard covers the button instead of pushing it over the set being typed.
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onChange(of: exercise.id) {
          openSet = nil
          scrollTo(.top, scroll)
        }
        .onChange(of: sets.count { $0.phase == .done }) { before, after in
          // Back up to see the lift after logging with the page scrolled.
          if after > before { scrollTo(.top, scroll) }
        }
        .onChange(of: openSet) { _, open in
          guard let open else { return }
          Task { @MainActor in
            // The steppers need a layout pass before they can be brought into view.
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { scroll.scrollTo(open) }
          }
        }
        .toolbar { toolbar(scroll) }
      }
      .coordinateSpace(.named(Self.space))
    }
    .background(Color.black.ignoresSafeArea())
    .navigationBarTitleDisplayMode(.inline)
    // Three numbers share a row. Past this size they no longer fit side by side.
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
    .onChange(of: sets.map(\.phase)) { openSet = nil }
  }

  private func scrollTo(_ anchor: Anchor, _ scroll: ScrollViewProxy) {
    withAnimation(reduceMotion ? nil : FocusedWorkoutChrome.pagerSpring) {
      scroll.scrollTo(anchor, anchor: .top)
    }
  }

  @ToolbarContentBuilder
  private func toolbar(_ scroll: ScrollViewProxy) -> some ToolbarContent {
    if let back = actions.back {
      ToolbarItem(placement: .topBarLeading) {
        Button("Back", systemImage: "chevron.backward", action: back)
      }
    }
    ToolbarItem(placement: .principal) {
      Button {
        scrollTo(.exercises, scroll)
      } label: {
        HStack(spacing: 6) {
          Text("\(routineName) · \(position)")
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          Image(systemName: "chevron.down")
            .font(.caption.weight(.bold))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.capsule)
      .accessibilityLabel("\(routineName), \(position)")
      .accessibilityHint("Shows all exercises")
    }
    if let finish = actions.finish {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Finish", role: .destructive, action: finish)
          .buttonStyle(.glassProminent)
          .tint(.red)
      }
    }
  }

  private func page(metrics: BensoletaMetrics, scroll: ScrollViewProxy) -> some View {
    VStack(spacing: 0) {
      Color.clear
        .frame(height: metrics.plateOffset)
        .id(Anchor.top)

      BensoletaTitlePlate(exercise: exercise, actions: actions)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)

      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 10) {
          if let supersetText {
            Label(supersetText, systemImage: "link")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(.white)
              .padding(.leading, 4)
          }
          BensoletaSetCard(sets: sets, openSet: $openSet, actions: actions)
        }

        BensoletaExerciseList(exercises: exercises) { id in
          if id == exercise.id {
            scrollTo(.top, scroll)
          } else {
            actions.select(id)
          }
        }
        .padding(.top, 10)
        // Tall enough for the list to reach the top of the screen.
        .frame(minHeight: metrics.listMinHeight, alignment: .top)
        .id(Anchor.exercises)
      }
      .padding(.horizontal, 16)
      .padding(.top, 14)
      .padding(.bottom, 16)
      .background(alignment: .top) {
        UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
          .fill(.black)
          // Past the end of the page, so pulling up never uncovers the scene.
          .padding(.bottom, -600)
      }
    }
    .background(alignment: .top) {
      let restingY = metrics.statsHeight
      let topInset = metrics.topInset
      BensoletaStage(model: stage, zone: zone, metrics: metrics)
        // The scene stays put and the sheet slides over it. Pulling down stretches it.
        .visualEffect { content, proxy in
          let y = proxy.frame(in: .named("bensoleta")).minY
          let pull = max(0, y - restingY)
          return content
            .scaleEffect(1 + pull / max(1, proxy.size.height), anchor: .top)
            .offset(y: -topInset - y)
        }
    }
  }
}

/// Where things sit, scaled from a 390 × 844 screen.
struct BensoletaMetrics: Equatable {
  var width: CGFloat
  /// The whole screen, safe areas included.
  var height: CGFloat
  /// Status bar and navigation bar.
  var topInset: CGFloat
  var statsHeight: CGFloat

  var scale: CGFloat { min(1.15, max(0.7, height / 844)) }
  /// Distance from the top of the screen to the title plate, where the feet are.
  var plateTop: CGFloat { (438 * scale).rounded() }
  /// Same, from under the bars, where the page starts.
  var plateOffset: CGFloat { max(0, plateTop - topInset - statsHeight) }
  var characterHeight: CGFloat { max(96, 0.8 * min(300 * scale, plateTop - topInset - statsHeight + 6)) }
  /// The art leaves 23 pt of every 300 under the feet, so this puts them on the floor.
  var characterTop: CGFloat { floorY - characterHeight * (1 - 23 / 300) }
  var shadowSize: CGSize { CGSize(width: characterHeight * 0.567, height: characterHeight * 0.067) }
  var listMinHeight: CGFloat { max(0, height - topInset - statsHeight - 110) }

  /// The sheet starts to darken the bars 117 pt away and is done 70 pt later.
  func veil(scrolled: CGFloat) -> CGFloat {
    let gap = plateOffset + BensoletaStyle.plateHeight + 6 - scrolled
    let value = min(1, max(0, (117 - gap) / 70))
    return (value * 20).rounded() / 20
  }

  /// The drawn floor sits at 76% of the scenes. It lines up with the feet.
  var floorY: CGFloat { plateTop - 23 * scale }
  var sceneHeight: CGFloat {
    max(floorY / 0.763, width * 454 / 390 * 2159 / 1800, plateTop + 104)
  }
  var sceneWidth: CGFloat { sceneHeight * 1800 / 2159 }
  var sceneOffset: CGFloat { min(0, max(plateTop + 104 - sceneHeight, floorY - sceneHeight * 0.763)) }
}

// MARK: - Stage

private struct BensoletaStage: View {
  var model: WorkoutStageLabModel
  var zone: BensoletaZone?
  var metrics: BensoletaMetrics

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isLifting = false

  private var barHeight: CGFloat { 160 * min(1, metrics.scale) }
  private var barTop: CGFloat { metrics.plateTop - 220 * metrics.scale }

  var body: some View {
    ZStack(alignment: .top) {
      if model.character != nil {
        Ellipse()
          .fill(.black.opacity(0.3))
          .frame(width: metrics.shadowSize.width, height: metrics.shadowSize.height)
          .offset(y: metrics.floorY - metrics.shadowSize.height / 2)
      }

      SessionCharacterStage(
        characterAsset: model.character,
        restStartedAt: model.restStartedAt,
        restTimerActive: model.restTimerActive,
        restPose: model.restPose,
        hp: model.hp,
        height: metrics.characterHeight,
        showsHPBar: false,
        characterDrop: 0,
        matchesAssetAspect: true
      )
      .padding(.top, metrics.characterTop)

      HStack(alignment: .top) {
        SessionHPBar(progress: model.hp, barHeight: barHeight)
        Spacer(minLength: 0)
        if let zone {
          BensoletaZoneBar(zone: zone, height: barHeight)
        }
      }
      // Keeps the white HP and zone labels readable over light scenes.
      .shadow(color: .black, radius: 0.8)
      .shadow(color: .black.opacity(0.8), radius: 0.8)
      .padding(.horizontal, 14)
      .padding(.top, barTop)

      if model.character != nil {
        BensoletaSpeechBubble(text: model.speechText)
          .frame(width: 124)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .padding(.trailing, 14)
          .padding(.top, metrics.topInset + metrics.statsHeight + 4)
      }
    }
    .frame(width: metrics.width, height: metrics.sceneHeight + metrics.sceneOffset, alignment: .top)
    // Wider than the screen, so it goes behind instead of setting the width.
    .background(alignment: .top) {
      Image(decorative: model.scene)
        .resizable()
        .frame(width: metrics.sceneWidth, height: metrics.sceneHeight)
        .scaleEffect(isLifting ? 1.07 : 1, anchor: UnitPoint(x: 0.5, y: 0.82))
        .offset(y: metrics.sceneOffset)
    }
    .clipped()
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: isLifting)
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

private struct BensoletaSpeechBubble: View {
  var text: String

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Text(text.replacingOccurrences(of: "\n", with: " "))
      .qsFont(13, weight: .black)
      .multilineTextAlignment(.center)
      .lineLimit(3)
      .minimumScaleFactor(0.7)
      .foregroundStyle(.black)
      .frame(minWidth: 54)
      .padding(.horizontal, 13)
      .padding(.vertical, 9)
      .background(.white, in: .rect(cornerRadius: 20, style: .continuous))
      .background(alignment: .bottomLeading) {
        BensoletaSpeechTail()
          .fill(.white)
          .frame(width: 52, height: 22)
          .offset(x: -9, y: 19)
      }
      .rotationEffect(.degrees(3))
      .id(text)
      .transition(reduceMotion ? .opacity : .scale(scale: 0.2, anchor: .bottomLeading).combined(with: .opacity))
      .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.5), value: text)
      .allowsHitTesting(false)
      .accessibilityLabel(text.replacingOccurrences(of: "\n", with: " "))
  }
}

/// Curved tail aimed down at the character.
private struct BensoletaSpeechTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 32, y: 0))
    path.addCurve(to: CGPoint(x: 2, y: 16), control1: CGPoint(x: 28, y: 10), control2: CGPoint(x: 18, y: 15))
    path.addCurve(to: CGPoint(x: 49, y: 0), control1: CGPoint(x: 22, y: 23), control2: CGPoint(x: 44, y: 19))
    path.closeSubpath()
    return path.applying(CGAffineTransform(scaleX: rect.width / 52, y: rect.height / 22))
  }
}

// MARK: - Title plate

private struct BensoletaTitlePlate: View {
  var exercise: ExerciseTemplate
  var actions: BensoletaActions

  @State private var isRenaming = false
  @State private var isWritingNote = false
  @State private var confirmsDelete = false
  @State private var draft = ""

  var body: some View {
    HStack(spacing: 10) {
      Text(exercise.name)
        .font(.system(size: 40, weight: .black).width(.compressed))
        .textCase(.uppercase)
        .lineLimit(2)
        .minimumScaleFactor(0.4)
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)

      menu
    }
    .padding(.leading, 14)
    .padding(.trailing, 9)
    .frame(height: BensoletaStyle.plateHeight)
    .background {
      // Frosted light glass with black ink, whatever scene is behind it. Only the glass is
      // light: the menu and the alerts stay dark like the rest of the app.
      Color.clear
        .glassEffect(.regular.tint(.white.opacity(0.12)), in: .rect(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .light)
    }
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
        .foregroundStyle(.black)
        .frame(width: 44, height: 44)
        .contentShape(.circle)
        .glassEffect(.regular.interactive(), in: .circle)
        .environment(\.colorScheme, .light)
    }
    .menuOrder(.fixed)
  }
}

// MARK: - Sets

private struct BensoletaSetCard: View {
  var sets: [BensoletaSet]
  @Binding var openSet: BensoletaSet.ID?
  var actions: BensoletaActions

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var working: [BensoletaSet] { sets.filter { !$0.isWarmup } }

  var body: some View {
    VStack(spacing: 0) {
      header
      ForEach(sets) { set in
        BensoletaSetRow(
          item: set,
          isOpen: openSet == set.id,
          onToggle: { toggle(set.id) },
          actions: actions
        )
        .id(set.id)
      }
    }
    .background(BensoletaStyle.cardFill)
    .clipShape(.rect(cornerRadius: BensoletaStyle.cardRadius, style: .continuous))
  }

  private var header: some View {
    HStack(spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text("Sets")
          .qsFont(19, weight: .bold)
        Text("\(working.count { $0.phase == .done })/\(working.count)")
          .qsNumberFont(17, weight: .heavy)
          .foregroundStyle(BensoletaStyle.mint)
          .contentTransition(.numericText())
      }
      .lineLimit(1)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)

      Spacer(minLength: 0)

      Button(action: actions.addWarmup) {
        Label {
          Text("Warmup")
        } icon: {
          Image(systemName: "flame.fill").foregroundStyle(BensoletaStyle.warmup)
        }
      }
      .accessibilityLabel("Add a warmup set")

      Button("Set", systemImage: "plus") {
        let added = working.count
        actions.addSet()
        withAnimation(reduceMotion ? nil : BensoletaStyle.spring) { openSet = .working(added) }
      }
      .accessibilityLabel("Add a set")
    }
    .buttonStyle(BensoletaPillStyle())
    .foregroundStyle(.white)
    .padding(.leading, 16)
    .padding(.trailing, 10)
    .padding(.vertical, 3)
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

private struct BensoletaSetRow: View {
  let item: BensoletaSet
  var isOpen: Bool
  var onToggle: () -> Void
  var actions: BensoletaActions

  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  /// What is being typed, kept as is until the field loses focus.
  @State private var repsInput: String?
  @State private var weightInput: String?

  private var system: MeasurementSystem { MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric }
  private var unit: String { system == .metric ? "kg" : "lb" }
  private var isNext: Bool { item.phase == .next }
  private var ink: Color { item.phase == .done ? Color(white: 0.73) : .white }
  private var numberSize: CGFloat { isNext ? 24 : 20 }
  private var fieldSize: CGFloat { isNext ? 22 : 20 }
  private var weight: String { WeightFormatting.displayText(kg: item.target.weightKg, system: system) }
  private var rest: String { item.target.restSeconds == 0 ? "–" : "\(item.target.restSeconds)" }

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
    .onChange(of: isOpen) { _, open in
      guard !open else { return }
      endTyping()
    }
  }

  private var summary: some View {
    HStack(spacing: 10) {
      BensoletaSetTile(item: item)
        .allowsHitTesting(false)
      // Open, the stepper right below already says "Reps".
      metric(value: "\(item.target.reps)", label: isOpen ? nil : "reps", fieldWidth: 52) {
        NumberPadTextField(
          text: repsText,
          keyboard: .numberPad,
          fontSize: fieldSize,
          maximumFontSize: fieldSize * 1.1,
          minimumHeight: 44,
          onEditingChanged: { if !$0 { repsInput = nil } }
        )
        .accessibilityLabel("Reps, \(item.title)")
      }
      metric(value: weight, label: unit, fieldWidth: 68) {
        NumberPadTextField(
          text: weightText,
          keyboard: .decimalPad,
          fontSize: fieldSize,
          maximumFontSize: fieldSize * 1.1,
          minimumHeight: 44,
          onEditingChanged: { if !$0 { weightInput = nil } }
        )
        .accessibilityLabel("Weight in \(system.subtitle), \(item.title)")
      }
      restMetric
      Image(systemName: "chevron.down")
        .font(.caption.weight(.bold))
        .foregroundStyle(BensoletaStyle.secondary)
        .rotationEffect(.degrees(isOpen ? 180 : 0))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .foregroundStyle(ink)
    .padding(.leading, 14)
    .padding(.trailing, 16)
    .frame(minHeight: 56)
    .background {
      // Behind the numbers, so an open row still takes taps on its fields.
      Button(action: onToggle) {
        Color.clear.contentShape(.rect)
      }
      .buttonStyle(BensoletaRowPressStyle())
      .accessibilityLabel(spokenSummary)
      .accessibilityHint(isOpen ? "Closes the controls" : "Opens the controls for this set")
      .accessibilityAddTraits(isNext ? .isSelected : [])
    }
  }

  private var spokenSummary: String {
    let rest = item.target.restSeconds == 0 ? "no rest" : "\(item.target.restSeconds) seconds rest"
    let done = item.phase == .done ? ", done" : ""
    return "\(item.title), \(item.target.reps) reps, \(weight) \(system.subtitle), \(rest)\(done)"
  }

  /// A number that reads as text and turns into a native field once the row is open.
  private func metric<Field: View>(
    value: String,
    label: String?,
    fieldWidth: CGFloat,
    @ViewBuilder field: () -> Field
  ) -> some View {
    HStack(spacing: 5) {
      if isOpen {
        field()
          .frame(width: fieldWidth)
          .padding(.vertical, -4)
          .background(BensoletaStyle.wellFill, in: .rect(cornerRadius: 10, style: .continuous))
      } else {
        number(value)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      if let label { unitLabel(label) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var restMetric: some View {
    HStack(spacing: 5) {
      number(rest)
      if item.target.restSeconds > 0 { unitLabel("s") }
    }
    // Never more than "600 s", so the weight gets what is left.
    .frame(width: 64, alignment: .leading)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func number(_ value: String) -> some View {
    Text(value)
      .qsNumberFont(numberSize, weight: .heavy)
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      .contentTransition(.numericText())
  }

  private func unitLabel(_ text: String) -> some View {
    Text(text)
      .qsNumberFont(13, weight: .heavy)
      .foregroundStyle(BensoletaStyle.secondary)
      .lineLimit(1)
      .fixedSize()
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  // MARK: Editor

  private var editor: some View {
    VStack(spacing: 4) {
      HStack(spacing: 8) {
        stepper("Reps", value: "\(item.target.reps)", canDecrease: item.target.reps > 1) { way in
          change { $0.reps = min(999, max(1, $0.reps + way)) }
        }
        stepper("Weight", value: "\(weight) \(system.subtitle)", canDecrease: item.target.weightKg > 0) { way in
          change { target in
            let shown = WeightFormatting.displayValue(kg: target.weightKg, system: system)
              + Double(way) * WeightFormatting.step(system: system)
            target.weightKg = WeightFormatting.kgValue(display: min(999, max(0, shown)), system: system)
          }
        }
        // A warmup rests as long as the first set does.
        if !item.isWarmup {
          stepper("Rest", value: "\(item.target.restSeconds) seconds", canDecrease: item.target.restSeconds > 0) { way in
            change { $0.restSeconds = min(600, max(0, $0.restSeconds + way * 15)) }
          }
        }
      }

      HStack(spacing: 20) {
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
    }
    .padding(.leading, 16)
    .padding(.trailing, 12)
    .padding(.top, 2)
    .padding(.bottom, 6)
  }

  private func stepper(
    _ title: String,
    value: String,
    canDecrease: Bool,
    change: @escaping (Int) -> Void
  ) -> some View {
    VStack(spacing: 4) {
      Text(title)
        .font(.footnote)
        .foregroundStyle(Color(white: 0.79))
        .accessibilityHidden(true)
      Stepper(
        title,
        onIncrement: { change(1) },
        onDecrement: canDecrease ? { change(-1) } : nil
      )
      .labelsHidden()
      .accessibilityValue(value)
    }
    .frame(maxWidth: .infinity, minHeight: 60)
  }

  private func change(_ update: (inout SetTarget) -> Void) {
    endTyping()
    var target = item.target
    update(&target)
    actions.edit(item.id, target)
  }

  private func endTyping() {
    guard repsInput != nil || weightInput != nil else { return }
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    repsInput = nil
    weightInput = nil
  }

  private var repsText: Binding<String> {
    Binding(
      get: { repsInput ?? "\(item.target.reps)" },
      set: { raw in
        repsInput = raw
        guard let reps = Int(raw.filter(\.isNumber)), reps > 0 else { return }
        var target = item.target
        target.reps = min(999, reps)
        actions.edit(item.id, target)
      }
    )
  }

  private var weightText: Binding<String> {
    Binding(
      get: { weightInput ?? weight },
      set: { raw in
        weightInput = raw
        let typed = raw.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }
        guard let shown = Double(typed) else { return }
        var target = item.target
        target.weightKg = WeightFormatting.kgValue(display: min(999, max(0, shown)), system: system)
        actions.edit(item.id, target)
      }
    )
  }
}

/// The set square: mint once done or next, dark with a white outline while it waits.
private struct BensoletaSetTile: View {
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

// MARK: - Exercises

private struct BensoletaExerciseList: View {
  var exercises: [BensoletaExercise]
  var onSelect: (UUID) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Exercises")
        .qsFont(19, weight: .bold)
        .foregroundStyle(.white)
        .padding(.leading, 4)
        .accessibilityAddTraits(.isHeader)

      VStack(spacing: 0) {
        ForEach(exercises) { exercise in
          if exercise.id != exercises.first?.id {
            Rectangle()
              .fill(BensoletaStyle.divider)
              .frame(height: 1)
          }
          Button {
            onSelect(exercise.id)
          } label: {
            row(exercise)
          }
          .buttonStyle(BensoletaRowPressStyle())
          .accessibilityLabel(exercise.name)
          .accessibilityValue("\(exercise.completedSets) of \(exercise.totalSets) sets done")
          .accessibilityAddTraits(exercise.isCurrent ? .isSelected : [])
        }
      }
      .background(BensoletaStyle.cardFill)
      .clipShape(.rect(cornerRadius: BensoletaStyle.cardRadius, style: .continuous))
    }
  }

  private func row(_ exercise: BensoletaExercise) -> some View {
    let isFinished = exercise.isComplete && !exercise.isCurrent
    return HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(exercise.name)
            .qsFont(exercise.isCurrent ? 21 : 17, weight: exercise.isCurrent ? .heavy : .semibold)
            .multilineTextAlignment(.leading)
            .lineLimit(2)
          if exercise.isSuperset {
            Image(systemName: "link")
              .font(.caption.weight(.bold))
              .foregroundStyle(BensoletaStyle.secondary)
          }
        }
        .foregroundStyle(isFinished ? Color(white: 0.73) : .white)

        HStack(spacing: 4) {
          if let progress = exercise.progress {
            Text(progress)
              .fontWeight(.bold)
              .foregroundStyle(BensoletaStyle.mint)
            Text("·")
          }
          Text(exercise.detail)
        }
        .font(.subheadline)
        .foregroundStyle(BensoletaStyle.secondary)
        .lineLimit(1)
      }
      Spacer(minLength: 0)
      pips(exercise)
    }
    .padding(.leading, 20)
    .padding(.trailing, 16)
    .padding(.vertical, 10)
    .frame(minHeight: exercise.isCurrent ? 78 : 68)
    .background(exercise.isCurrent ? BensoletaStyle.activeFill : .clear)
    .overlay(alignment: .leading) {
      if exercise.isCurrent {
        Rectangle()
          .fill(BensoletaStyle.mint)
          .frame(width: 5)
      }
    }
    .contentShape(.rect)
  }

  @ViewBuilder
  private func pips(_ exercise: BensoletaExercise) -> some View {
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
          } else if exercise.isCurrent, index == exercise.completedSets {
            shape.strokeBorder(.white, lineWidth: 2).frame(width: 12, height: 12)
          } else {
            shape.fill(Color(white: 0.3)).frame(width: 12, height: 12)
          }
        }
      }
    }
  }
}

// MARK: - Main button

/// Log Set, Log Warmup and Next exercise. The rest takes the same spot with
/// `WorkoutInlineExerciseAction` and `WorkoutInlineRecovery`.
struct BensoletaMainButton: View {
  var title: String
  var systemImage: String
  var detail: String?
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Label(title, systemImage: systemImage)
          .qsFont(18, weight: .heavy)
        if let detail {
          Text(detail)
            .qsNumberFont(16, weight: .heavy)
            .monospacedDigit()
        }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .foregroundStyle(.black)
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.glassProminent)
    .buttonBorderShape(.capsule)
    .controlSize(.large)
    .tint(FocusedWorkoutChrome.liftGreen)
  }
}
