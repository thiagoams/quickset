import SwiftUI

struct ContentView: View {
  var body: some View {
    VStack(spacing: 20) {
      Image(systemName: "applewatch")
        .font(.system(size: 56))
        .foregroundStyle(.orange)

      Text("QuickSet")
        .font(.title).bold()

      Text("Open the app on your Apple Watch to log sets and start your rest timer.")
        .font(.body)
        .multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 32)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}