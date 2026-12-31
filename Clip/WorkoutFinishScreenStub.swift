import SwiftUI

/// The Clip ends on the receipt. The news cards, their drawings and the camera are app only.
struct WorkoutFinishScreen: View {
  var stats: WorkoutFinishStats
  var onCovered: () -> Void = {}
  var onDone: () -> Void
  var onSongChange: (String, String) -> Void = { _, _ in }

  var body: some View {
    WorkoutFinishCelebrationView(stats: stats, onDone: onDone, onSongChange: onSongChange)
      // The receipt paints the full screen, including the home-indicator strip.
      .ignoresSafeArea(edges: .bottom)
      .onAppear(perform: onCovered)
  }
}
