import SwiftUI

/// Top of Settings: the character's card on a stage, two numbers under it, then the lockers.
struct SettingsStage: View {
  /// Same side margin as the rows of the list below: the system's own, wider on bigger iPhones.
  fileprivate static var margin: CGFloat {
    let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
    return scene?.keyWindow?.rootViewController?.systemMinimumLayoutMargins.leading ?? 16
  }

  var name: String
  var catchphrase: String
  var monthlySetGoal: Int
  var onShowEvolution: () -> Void

  @Environment(WorkoutStore.self) private var store
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// Read so the stage redraws when a stage is earned or picked in Developer.
  @AppStorage(AppPreferenceKey.evolutionStage) private var savedStage = 0
  @AppStorage(AppPreferenceKey.debugEvolutionStage) private var debugStage: Int?
  /// Not observed here: it changes 40 times a second, and only the card follows it.
  @State private var motion = FreakPackMotion()
  @State private var cardPlace = CardPlace()
  @State private var showsCard = false
  @State private var cardIsTaken = false

  var body: some View {
    VStack(spacing: 0) {
      StageCard(
        title: title,
        line: line,
        art: CharacterArt.rest,
        isTaken: cardIsTaken,
        place: cardPlace,
        motion: motion,
        onTake: takeCard
      )

      tiles
        .padding(.horizontal, Self.margin)
        .padding(.bottom, 22)

      FreakPackLockers(name: displayName, onTakeCard: takeCard)
    }
    .fullScreenCover(isPresented: $showsCard) {
      CardInHand(
        title: title,
        stats: stats,
        stagePlace: { cardPlace.frame },
        motion: motion,
        onTaken: { cardIsTaken = true },
        onReturned: returnCard
      )
      .presentationBackground(.clear)
    }
  }

  // MARK: Card

  /// The cover has no slide of its own: the card does the moving.
  private func takeCard() {
    guard !showsCard else { return }
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) { showsCard = true }
  }

  private func returnCard() {
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      cardIsTaken = false
      showsCard = false
    }
  }

  private var stats: [FreakPackStat] {
    let sets = store.workingSets()
    let liters = store.countedSessions.reduce(0) { $0 + SweatEstimate.liters(for: $1) }
    return [
      .init(name: "Stage", value: stage.shortTitle),
      .init(name: "Sets ever", value: "\(sets.count)"),
      .init(name: "Leg sets", value: "\(sets.filter { MuscleGroup.of($0.exerciseName) == .legs }.count)"),
      .init(name: "Sweat", value: "\(String(format: "%.1f", liters)) L"),
    ]
  }

  // MARK: Tiles

  private var tiles: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))
    return layout {
      StageTile(
        title: "This month",
        value: "\(store.setsThisMonth)",
        unit: "/ \(monthlySetGoal)",
        fraction: Double(store.setsThisMonth) / Double(max(1, monthlySetGoal)),
        color: Color(red: 1, green: 0.576, blue: 0.188),
        note: monthNote
      )
      Button(action: onShowEvolution) {
        StageTile(
          title: "Evolution",
          value: stage.shortTitle,
          fraction: evolutionFraction,
          color: .stageYellow,
          note: evolutionNote,
          opensPage: true
        )
      }
      .buttonStyle(.plain)
    }
  }

  private var monthNote: String {
    let left = monthlySetGoal - store.setsThisMonth
    return left > 0 ? "\(left) to go" : "Goal done"
  }

  private var stage: EvolutionStage { .current }

  private var evolutionFraction: Double {
    guard let next = stage.next else { return 1 }
    return Double(store.lifetimeSets - stage.setsNeeded) / Double(next.setsNeeded - stage.setsNeeded)
  }

  private var evolutionNote: String {
    guard let next = stage.next else { return "Final form" }
    let left = max(0, next.setsNeeded - store.lifetimeSets)
    return "\(left) \(left == 1 ? "set" : "sets") to \(next.title)"
  }

  // MARK: Words

  private var title: String { trimmed(name, fallback: CharacterDefaults.name).uppercased() }
  private var line: String { trimmed(catchphrase, fallback: CharacterDefaults.catchphrase).uppercased() }

  /// "BENSINHO" reads as "Bensinho" outside the card.
  private var displayName: String {
    let raw = trimmed(name, fallback: CharacterDefaults.name)
    return raw == raw.uppercased() ? raw.lowercased().capitalized : raw
  }

  private func trimmed(_ text: String, fallback: String) -> String {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? fallback : text
  }
}

extension Color {
  static let stageYellow = Color(red: 251 / 255, green: 226 / 255, blue: 20 / 255)
}

