import SwiftUI

struct RestTimerView: View {
  @Environment(RestTimerManager.self) private var timerManager
  @Binding var path: [AppRoute]

  var body: some View {
    ZStack {
      if timerManager.isFinished {
        readyContent
          .transition(.asymmetric(
            insertion: .scale(scale: 0.85).combined(with: .opacity),
            removal: .opacity
          ))
      } else {
        TimerActiveView(timerManager: timerManager)
          .transition(.opacity)
      }
    }
    .animation(.bouncy, value: timerManager.isFinished)
    .navigationBarBackButtonHidden(true)
  }

  private var readyContent: some View {
    VStack(spacing: 14) {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 48))
        .foregroundStyle(.green)
        .symbolEffect(.bounce, value: timerManager.isFinished)

      Text("Next set\nready!")
        .font(.title3)
        .bold()
        .multilineTextAlignment(.center)

      Button("Start Next Set") {
        path = []
      }
      .buttonStyle(.borderedProminent)
      .tint(.green)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct TimerActiveView: View {
  @Bindable var timerManager: RestTimerManager

  var body: some View {
    ScrollView {
      VStack(spacing: 10) {
        Text("Rest")
          .font(.caption)
          .foregroundStyle(.secondary)

        Text(timerManager.formattedTime)
          .font(.system(size: 52, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.orange)
          .contentTransition(.numericText(countsDown: true))
          .animation(.linear(duration: 0.1), value: timerManager.formattedTime)

        HStack(spacing: 8) {
          Button("-15s") { timerManager.adjust(by: -15) }
            .buttonStyle(.bordered)
            .font(.caption)
          Button("+15s") { timerManager.adjust(by: 15) }
            .buttonStyle(.bordered)
            .font(.caption)
        }

        Toggle(isOn: $timerManager.alertEnabled) {
          Label(
            timerManager.alertEnabled ? "Alert on" : "Alert off",
            systemImage: timerManager.alertEnabled ? "bell.fill" : "bell.slash"
          )
          .font(.caption)
        }
        .tint(.orange)

        Button("Skip") { timerManager.skip() }
          .buttonStyle(.bordered)
          .foregroundStyle(.secondary)
          .font(.caption)
      }
      .padding()
      .frame(maxWidth: .infinity)
    }
  }
}
