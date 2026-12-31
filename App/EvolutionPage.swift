import SwiftUI

extension EvolutionStage {
  /// "Chicken" on its own line. The others are shouted everywhere.
  var shortTitle: String { self == .chicken ? "Chicken" : title }
}

/// Settings > Evolution. Who the character is now, and the shadow of who comes next.
struct EvolutionPage: View {
  var name: String

  @Environment(WorkoutStore.self) private var store
  @State private var picked = EvolutionStage.current
  @State private var isPoked = false
  @State private var pokeTask: Task<Void, Never>?

  private var current: EvolutionStage { .current }
  private var isEarned: Bool { picked.rawValue <= current.rawValue }

  var body: some View {
    Form {
      Section {
        panel
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.stageYellow)
      }

      Section {
        Picker("Stage", selection: $picked) {
          ForEach(EvolutionStage.allCases) { stage in
            Text(stage.shortTitle).tag(stage)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      }

      Section {
        if picked == current {
          LabeledContent("You are here", value: workouts(store.lifetimeWorkouts))
        } else {
          LabeledContent(isEarned ? "Reached at" : "Starts at", value: workouts(picked.workoutsNeeded))
          if !isEarned {
            LabeledContent("Still to go", value: workouts(max(0, picked.workoutsNeeded - store.lifetimeWorkouts)))
          }
        }
      } footer: {
        Text("Every workout of 15 minutes or more counts, as long as you log a set. Deleting workouts never takes a stage back.")
      }
    }
    .listSectionSpacing(16)
    .contentMargins(.top, 12, for: .scrollContent)
    .navigationTitle("Evolution")
    .navigationBarTitleDisplayMode(.inline)
    .sensoryFeedback(.selection, trigger: picked) { _, _ in
      UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    }
    .task { await prewarmCharacterGIFs([CharacterArt.home, CharacterArt.rest]) }
  }

  // MARK: Panel

  private var panel: some View {
    ZStack(alignment: .bottom) {
      if showsShadow {
        shadow
          .frame(height: height(of: picked))
          .opacity(0.3)
          .padding(.bottom, 12)
          .id(picked)
          .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
      }
      Button(action: poke) {
        figure
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Poke \(name)")
    }
    .frame(maxWidth: .infinity, alignment: .bottom)
    .frame(height: 312, alignment: .bottom)
    .clipped()
    .animation(.spring(duration: 0.35, bounce: 0.3), value: picked)
  }

  /// The character in color: the picked stage once it is earned and drawn, today's otherwise.
  private var figure: some View {
    let stage = showsShadow ? current.drawn : picked
    let asset = isPoked ? stage.liftAssets[0] : stage.homeAsset
    return CharacterGIFArt(name: asset, fit: true)
      .id(asset)
      .frame(width: 260, height: height(of: stage))
      .padding(.bottom, 4)
  }

  private var showsShadow: Bool { picked != .chicken && !(isEarned && picked.isDrawn) }

  @ViewBuilder
  private var shadow: some View {
    if picked.isDrawn {
      CharacterGIFArt(name: picked.homeAsset, fit: true)
        .colorMultiply(.black)
    } else {
      Image("EvolutionSilhouette")
        .resizable()
        .scaledToFit()
    }
  }

  private func height(of stage: EvolutionStage) -> CGFloat {
    switch stage {
    case .chicken: 214
    case .ham: 238
    case .beef: 266
    case .freak: 296
    }
  }

  /// One lift, then back to standing.
  private func poke() {
    playImpact(.soft)
    pokeTask?.cancel()
    isPoked = true
    let asset = (showsShadow ? current.drawn : picked).liftAssets[0]
    pokeTask = Task {
      try? await Task.sleep(for: .seconds(max(1, await characterGIFDuration(named: asset))))
      if !Task.isCancelled { isPoked = false }
    }
  }

  private func workouts(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "workout" : "workouts")" }
}