/// Where the card is on screen. A class, so scrolling can update it without redrawing anything.
private final class CardPlace {
  var frame = CGRect.zero
}

// MARK: - Stage

private struct StageCard: View {
  var title: String
  var line: String
  var art: String
  var isTaken: Bool
  var place: CardPlace
  @ObservedObject var motion: FreakPackMotion
  var onTake: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let width: CGFloat = 160
  private static let height = width / FreakPackTiltedCard.aspect

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 40, paused: reduceMotion || isTaken)) { timeline in
      let time = timeline.date.timeIntervalSinceReferenceDate
      scene(light: reduceMotion ? .zero : motion.light(at: time), time: time)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .overlay(alignment: .top) {
      Button(action: onTake) {
        Color.clear
          .frame(width: Self.width, height: Self.height)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("See the \(title) card")
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }
      .padding(.top, 10)
    }
    .onAppear { if !reduceMotion { motion.start() } }
    .onDisappear { motion.stop() }
    .onChange(of: reduceMotion) { _, isOn in
      if isOn { motion.stop() } else { motion.start() }
    }
  }

  private func scene(light: CGPoint, time: TimeInterval) -> some View {
    FreakPackTiltedCard(title: title, art: art, light: light, time: time)
      .frame(width: Self.width, height: Self.height)
      .opacity(isTaken ? 0 : 1)
      .padding(.top, 10)
      .padding(.bottom, 18)
      // Capped, so the balloon stays by the card on wide screens.
      .frame(maxWidth: 402)
      .background(alignment: .top) { glow(light) }
      .overlay(alignment: .topTrailing) {
        StageBalloon(line: line)
          .rotationEffect(.degrees(3))
          .offset(x: light.x * 9, y: light.y * 7)
          // Sits on this line and grows upward.
          .frame(height: 52, alignment: .bottomTrailing)
          .padding(.trailing, 16)
      }
      .frame(maxWidth: .infinity)
  }

  private func glow(_ light: CGPoint) -> some View {
    Ellipse()
      .fill(AngularGradient(
        colors: [
          Color(red: 1, green: 0.608, blue: 0.902),
          Color(red: 1, green: 0.902, blue: 0.42),
          Color(red: 0.553, green: 1, blue: 0.824),
          Color(red: 0.486, green: 0.812, blue: 1),
          Color(red: 1, green: 0.608, blue: 0.902),
        ],
        center: .center,
        angle: .degrees(-70)
      ))
      .frame(width: 270, height: 228)
      .blur(radius: 44)
      .rotationEffect(.degrees(light.x * 50))
      .offset(x: light.x * 46, y: 8 + light.y * 26)
      .opacity(0.42)
  }
}

private struct StageBalloon: View {
  var line: String

  var body: some View {
    Text(line)
      .font(.system(size: 13, weight: .black))
      .foregroundStyle(.black)
      .multilineTextAlignment(.center)
      .lineLimit(3)
      .minimumScaleFactor(0.7)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .background {
        RoundedRectangle(cornerRadius: 19, style: .continuous)
          .fill(.white)
          .strokeBorder(.black, lineWidth: 2.5)
      }
      .overlay(alignment: .bottomLeading) {
        BalloonTail()
          .fill(.white)
          .stroke(.black, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
          .frame(width: 17, height: 16)
          .offset(x: 14, y: 16 - 2.6)
      }
      .frame(maxWidth: 116, alignment: .trailing)
  }
}

/// Curls left, toward the head. Open at the top, so it melts into the balloon.
private struct BalloonTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 0, y: -0.4))
    path.addCurve(to: CGPoint(x: -30, y: 13), control1: CGPoint(x: -4, y: 7), control2: CGPoint(x: -14, y: 12))
    path.addCurve(to: CGPoint(x: 17, y: -0.4), control1: CGPoint(x: -10, y: 20), control2: CGPoint(x: 12, y: 16))
    return path
  }
}

