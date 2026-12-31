import SwiftUI

/// Top of Settings: the character's card on a stage, the panel with its numbers, then the lockers.
struct SettingsStage: View {
  /// Same side margin as the rows of the list below: the system's own, wider on bigger iPhones.
  fileprivate static var margin: CGFloat {
    let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
    return scene?.keyWindow?.rootViewController?.systemMinimumLayoutMargins.leading ?? 16
  }

  var name: String
  var catchphrase: String
  var onShowEvolution: () -> Void
  var onEdit: () -> Void

  @Environment(WorkoutStore.self) private var store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Read so the stage redraws when a stage is earned or picked in Developer.
  @AppStorage(AppPreferenceKey.evolutionStage) private var savedStage = 0
  @AppStorage(AppPreferenceKey.debugEvolutionStage) private var debugStage: Int?
  /// Not observed here: it changes 40 times a second, and only the card follows it.
  @State private var motion = FreakPackMotion()
  /// Half a turn per tap: the numbers are on the back.
  @State private var cardAngle = 0.0

  var body: some View {
    VStack(spacing: 0) {
      StageCard(
        title: title,
        line: line,
        stage: stage,
        art: CharacterArt.rest,
        stats: stats,
        angle: cardAngle,
        motion: motion,
        onTurn: turnCard
      )

      panel
        .padding(.horizontal, Self.margin)
        .padding(.bottom, 22)

      FreakPackLockers(name: displayName, onTurnCard: turnCard)
    }
  }

  // MARK: Card

  private func turnCard() {
    playImpact(.soft, intensity: 0.7)
    withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.2)) { cardAngle += 180 }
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

  // MARK: Panel

  private var panel: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 0) {
          Text(displayName)
            .font(.title2.bold())
            .foregroundStyle(.white)
          Text("Freak Pack, \(HoloPlate.number)")
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        Spacer(minLength: 0)
        Button("Edit", action: onEdit)
          .font(.body.weight(.semibold))
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .controlSize(.large)
          .accessibilityLabel("Edit character")
      }
      .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14))

      Divider()

      Button(action: onShowEvolution) {
        EvolutionRow(stage: stage.shortTitle, fraction: evolutionFraction, note: evolutionNote)
      }
      .buttonStyle(.plain)
    }
    // Otherwise the row squeezes it and the words shrink.
    .fixedSize(horizontal: false, vertical: true)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 26, style: .continuous))
  }

  private var stage: EvolutionStage { .current }

  private var evolutionFraction: Double {
    guard let next = stage.next else { return 1 }
    return Double(store.lifetimeWorkouts - stage.workoutsNeeded) / Double(next.workoutsNeeded - stage.workoutsNeeded)
  }

  private var evolutionNote: String {
    guard let next = stage.next else { return "Final form" }
    let left = max(0, next.workoutsNeeded - store.lifetimeWorkouts)
    return "\(left) \(left == 1 ? "workout" : "workouts") to \(next.title)"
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

// MARK: - Stage

private struct StageCard: View {
  var title: String
  var line: String
  var stage: EvolutionStage
  var art: String
  var stats: [FreakPackStat]
  var angle: Double
  @ObservedObject var motion: FreakPackMotion
  var onTurn: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let width: CGFloat = 206
  private static let height = width / HoloCard.aspect
  private static let top: CGFloat = 40
  private static let wallAbove: CGFloat = 130

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 40, paused: reduceMotion)) { timeline in
      let time = timeline.date.timeIntervalSinceReferenceDate
      scene(light: reduceMotion ? .zero : motion.light(at: time), time: time)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .overlay(alignment: .top) {
      Button(action: onTurn) {
        Color.clear
          .frame(width: Self.width, height: Self.height)
          .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(title) card")
      .accessibilityValue(stats.map { "\($0.name) \($0.value)" }.joined(separator: ", "))
      .accessibilityHint("Turns the card over")
      .padding(.top, Self.top)
    }
    .onAppear { if !reduceMotion { motion.start() } }
    .onDisappear { motion.stop() }
    .onChange(of: reduceMotion) { _, isOn in
      if isOn { motion.stop() } else { motion.start() }
    }
  }

  private func scene(light: CGPoint, time: TimeInterval) -> some View {
    HoloCard(title: title, stage: stage, art: art, stats: stats, light: light, angle: angle, time: time)
      .frame(width: Self.width, height: Self.height)
      .padding(.top, Self.top)
      .padding(.bottom, 36)
      // Capped, so the balloon stays by the card on wide screens.
      .frame(maxWidth: 402)
      .overlay(alignment: .topTrailing) {
        StageBalloon(line: line)
          .rotationEffect(.degrees(3))
          .offset(x: light.x * 9, y: light.y * 7)
          // Sits on this line and grows upward.
          .frame(height: 58, alignment: .bottomTrailing)
          .padding(.trailing, 14)
      }
      .frame(maxWidth: .infinity)
      .background {
        HoloWall(
          stage: stage,
          light: light,
          cardWidth: Self.width,
          cardMiddle: Self.wallAbove + Self.top + Self.height / 2
        )
        // The light also reaches behind the title.
        .padding(.top, -Self.wallAbove)
      }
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

/// The stage of today and the bar to the next one, about as tall as the name above it.
private struct EvolutionRow: View {
  var stage: String
  var fraction: Double
  var note: String

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 9) {
        layout {
          Text(stage)
            .font(.system(.headline, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(note)
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(.secondary)
            .layoutPriority(1)
        }
        Capsule()
          .fill(Color(white: 0.23))
          .frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { geo in
              Capsule()
                .fill(Color.stageYellow)
                .frame(width: geo.size.width * min(1, max(0.02, fraction)))
            }
          }
      }
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .padding(.horizontal, 16)
    .padding(.vertical, 18)
    .contentShape(.rect)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Evolution")
    .accessibilityValue("\(stage), \(note)")
  }
}

// MARK: - Lockers

/// One locker per freak. Only the main character has moved in so far.
private struct FreakPackLockers: View {
  var name: String
  var onTurnCard: () -> Void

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
          Button(action: onTurnCard) {
            Locker(name: name, note: "Lifting", isLifting: true)
          }
          .accessibilityLabel("\(name), lifting now")
          .accessibilityHint("Turns the card over")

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
