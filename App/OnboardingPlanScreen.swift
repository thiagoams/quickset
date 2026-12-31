import SwiftUI
import UIKit

/// After the first set: the character's face on the Home stripe, asking how to train and then
/// for Apple Health.
struct OnboardingPlanScreen: View {
  var isAskingHealth: Bool
  /// The cards wait for the character to land.
  var delay: Double
  var onChoose: (RoutineChoice) -> Void
  var onConnect: () -> Void
  /// Where the face is, on the whole screen.
  var onAvatar: (CGRect) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var topInset = StatusBarAppearance.windowTopInset

  var body: some View {
    ScrollView {
      VStack(spacing: 32) {
        VStack(spacing: 36) {
          HomeCheckerStripe(square: 14)
            .frame(height: HomeViewNew.checkerHeight)
            .padding(.top, topInset)
            .background(alignment: .bottom) {
              // Goes on above the screen for when it is pulled down.
              HomeViewNew.homeYellow
                .frame(height: topInset + HomeViewNew.checkerHeight + 500)
            }
            .accessibilityHidden(true)
          header
        }
        ZStack(alignment: .top) {
          if isAskingHealth {
            HomeHealthPrompt(onContinue: onConnect)
              .padding(.horizontal, 24)
              .padding(.top, -24)
              .transition(.identity)
          } else {
            cards
              .transition(GlassExitTransition())
          }
        }
      }
      .padding(.bottom, 40)
      .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicators(.hidden)
    // The system's shade under the clock would dirty the yellow.
    .scrollEdgeEffectHidden(true, for: .top)
    .background(HomeViewNew.screenBackground)
    .ignoresSafeArea(edges: .top)
    .foregroundStyle(.white)
    .onAppear {
      StatusBarAppearance.setHomeYellowUnderStatusBar(true)
      StatusBarAppearance.setHomeChromeVisible(true)
    }
  }

  private var header: some View {
    HStack(alignment: .top, spacing: 0) {
      HomeCharacterAvatar()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onAvatar($0) }
      Image("HomeSpeechTail")
        .resizable()
        .scaledToFit()
        .frame(width: 20, height: 37)
        .rotationEffect(.degrees(38))
        .padding(.top, 26)
        .padding(.leading, -6)
        .padding(.trailing, 10)
        .accessibilityHidden(true)
      Text(isAskingHealth ? "LET’S START\nTRACKING" : "HOW DO\nYOU TRAIN?")
        .font(.system(size: 50, weight: .black).width(.compressed))
        .lineHeight(.exact(points: 47))
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .id(isAskingHealth)
        .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(isAskingHealth ? "Let’s start tracking" : "How do you train?")
        .accessibilityAddTraits(.isHeader)
    }
    .padding(.horizontal, 24)
  }

  private var cards: some View {
    VStack(spacing: 12) {
      ForEach(Array(RoutineChoice.allCases.enumerated()), id: \.element) { index, choice in
        OnboardingPlanCard(choice: choice) { onChoose(choice) }
          .glassEntrance(delay: delay + Double(index) * 0.06)
      }
    }
    .padding(.horizontal, 16)
  }
}

private struct OnboardingPlanCard: View {
  let choice: RoutineChoice
  var onChoose: () -> Void

  private var title: String { choice == .custom ? "MY OWN" : choice.title }

  private var note: String {
    switch choice {
    case .ab: "Upper, lower"
    case .abc: "Push, pull, legs"
    case .custom: "Start from a blank workout"
    }
  }

  private var count: Int? { choice.program?.days.count }

  var body: some View {
    Button {
      introHaptic(.light)
      onChoose()
    } label: {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 6) {
          Text(title)
            .font(.system(size: 58, weight: .black).width(.compressed))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // The font brings more room over and under the capitals than they need.
            .padding(.vertical, -6)
          Text(note)
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(spacing: 0) {
          Text(count.map(String.init) ?? "+")
            .font(.system(size: 48, weight: .black, design: .rounded))
          if count != nil {
            Text("workouts")
              .font(.footnote.weight(.semibold))
          }
        }
        .frame(minWidth: 64)
      }
      .foregroundStyle(choice == .custom ? .white : .black)
      .padding(.horizontal, 24)
      .padding(.vertical, 20)
      .frame(maxWidth: .infinity, minHeight: 150)
      .background(
        choice == .custom ? BensoletaStyle.windowFill : Color.routineGreen,
        in: .rect(cornerRadius: 28, style: .continuous)
      )
      .contentShape(.rect(cornerRadius: 28, style: .continuous))
    }
    .buttonStyle(TilePressStyle())
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel("\(title), \(note)")
    .accessibilityValue(count.map { "\($0) workouts" } ?? "")
  }
}