private struct StageTile: View {
  var title: String
  var value: String
  var unit: String?
  var fraction: Double
  var color: Color
  var note: String
  var opensPage = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(title)
          .font(.subheadline)
        Spacer(minLength: 4)
        if opensPage {
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .opacity(0.6)
        }
      }
      .foregroundStyle(.secondary)

      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(value)
          .font(.title2.bold())
          .foregroundStyle(.white)
        if let unit {
          Text(unit)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
        }
      }
      .monospacedDigit()

      Capsule()
        .fill(Color(white: 0.23))
        .frame(height: 6)
        .overlay(alignment: .leading) {
          GeometryReader { geo in
            Capsule()
              .fill(color)
              .frame(width: geo.size.width * min(1, max(0.02, fraction)))
          }
        }
        .padding(.top, 9)

      Text(note)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.top, 6)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .padding(.horizontal, 16)
    .padding(.top, 11)
    .padding(.bottom, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Lockers

/// One locker per freak. Only the main character has moved in so far.
private struct FreakPackLockers: View {
  var name: String
  var onTakeCard: () -> Void

  private static let empty = 1...3

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var rattling: Int?
  @State private var tipFor: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Freak Pack")
          .fontWeight(.semibold)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Text("1 of \(Self.empty.count + 1)")
      }
      .font(.body)
      .foregroundStyle(.secondary)
      .padding(.horizontal, SettingsStage.margin + 20)

      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 18) {
          Button(action: onTakeCard) {
            Locker(name: name, note: "Lifting", isLifting: true)
          }
          .accessibilityLabel("\(name), lifting now")
          .accessibilityHint("Shows the card")

          ForEach(Self.empty, id: \.self) { id in
            Button { knock(id) } label: {
              Locker(name: "???", note: "Coming soon", isRattling: rattling == id)
            }
            .accessibilityLabel("Locked, coming soon")
            .popover(isPresented: Binding(
              get: { tipFor == id },
              set: { if !$0, tipFor == id { tipFor = nil } }
            )) {
              tip
            }
          }
        }
        .buttonStyle(.plain)
        // The open door swings out to the left.
        .padding(.leading, SettingsStage.margin + 18)
        .padding(.trailing, SettingsStage.margin + 4)
        .padding(.top, 12)
        .padding(.bottom, 4)
      }
      .scrollIndicators(.hidden)
    }
  }

  private var tip: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("Coming soon")
        .font(.headline)
      Text("Somebody is in there. Nobody has seen it lift yet.")
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.8))
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(width: 224, alignment: .leading)
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
    .presentationCompactAdaptation(.popover)
  }

  /// The door jumps against its padlock, then the tip opens.
  private func knock(_ id: Int) {
    playImpact(.rigid, intensity: 0.85)
    tipFor = id
    guard !reduceMotion else { return }
    withAnimation(.easeOut(duration: 0.12)) {
      rattling = id
    } completion: {
      withAnimation(.spring(duration: 0.45, bounce: 0.5)) { rattling = nil }
    }
  }
}

private struct Locker: View {
  var name: String
  var note: String
  /// Open, with the light on. Otherwise shut and padlocked.
  var isLifting = false
  var isRattling = false

  private static let size = CGSize(width: 96, height: 186)

  var body: some View {
    VStack(spacing: 0) {
      box
        .padding(.bottom, 8)
      Text(name)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
      HStack(spacing: 4) {
        if isLifting {
          Image(systemName: "checkmark")
            .imageScale(.small)
            .fontWeight(.bold)
        }
        Text(note)
      }
      .font(.footnote)
      .foregroundStyle(isLifting ? Color.white : .secondary)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.6)
    .fixedSize(horizontal: false, vertical: true)
    // Labels may run a little wider than the locker.
    .frame(width: Self.size.width + 18)
    .padding(.horizontal, -9)
    .contentShape(.rect)
  }

  private var box: some View {
    ZStack {
      Rectangle()
        .fill(isLifting ? Color.stageYellow : Color(red: 0.663, green: 0.733, blue: 0.71))
        .padding(EdgeInsets(top: 7, leading: 8, bottom: 9, trailing: 8))

      if isLifting {
        CharacterHomeArt()
          .frame(width: 81, height: 138)
          .padding(.bottom, 4)
          .frame(maxHeight: .infinity, alignment: .bottom)
      } else {
        Image("FreakPackMonster")
          .resizable()
          .scaledToFit()
          .frame(width: 54, height: 74)
          .offset(x: -1)
      }

      Image("LockerShell")
        .resizable()

      Image("LockerDoor")
        .resizable()
        .rotation3DEffect(
          .degrees(isLifting ? -97 : isRattling ? -22 : 0),
          axis: (x: 0, y: 1, z: 0),
          anchor: UnitPoint(x: 3 / Self.size.width, y: 0.5),
          perspective: 0.2
        )

      if !isLifting {
        Image("LockerPadlock")
          .resizable()
          .scaledToFit()
          .frame(width: 28)
          .rotationEffect(.degrees(isRattling ? 24 : 0), anchor: UnitPoint(x: 0.5, y: 0.1))
          .padding(.top, 103)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
  }
}
