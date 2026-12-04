import StoreKit
import SwiftUI

/// Shown after celebration "Done" — Clip CTA to get the full app.
struct ClipGetFullAppView: View {
  var onTrainAgain: () -> Void

  @State private var showStoreOverlay = false

  var body: some View {
    ZStack {
      Color.clear

      VStack(spacing: 28) {
        Spacer(minLength: 24)

        Image("ShareAppIcon")
          .resizable()
          .frame(width: 88, height: 88)
          .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

        VStack(spacing: 12) {
          Text("GET QUICKSET")
            .qsFont(34, weight: .black)
            .foregroundStyle(.white)

          Text("This was the demo. Download the full app to save workouts, sync the Watch, and keep lifting.")
            .qsFont(16, weight: .semibold)
            .foregroundStyle(.white.opacity(0.72))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
        }

        Spacer(minLength: 12)

        VStack(spacing: 12) {
          Button {
            showStoreOverlay = true
          } label: {
            Label("Download QuickSet", systemImage: "arrow.down.app.fill")
          }
          .font(.system(size: 17, weight: .semibold, design: .rounded))
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.capsule)
          .buttonSizing(.flexible)
          .controlSize(.large)
          .tint(Color.brand)
          .foregroundStyle(.white)

          Button(action: onTrainAgain) {
            Label("Train again", systemImage: "arrow.clockwise")
          }
          .font(.system(size: 17, weight: .semibold, design: .rounded))
          .buttonStyle(.glass)
          .buttonBorderShape(.capsule)
          .buttonSizing(.flexible)
          .controlSize(.large)
          .tint(Color.brand)
          .foregroundStyle(.white)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 28)
      }
      .padding(.horizontal, 24)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        GeometryReader { geo in
          Color.black
            .frame(height: max(0, geo.size.height - geo.safeAreaInsets.bottom))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
      }
    }
    .background(Color.clear)
    .background(ClearHostingBackground())
    .appStoreOverlay(isPresented: $showStoreOverlay) {
      SKOverlay.AppClipConfiguration(position: .bottom)
    }
    .persistentSystemOverlays(.visible)
    .onAppear { WindowChromeClearer.clearOpaqueBackgrounds() }
  }
}
