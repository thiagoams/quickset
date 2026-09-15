import SwiftUI
import UIKit

/// Default rest kicker, plus shuffled Easter eggs every 2–3 rests.
private enum RestTimerCopy {
  static let plain = "RESTING"
  static let eggs = [
    "TEXT YOUR PARENTS FOR",
    "MISS BEING ASLEEP FOR",
    "BREATHE LIKE CRAZY FOR",
    "DO NOTHING FOR",
    "IGNORE YOUR PHONE FOR",
    "PRETEND TO STRETCH FOR",
    "REGRET LEG DAY FOR",
    "PRETEND YOU'RE FINE FOR",
  ]

  static func egg(avoiding last: String?) -> String {
    let pool = eggs.filter { $0 != last }
    return (pool.isEmpty ? eggs : pool).randomElement() ?? plain
  }
}

enum FocusedWorkoutChrome {
  static let screenBackground = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
  static let dockHeight: CGFloat = 232
  static let headerHeight: CGFloat = 118
  static let pagerSpring = Animation.spring(response: 0.42, dampingFraction: 0.88)

  static var homeIndicatorHeight: CGFloat {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
      ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
      ?? scenes.first?.windows.first
    return window?.safeAreaInsets.bottom ?? 0
  }

  static var dockShape: UnevenRoundedRectangle {
    UnevenRoundedRectangle(
      topLeadingRadius: 24,
      bottomLeadingRadius: 0,
      bottomTrailingRadius: 0,
      topTrailingRadius: 24,
      style: .continuous
    )
  }
}

/// Horizontal exercise pages — swipe or drive `index` with the chevrons.
struct FocusedExercisePager<Page: View>: View {
  let count: Int
  @Binding var index: Int
  @ViewBuilder var page: (Int) -> Page

  var body: some View {
    GeometryReader { geo in
      ScrollView(.horizontal) {
        HStack(spacing: 0) {
          ForEach(0..<count, id: \.self) { i in
            page(i)
              .frame(width: geo.size.width, alignment: .top)
              .id(i)
          }
        }
        .scrollTargetLayout()
      }
      .scrollIndicators(.hidden)
      .scrollTargetBehavior(.viewAligned)
      .scrollBounceBehavior(.basedOnSize)
      .scrollPosition(id: Binding(
        get: { index },
        set: { if let next = $0 { index = next } }
      ))
    }
  }
}

struct FocusedWorkoutDock<Character: View>: View {
  var elapsed: String
  var bpm: String
  var kcal: String
  var isResting: Bool
  var isExerciseComplete: Bool
  var restLabel: String
  /// Bumps each time a rest actually starts so Easter-egg copy can reroll.
  var restEpoch: UInt64 = 0
  var canLog: Bool
  var showsCharacter: Bool
  var hasWatch: Bool = true
  var zone: HeartRateZone?
  var bottomBleed: CGFloat = 0
  var onLogSet: () -> Void
  var onSkipRest: () -> Void
  var onAdvance: () -> Void
  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var restCaption = RestTimerCopy.plain
  @State private var restCopyCount = 0
  @State private var nextEggAt = Int.random(in: 2...3)
  @State private var lastEgg: String?
  @State private var rolledEpoch: UInt64 = 0
  @ViewBuilder var character: () -> Character

  private var fill: Color { hasWatch ? (zone?.restColor ?? .brand) : .brand }
  private var ink: Color { zone?.usesDarkForeground == true ? .black : .white }
  private var onWhite: Color { zone?.onWhiteFill ?? .brand }

  private var showsLiftPrompt: Bool {
    showsCharacter && !isResting && !isExerciseComplete
  }

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      dockBackground

      character()

