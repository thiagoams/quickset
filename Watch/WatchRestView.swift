import SwiftUI

/// Rest timer screen, pushed when the user opens an exercise from the session.
/// The action button cycles through the set: Rest (start) -> Skip Rest (counting) -> GO LIFT (done).
struct WatchRestView: View {
  let exercise: ExerciseTemplate
  let completed: Int
  /// Whether the shared rest timer currently belongs to this exercise.
  let isActiveExercise: Bool
  var restTimer: RestTimerManager
  var sessionCompletedSets: Int
  var sessionTargetSets: Int
  var onRest: () -> Void
  var onSkip: () -> Void
  var onGoLift: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @State private var selectedPage = 0

  private enum Phase: Equatable {
    case idle      // waiting to start the next rest
    case resting   // countdown running
    case finished  // hit zero -> brief "GO LIFT" flash, then back to idle
  }

  private var phase: Phase {
    guard isActiveExercise else { return .idle }
    if restTimer.isActive { return .resting }
    if restTimer.isFinished { return .finished }
    return .idle
  }

  private var bigNumber: String {
    switch phase {
    case .idle: return "\(exercise.restSeconds)"
    case .resting: return "\(max(0, Int(ceil(restTimer.timeRemaining))))"
    case .finished: return "00"
    }
  }

  private var zoneColor: Color {
    hkManager.heartRateZone?.restColor ?? .brand
  }

  private var zoneForeground: Color {
    hkManager.heartRateZone?.usesDarkForeground == true ? .black : .white
  }

  private var zoneChromeScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  var body: some View {
    TabView(selection: $selectedPage) {
      restPage
        .tag(0)
      characterPage
        .tag(1)
    }
    .tabViewStyle(.verticalPage)
    .navigationTitle(exercise.name)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(false)
    .toolbarColorScheme(zoneChromeScheme, for: .navigationBar)
    .task(id: phase) {
      guard phase == .finished else { return }
      try? await Task.sleep(for: .seconds(1.5))
      onGoLift()
    }
    .task(id: restTimer.isActive ? restTimer.startedAt : nil) {
      guard let remaining = CharacterArt.watchRestPageRemaining(
        since: restTimer.isActive ? restTimer.startedAt : nil
      ) else { return }
      selectedPage = 1
      try? await Task.sleep(for: .seconds(remaining))
      if selectedPage == 1 { selectedPage = 0 }
    }
  }

