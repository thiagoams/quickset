import SwiftUI

/// Session navigation, rest destinations, and lifecycle — kept out of
/// `WatchSessionView.swift` so Xcode Previews can type-check the canvas.
struct WatchSessionChrome<Rest: View, FreeRest: View, Overlay: View>: ViewModifier {
  var title: String
  var isStarted: Bool
  var isCelebrating: Bool
  /// Nav bar ink over a full-screen zone color. Nil leaves the default.
  var barScheme: ColorScheme? = nil
  @Binding var confirmEndSession: Bool
  @Binding var restSheetExercise: ExerciseTemplate?
  @Binding var showFreeRest: Bool
  var onBack: () -> Void
  var onEnd: () -> Void
  @ViewBuilder var restView: (ExerciseTemplate) -> Rest
  @ViewBuilder var freeRestView: FreeRest
  @ViewBuilder var overlay: Overlay
  var life: WatchSessionLifeInputs

  func body(content: Content) -> some View {
    content
      .background(Color.black)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden(true)
      .toolbarColorScheme(barScheme, for: .navigationBar)
      .toolbar {
        if !isStarted {
          ToolbarItem(placement: .topBarLeading) {
            Button(action: onBack) {
              Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Back")
          }
        }
      }
      .navigationDestination(item: $restSheetExercise, destination: restView)
      .navigationDestination(isPresented: $showFreeRest) { freeRestView }
      .overlay { overlay }
      .toolbar(isCelebrating ? .hidden : .visible, for: .navigationBar)
      .alert("End workout?", isPresented: $confirmEndSession) {
        Button("End", role: .destructive, action: onEnd)
        Button("Cancel", role: .cancel) {}
      }
      .modifier(WatchSessionLifeChrome(life: life))
  }
}

private struct WatchSessionLifeChrome: ViewModifier {
  var life: WatchSessionLifeInputs
  @Environment(\.scenePhase) private var scenePhase

  func body(content: Content) -> some View {
    content
      .onAppear(perform: life.onAppear)
      .onDisappear(perform: life.onDisappear)
      .onChange(of: life.initiallyStarted) { _, started in
        life.onInitiallyStarted(started)
      }
      .onChange(of: life.firstIncompleteExerciseId) { oldId, newId in
        life.onIncompleteChanged(oldId, newId)
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { life.onForeground() }
      }
      .onChange(of: life.restFinished) { _, finished in
        if finished { life.onRestFinished() }
      }
      .onChange(of: life.heartRate) { _, _ in
        life.onHeartRate()
      }
      .onChange(of: life.allSetsComplete) { _, done in
        if done { life.onAllSetsComplete() }
      }
      .onReceive(NotificationCenter.default.publisher(for: .quickSetInboundSession)) { note in
        guard life.isStarted else { return }
        guard let payload = note.object as? SessionSyncPayload else { return }
        life.onRemote(payload)
      }
  }
}

/// Pops a pushed rest destination when the iPhone ends the workout.
///
/// The rest screens are pushed via `navigationDestination` declared on the
/// session content. When the phone ends the session, `ContentView` drops
/// `activeRoutine`, which unmounts the session view together with its
/// `navigationDestination` modifier — but the already-pushed rest screen stays
/// on the stack with no owner left to pop it. The destination has to dismiss
/// itself.
struct WatchRestRemoteEndPopper: ViewModifier {
  var routineId: UUID
  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    content
      .onReceive(NotificationCenter.default.publisher(for: .quickSetRemoteSessionEnd)) { note in
        let rid = note.object as? UUID
        guard rid == routineId else { return }
        dismiss()
      }
  }
}

struct WatchSessionLifeInputs {
  var isStarted: Bool
  var initiallyStarted: Bool
  var firstIncompleteExerciseId: UUID?
  var restFinished: Bool
  var heartRate: Double?
  var allSetsComplete: Bool
  var onAppear: () -> Void
  var onDisappear: () -> Void
  var onInitiallyStarted: (Bool) -> Void
  var onIncompleteChanged: (UUID?, UUID?) -> Void
  var onForeground: () -> Void
  var onRestFinished: () -> Void
  var onHeartRate: () -> Void
  var onAllSetsComplete: () -> Void
  var onRemote: (SessionSyncPayload) -> Void
}