      HStack(alignment: .top, spacing: 0) {
        if showsCharacter {
          Color.clear
            .frame(width: CharacterFloatingBubble.width + 8)
        }

        VStack(spacing: 8) {
          statsRow

          ZStack {
            if isResting {
              restCopy
            } else if showsLiftPrompt {
              FocusedLiftSpeechBubble()
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)

          actionButton
        }
        .frame(maxWidth: .infinity)
      }
      .padding(.leading, 12)
      .padding(.trailing, 20)
      .padding(.top, 24)
      .padding(.bottom, 16 + bottomBleed)
    }
    .frame(height: FocusedWorkoutChrome.dockHeight + bottomBleed, alignment: .top)
    .frame(maxWidth: .infinity)
    .animation(.spring(response: 0.42, dampingFraction: 0.82), value: isResting)
    .animation(.easeInOut(duration: 0.28), value: isExerciseComplete)
    .animation(.easeInOut(duration: 0.35), value: fill)
    .onChange(of: restEpoch, initial: true) { _, epoch in
      rollRestCaption(epoch: epoch)
    }
  }

  @ViewBuilder
  private var dockBackground: some View {
    let shape = FocusedWorkoutChrome.dockShape
    ZStack {
      shape
        .fill(.clear)
        .glassEffect(.regular, in: shape)
      if isResting {
        shape
          .fill(fill)
          .transition(.opacity)
      }
    }
  }

  @ViewBuilder
  private var actionButton: some View {
    if isResting {
      QSGlassButton(
        title: "Skip Rest",
        systemImage: "forward.fill",
        tint: .white,
        ink: onWhite
      ) {
        onSkipRest()
      }
    } else if isExerciseComplete {
      QSGlassButton(
        title: "DONE!",
        systemImage: "checkmark",
        tint: fill,
        ink: .white
      ) {
        onAdvance()
      }
    } else {
      QSGlassButton(
        title: "Log Set",
        systemImage: "play.fill",
        tint: .white,
        ink: canLog ? Color.brand : Color.brand.opacity(0.35)
      ) {
        onLogSet()
      }
      .disabled(!canLog)
    }
  }

  private var restCopy: some View {
    VStack(spacing: 2) {
      Text(restCaption)
        .font(.system(size: 14, weight: .black))
        .tracking(restCaption == RestTimerCopy.plain ? 0.6 : 0.2)
        .foregroundStyle(ink)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .frame(maxWidth: .infinity)
      Text(restLabel)
        .font(.qsNumber(56, weight: .black))
        .monospacedDigit()
        .contentTransition(.numericText(countsDown: true))
        .foregroundStyle(ink)
        .minimumScaleFactor(0.7)
        .lineLimit(1)
    }
    .textCase(.uppercase)
    .transition(.opacity)
    .debugHeartRateZoneControl(hkManager)
  }

  private func rollRestCaption(epoch: UInt64) {
    guard isResting, epoch > 0, epoch != rolledEpoch else { return }
    rolledEpoch = epoch
    restCopyCount += 1
    if restCopyCount < nextEggAt {
      restCaption = RestTimerCopy.plain
      return
    }
    restCaption = RestTimerCopy.egg(avoiding: lastEgg)
    lastEgg = restCaption
    nextEggAt = restCopyCount + Int.random(in: 2...3)
  }

  private var statsRow: some View {
    HStack(spacing: 10) {
      dockStat("TIME", value: elapsed)
      dockDivider
      dockStat("BPM", value: bpm, heart: true, missingWatch: !hasWatch)
        .debugHeartRateZoneControl(hkManager)
      dockDivider
      dockStat("KCAL", value: kcal, missingWatch: !hasWatch)
    }
    .foregroundStyle(isResting ? ink : .white)
  }

  private var dockDivider: some View {
    Rectangle()
      .fill((isResting ? ink : Color.white).opacity(0.28))
      .frame(width: 1, height: 20)
  }

  private func dockStat(
    _ label: String,
    value: String,
    heart: Bool = false,
    missingWatch: Bool = false
  ) -> some View {
    VStack(spacing: 4) {
      Text(label)
        .font(.system(size: 12, weight: .heavy))
        .tracking(1)
      HStack(spacing: 3) {
        if heart {
          Image(systemName: "heart.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(missingWatch ? Color.red : (isResting ? ink : .white))
        }
        if missingWatch {
          Image(systemName: "applewatch.slash")
            .font(.system(size: 18, weight: .semibold))
        } else {
          Text(value)
            .font(.qsNumber(18, weight: .heavy))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
    }
    .textCase(.uppercase)
    .frame(maxWidth: .infinity)
  }
}

struct FocusedDockCapsuleButton: View {
  var title: String
  var systemImage: String
  var tint: Color
  var fill: Color = .white
  var height: CGFloat = 56
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: systemImage)
          .font(.system(size: 16, weight: .bold))
        Text(title)
          .font(.system(size: 16, weight: .bold))
      }
      .foregroundStyle(tint)
      .frame(width: 158, height: height)
      .background {
        Capsule()
          .fill(fill)
          .overlay {
            Capsule()
              .strokeBorder(Color.black.opacity(0.25), lineWidth: 4)
              .mask {
                LinearGradient(
                  stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.52),
                    .init(color: .black, location: 0.78),
                    .init(color: .black, location: 1)
                  ],
                  startPoint: .top,
                  endPoint: .bottom
                )
              }
          }
      }
    }
    .buttonStyle(.plain)
  }
}