  private var restPage: some View {
    VStack(spacing: 4) {
      setRow

      Text(bigNumber)
        .font(.qsNumber(64, weight: .black))
        .fontWidth(.compressed)
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: bigNumber)
        .frame(maxWidth: .infinity)
        .frame(height: 52)

      actionButton

      bpmRow
        .padding(.top, 2)
        .padding(.bottom, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .animation(.easeInOut(duration: 0.2), value: phase)
    .containerBackground(zoneColor, for: .navigation)
  }

  private var characterPage: some View {
    CharacterProgressCard(
      name: characterName,
      progress: CharacterProgress(
        completedSets: sessionCompletedSets,
        totalSets: sessionTargetSets
      ),
      heartRate: hkManager.heartRate,
      zone: hkManager.heartRateZone,
      style: .watch,
      restStartedAt: restTimer.isActive ? restTimer.startedAt : nil
    )
    .containerBackground(Color.characterPurple, for: .navigation)
  }

  private var setRow: some View {
    HStack(spacing: 8) {
      ForEach(0..<exercise.targetSets, id: \.self) { i in
        setSquare(index: i)
      }
    }
  }

  private func setSquare(index: Int) -> some View {
    let done = index < completed
    let isNext = phase == .finished && index == completed

    return Text("\(index + 1)")
      .font(.qsNumber(17))
      .foregroundStyle(done ? zoneColor : zoneForeground)
      .frame(width: 30, height: 30)
      .background(done ? Color.white : zoneForeground.opacity(isNext ? 0 : 0.25))
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay {
        if isNext {
          RoundedRectangle(cornerRadius: 8)
            .strokeBorder(zoneForeground, lineWidth: 2)
        }
      }
  }

  @ViewBuilder
  private var actionButton: some View {
    switch phase {
    case .idle:
      Button(action: onRest) {
        HStack(spacing: 6) {
          Image(systemName: "play.fill")
          Text("Rest")
        }
        .font(.body.bold())
        .foregroundStyle(zoneColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
      }
      .buttonStyle(.plain)

    case .resting:
      Button(action: onSkip) {
        Text("Skip Rest")
          .font(.body.bold())
          .foregroundStyle(zoneForeground)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .overlay {
            RoundedRectangle(cornerRadius: 10)
              .strokeBorder(zoneForeground, lineWidth: 1.5)
          }
      }
      .buttonStyle(.plain)

    case .finished:
      Text("GO LIFT")
        .font(.title3.weight(.black))
        .fontWidth(.compressed)
        .foregroundStyle(zoneColor)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
  }

  private var bpmRow: some View {
    HStack(spacing: 2) {
      Image(systemName: "heart.fill")
        .font(.caption2.bold())
        .foregroundStyle(zoneForeground.opacity(0.85))
      Text("\(bpmText) BPM")
        .font(.qsNumber(13))
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity)
  }

  private var bpmText: String {
    hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
  }
}

/// Free-floating rest modal (no exercise / set binding). Opened when the iPhone
/// starts a loose rest timer, or when the shared timer has no exercise id.
struct WatchFreeRestView: View {
  var restTimer: RestTimerManager
  var sessionCompletedSets: Int = 0
  var sessionTargetSets: Int = 0
  var onSkip: () -> Void
  var onDone: () -> Void

  @EnvironmentObject private var hkManager: HealthKitManager
  @Environment(\.dismiss) private var dismiss
  @AppStorage(AppPreferenceKey.characterName) private var characterName = "BENSINHO"
  @State private var selectedPage = 0

  private var isResting: Bool { restTimer.isActive }
  private var isFinished: Bool { restTimer.isFinished }

  private var bigNumber: String {
    if isResting { return "\(max(0, Int(ceil(restTimer.timeRemaining))))" }
    if isFinished { return "00" }
    return "--"
  }

  private var zoneColor: Color {
    hkManager.heartRateZone?.restColor ?? .brand
  }

  private var zoneForeground: Color {
    hkManager.heartRateZone?.usesDarkForeground == true ? .black : .white
  }

  private var zoneChromeScheme: ColorScheme {
    hkManager.heartRateZone?.usesDarkForeground == true ? .light : .dark
  }

  var body: some View {
    TabView(selection: $selectedPage) {
      freeRestPage
        .tag(0)
      CharacterProgressCard(
        name: characterName,
        progress: CharacterProgress(
          completedSets: sessionCompletedSets,
          totalSets: sessionTargetSets
        ),
        heartRate: hkManager.heartRate,
        zone: hkManager.heartRateZone,
        style: .watch,
        restStartedAt: restTimer.isActive ? restTimer.startedAt : nil
      )
      .containerBackground(Color.characterPurple, for: .navigation)
      .tag(1)
    }
    .tabViewStyle(.verticalPage)
    .navigationTitle("Rest")
    .navigationBarTitleDisplayMode(.inline)
    .toolbarColorScheme(zoneChromeScheme, for: .navigationBar)
    .task(id: isFinished) {
      guard isFinished else { return }
      try? await Task.sleep(for: .seconds(1.5))
      onDone()
      dismiss()
    }
    .task(id: restTimer.isActive ? restTimer.startedAt : nil) {
      guard let remaining = CharacterArt.watchRestPageRemaining(
        since: restTimer.isActive ? restTimer.startedAt : nil
      ) else { return }
      selectedPage = 1
      try? await Task.sleep(for: .seconds(remaining))
      if selectedPage == 1 { selectedPage = 0 }
    }
  }

  private var freeRestPage: some View {
    VStack(spacing: 8) {
      Text(isFinished ? "DONE" : "RESTING")
        .font(.caption.bold())
        .tracking(1)
        .foregroundStyle(zoneForeground.opacity(0.9))

      Text(bigNumber)
        .font(.qsNumber(64, weight: .black))
        .fontWidth(.compressed)
        .monospacedDigit()
        .foregroundStyle(zoneForeground)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .contentTransition(.numericText(countsDown: true))
        .animation(.linear(duration: 0.1), value: bigNumber)
        .frame(maxWidth: .infinity)
        .frame(height: 52)

      if isResting {
        Button(action: onSkip) {
          Text("Skip Rest")
            .font(.body.bold())
            .foregroundStyle(zoneForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .overlay {
              RoundedRectangle(cornerRadius: 10)
                .strokeBorder(zoneForeground, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
      } else if isFinished {
        Text("GO LIFT")
          .font(.title3.weight(.black))
          .fontWidth(.compressed)
          .foregroundStyle(zoneColor)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 8)
          .background(.white)
          .clipShape(RoundedRectangle(cornerRadius: 10))
      }

      HStack(spacing: 2) {
        Image(systemName: "heart.fill")
          .font(.caption2.bold())
          .foregroundStyle(zoneForeground.opacity(0.85))
        Text(bpmText)
          .font(.qsNumber(13))
          .monospacedDigit()
          .foregroundStyle(zoneForeground)
        Text("BPM")
          .font(.caption.bold())
          .foregroundStyle(zoneForeground)
      }
      .padding(.top, 2)
      .padding(.bottom, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .containerBackground(zoneColor, for: .navigation)
  }

  private var bpmText: String {
    hkManager.heartRate?.safeDisplayInt(cap: 300).map(String.init) ?? "--"
  }
}