/// Figma idle cheer: fully-rounded pill + a long triangle aimed at the character.
struct FocusedLiftSpeechBubble: View {
  private let fill = Color(red: 248 / 255, green: 249 / 255, blue: 254 / 255)
  private let ink = Color(red: 31 / 255, green: 32 / 255, blue: 36 / 255)
  private let tailSize = CGSize(width: 89, height: 63)

  @State private var appeared = false

  var body: some View {
    Text(CharacterSpeechLine.liftPrompt)
      .font(.system(size: 14, weight: .bold, design: .rounded))
      .foregroundStyle(ink)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(fill, in: Capsule())
      .overlay(alignment: .leading) {
        FocusedLiftBubbleTail()
          .fill(fill)
          .frame(width: tailSize.width, height: tailSize.height)
          .offset(x: -tailSize.width + 8, y: -(tailSize.height / 2) + 6)
      }
      .scaleEffect(appeared ? 1 : 0.18, anchor: UnitPoint(x: 0, y: 0.55))
      .opacity(appeared ? 1 : 0)
      .offset(x: appeared ? 0 : -12, y: appeared ? 0 : 8)
      .allowsHitTesting(false)
      .task {
        appeared = false
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(.spring(response: 0.46, dampingFraction: 0.62)) {
          appeared = true
        }
      }
      .accessibilityLabel(CharacterSpeechLine.liftPrompt)
  }
}

private struct FocusedLiftBubbleTail: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 20))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}

/// Photos-style top chrome: title + actions sit on a fade so content can read through.
struct FocusedWorkoutTopChrome: View {
  var title: String
  var index: Int
  var count: Int
  var showsEndSession: Bool
  var onEndSession: () -> Void
  var onPrevious: () -> Void
  var onNext: () -> Void

  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Spacer(minLength: 0)
        if showsEndSession {
          Button("End Session", role: .destructive) {
            onEndSession()
          }
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.roundedRectangle(radius: 20))
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 4)

      FocusedWorkoutPagerChrome(
        title: title,
        index: index,
        count: count,
        onPrevious: onPrevious,
        onNext: onNext
      )
    }
    .padding(.bottom, 4)
    .frame(maxWidth: .infinity)
    .background { headerScrim }
    .allowsHitTesting(true)
  }

  /// Same fill as the page, fading out only at the last strip so the card can slide under.
  private var headerScrim: some View {
    LinearGradient(
      stops: [
        .init(color: FocusedWorkoutChrome.screenBackground, location: 0),
        .init(color: FocusedWorkoutChrome.screenBackground, location: 0.78),
        .init(color: FocusedWorkoutChrome.screenBackground.opacity(0), location: 1)
      ],
      startPoint: .top,
      endPoint: .bottom
    )
    .ignoresSafeArea(edges: .top)
    .allowsHitTesting(false)
  }
}

struct FocusedWorkoutPagerChrome: View {
  var title: String
  let index: Int
  let count: Int
  var onPrevious: () -> Void
  var onNext: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Button(action: onPrevious) {
        Image(systemName: "chevron.left")
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .controlSize(.regular)
      .disabled(index <= 0)
      .opacity(index <= 0 ? 0.35 : 1)

      VStack(spacing: 2) {
        Text(title)
          .font(.system(size: 22, weight: .semibold))
          .foregroundStyle(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Text("\(index + 1) of \(max(count, 1)) exercises")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white.opacity(0.72))
      }
      .frame(maxWidth: .infinity)
      .multilineTextAlignment(.center)

      Button(action: onNext) {
        Image(systemName: "chevron.right")
      }
      .buttonStyle(.glass)
      .buttonBorderShape(.circle)
      .controlSize(.regular)
      .disabled(index >= count - 1)
      .opacity(index >= count - 1 ? 0.35 : 1)
    }
    .padding(.horizontal, 16)
  }
}
