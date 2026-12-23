import SwiftUI

/// Hidden design lab. Open from the home wordmark.
struct ButtonCatalogView: View {
  private enum Page: String, CaseIterable, Identifiable {
    case asIs = "As-is"
    case toBe = "To-be"
    case map = "Map"

    var id: String { rawValue }
  }

  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var fakeHeartZones = false
  @State private var page: Page = .asIs

  private static let screen = Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255)
  private static let card = Color(red: 33 / 255, green: 34 / 255, blue: 36 / 255)
  private static let fieldFill = Color(white: 0.16)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        header
#if DEBUG
        debugControls
        detectorBench
#endif
        picker
        switch page {
        case .asIs: asIsContent
        case .toBe: toBeContent
        case .map: mapContent
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 48)
    }
    .background(Self.screen.ignoresSafeArea())
    .foregroundStyle(.white)
    .navigationTitle("Button lab")
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(true)
    .toolbar(.visible, for: .navigationBar)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button {
          dismiss()
        } label: {
          Image(systemName: "chevron.left")
        }
        .accessibilityLabel("Back")
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {}
          .buttonStyle(.glassProminent)
          .tint(.white)
          .foregroundStyle(.white)
      }
    }
    .toolbarBackground(.visible, for: .navigationBar)
    .preferredColorScheme(.dark)
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Live inventory")
        .font(.title.weight(.black))
      Text("Native chrome vs custom CTAs. Tap the real controls — nothing saves.")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white.opacity(0.62))
    }
    .padding(.top, 8)
  }

  private var picker: some View {
    Picker("Page", selection: $page) {
      ForEach(Page.allCases) { item in
        Text(item.rawValue).tag(item)
      }
    }
    .pickerStyle(.segmented)
  }

#if DEBUG
  private var debugControls: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Simulator")
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.routineGreen)
        .textCase(.uppercase)
      Toggle("Fake heart zones", isOn: $fakeHeartZones)
        .tint(Color.routineGreen)
      Text(fakeHeartZones
           ? "On. In a session, tap BPM or the rest timer to climb Z1…Z5 (then live); press and hold to walk back down."
           : "Off. Zones come from Health / Watch. Simulator usually has none.")
        .font(.caption.weight(.medium))
        .foregroundStyle(.white.opacity(0.55))
      if fakeHeartZones {
        HStack(spacing: 8) {
          ForEach(HeartRateZone.allCases) { zone in
            Text(zone.shortLabel)
              .font(.caption.weight(.bold))
              .foregroundStyle(zone.badgeForeground)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 8)
              .background(zone.restColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
          }
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Self.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    .onChange(of: fakeHeartZones) { _, enabled in
      if !enabled {
        hkManager.clearDebugHeartRateZone()
      }
    }
  }

  /// Scripted heart-rate traces through the real detector — the same cases the
  /// shell harness runs, so a threshold change can be eyeballed before a workout.
  private var detectorBench: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Rest detector")
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.routineGreen)
        .textCase(.uppercase)
      ForEach(IntelligentRestFixture.all) { fixture in
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Image(systemName: fixture.passes ? "checkmark.circle.fill" : "xmark.circle.fill")
              .foregroundStyle(fixture.passes ? Color.routineGreen : .red)
            Text(fixture.name)
              .font(.caption.weight(.bold))
          }
          Text(fixture.events.map { "\($0.kind)@\(Int($0.time))s" }.joined(separator: " · "))
            .font(.caption2.monospaced())
            .foregroundStyle(.white.opacity(0.6))
            .fixedSize(horizontal: false, vertical: true)
          if !fixture.passes {
            ForEach(fixture.failures, id: \.self) { problem in
              Text(problem)
                .font(.caption2)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Self.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }

#endif

  // MARK: - As-is

  @ViewBuilder
  private var asIsContent: some View {
    catalogSection(
      family: "A · Native glass",
      spec: "toolbar · .glass / .glassProminent",
      note: "Save on this screen is the real form button. End Session + pager live on the workout chrome."
    ) {
      HStack(spacing: 12) {
        Button("End Session", role: .destructive) {}
          .buttonStyle(.glassProminent)
        Spacer(minLength: 0)
        Button {} label: { Image(systemName: "chevron.left") }
          .buttonStyle(.glass)
          .buttonBorderShape(.circle)
        Button {} label: { Image(systemName: "chevron.right") }
          .buttonStyle(.glass)
          .buttonBorderShape(.circle)
      }
      caption("RoutineFormView · FocusedWorkoutChrome")
    }

    catalogSection(
      family: "B1 · Brick + flat lip",
      spec: "64h · r20 · 4pt rect overlay",
      note: "Start Workout and Add Exercise share height, but fill/ink differ. Lip is a straight bar, so it shears on the round corners."
    ) {
      replicaStartWorkout
      replicaAddExercise
      caption("RoutinePreviewView · RoutineFormView")
    }

    catalogSection(
      family: "B2 · Dock capsule + curved lip",
      spec: "56h × 158 · Capsule · stroke+mask",
      note: "Same slot for Log Set / Skip Rest / DONE. This is the closest thing to a component."
    ) {
      HStack(spacing: 10) {
        FocusedDockCapsuleButton(title: "Log Set", systemImage: "play.fill", tint: Color.brand) {}
        FocusedDockCapsuleButton(
          title: "Skip Rest",
          systemImage: "forward.fill",
          tint: .black,
          fill: Color(red: 248 / 255, green: 249 / 255, blue: 254 / 255)
        ) {}
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      caption("FocusedDockCapsuleButton")
    }

    catalogSection(
      family: "B3 · Session leftover",
      spec: "56h · r16 · 6pt flat lip",
      note: "Still in WorkoutSessionView for the non-focused card actions. Third lip recipe."
    ) {
      replicaSessionLogSet
      caption("WorkoutSessionView.logSetButton")
    }

    catalogSection(
      family: "C · Custom, no lip",
      spec: "r10–14 · full width · no inset",
      note: "Celebration and onboarding never got the Figma lip."
    ) {
      URockButton {}
      replicaOnboarding
      caption("URockButton · OnboardingView.primaryButton")
    }

    catalogSection(
      family: "D · Ghost / row",
      spec: "plain + gray fill",
      note: "Secondary actions. Not trying to look like a CTA — but still three radii (8 / 10 / capsule)."
    ) {
      replicaAddSet
      replicaRestChip
      replicaDeleteRoutine
      caption("Exercise card · RoutineFormView")
    }

    catalogSection(
      family: "E · Home tiles",
      spec: "108h · r26 · 6pt lip · TilePressStyle",
      note: "Cards, not buttons — but they steal CTA language (play, green, inset)."
    ) {
      replicaHomeTile
      caption("HomeViewNew · TilePressStyle")
    }
  }

  // MARK: - To-be

  @ViewBuilder
  private var toBeContent: some View {
    Text("Five roles. If it isn’t one of these, it shouldn’t look like a button.")
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.white.opacity(0.62))

    catalogSection(
      family: "1 · Toolbar",
      spec: "native glass · r20 / circle",
      note: "Nav bar, pager, End Session. Never draw a custom capsule here."
    ) {
      HStack(spacing: 12) {
        Button("Save") {}
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.roundedRectangle(radius: 20))
          .tint(.white)
          .foregroundStyle(.white)
        Button("End Session", role: .destructive) {}
          .buttonStyle(.glassProminent)
          .buttonBorderShape(.roundedRectangle(radius: 20))
        Button {} label: { Image(systemName: "chevron.left") }
          .buttonStyle(.glass)
          .buttonBorderShape(.circle)
      }
    }

    catalogSection(
      family: "2 · Primary CTA",
      spec: "glassProminent · r20 · flexible · large",
      note: "Start, Log Set, Skip, Add Exercise, U ROCK, Continue. Same style; tint/ink change."
    ) {
      CatalogGlassCTA(title: "Start Workout", systemImage: "play.fill", tint: Color.routineGreen, ink: .black)
      CatalogGlassCTA(title: "Log Set", systemImage: "play.fill", tint: .white, ink: Color.brand)
      CatalogGlassCTA(title: "Skip Rest", systemImage: "forward.fill", tint: .white, ink: .black)
      CatalogGlassCTA(title: "Add Exercise", systemImage: "plus", tint: Color(white: 0.17), ink: .white)
      CatalogGlassCTA(title: "U ROCK", systemImage: "checkmark", tint: Color.routineGreen, ink: .black)
      CatalogGlassCTA(title: "Continue", systemImage: "arrow.right", tint: Color.brand, ink: .white)
      CatalogGlassHomeTile()
    }

    catalogSection(
      family: "3 · Secondary",
      spec: "same glass CTA, quieter tint",
      note: "Add Set, rest chip."
    ) {
      CatalogGlassCTA(title: "Add Set", systemImage: "plus", tint: Self.fieldFill, ink: .white)
    }

    catalogSection(
      family: "4 · Destructive",
      spec: "same glass CTA, red ink",
      note: "Alerts stay system. In-page Delete Routine uses the CTA recipe."
    ) {
      CatalogGlassCTA(title: "Delete Routine", systemImage: "trash", tint: Color(white: 0.22), ink: Color.red.opacity(0.9))
    }

    catalogSection(
      family: "5 · Plain",
      spec: ".buttonStyle(.plain)",
      note: "Expand chevron, grabber, suggestion row. No fill, no lip, no glass."
    ) {
      Button {} label: {
        Image(systemName: "chevron.down")
          .font(.body.weight(.bold))
          .foregroundStyle(.white.opacity(0.55))
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: - Map

  private var mapContent: some View {
    VStack(spacing: 10) {
      mapHeader
      ForEach(Self.mapRows) { row in
        mapRow(row)
      }
    }
  }

  private var mapHeader: some View {
    HStack {
      Text("Instance")
        .frame(maxWidth: .infinity, alignment: .leading)
      Text("Now")
        .frame(width: 88, alignment: .leading)
      Text("Then")
        .frame(width: 92, alignment: .leading)
    }
    .font(.caption.weight(.bold))
        .foregroundStyle(.white.opacity(0.45))
        .textCase(.uppercase)
    .padding(.horizontal, 12)
  }

  private func mapRow(_ row: MapRow) -> some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(row.label)
          .font(.subheadline.weight(.bold))
        Text(row.file)
          .font(.caption.weight(.medium))
          .foregroundStyle(.white.opacity(0.45))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(row.now)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white.opacity(0.7))
        .frame(width: 88, alignment: .leading)
      Text(row.then)
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.routineGreen)
        .frame(width: 92, alignment: .leading)
    }
    .padding(12)
    .background(Self.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
  }

  // MARK: - Replicas (as-is, copied from live views)

  private var replicaStartWorkout: some View {
    HStack(spacing: 8) {
      Image(systemName: "play.fill")
        .font(.system(size: 16, weight: .bold))
      Text("Start Workout")
        .font(.system(size: 20, weight: .bold))
    }
    .foregroundStyle(.black)
    .frame(maxWidth: .infinity)
    .frame(height: 64)
    .background(Color.routineGreen)
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25).frame(height: 4)
    }
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private var replicaAddExercise: some View {
    HStack(spacing: 8) {
      Image(systemName: "plus")
        .font(.system(size: 16, weight: .bold))
      Text("Add Exercise")
        .font(.system(size: 20, weight: .bold))
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity)
    .frame(height: 64)
    .background(Color(white: 0.17))
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25).frame(height: 4)
    }
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private var replicaSessionLogSet: some View {
    HStack(spacing: 8) {
      Image(systemName: "dumbbell.fill")
      Text("Log Set")
    }
    .font(.system(size: 20, weight: .black))
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity)
    .frame(height: 56)
    .background(Color.brand)
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25).frame(height: 6)
    }
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  private var replicaOnboarding: some View {
    Text("Continue")
      .font(.headline.bold())
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .frame(minHeight: 52)
      .background(Color.brand, in: RoundedRectangle(cornerRadius: 14))
  }

  private var replicaAddSet: some View {
    HStack(spacing: 4) {
      Image(systemName: "plus")
        .font(.body.weight(.bold))
        .foregroundStyle(.white)
      Text("Add Set")
        .font(.body.bold())
        .foregroundStyle(.white)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 12)
    .background(Self.fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var replicaRestChip: some View {
    HStack {
      Image(systemName: "stopwatch.fill")
        .foregroundStyle(Color.brand)
      Text("Rest timer")
        .font(.body.bold())
      Spacer()
      Text("90s")
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(white: 0.24), in: Capsule())
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(Self.fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var replicaDeleteRoutine: some View {
    Text("Delete Routine")
      .font(.body.bold())
      .foregroundStyle(Color.red.opacity(0.85))
      .frame(maxWidth: .infinity)
      .padding(.vertical, 16)
      .background(Color(white: 0.22))
      .clipShape(Capsule())
  }

  private var replicaHomeTile: some View {
    HStack {
      VStack(alignment: .leading, spacing: 8) {
        Text("PUSH")
          .font(.system(size: 24, weight: .black))
        Text("MON, 14 SEP")
          .font(.system(size: 14, weight: .bold, design: .rounded))
          .opacity(0.7)
      }
      Spacer()
      Image(systemName: "play.circle.fill")
        .font(.system(size: 40))
    }
    .foregroundStyle(.black)
    .padding(18)
    .frame(height: 108)
    .background(Color.routineGreen)
    .overlay(alignment: .bottom) {
      Color.black.opacity(0.25).frame(height: 6)
    }
    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
  }

  // MARK: - Layout helpers

  private func catalogSection<Content: View>(
    family: String,
    spec: String,
    note: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(family)
          .font(.caption.weight(.bold))
          .foregroundStyle(Color.routineGreen)
          .textCase(.uppercase)
        Text(spec)
          .font(.caption.weight(.semibold).monospaced())
          .foregroundStyle(.white.opacity(0.55))
        Text(note)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.white.opacity(0.72))
      }
      VStack(spacing: 10) {
        content()
      }
      .padding(14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Self.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
  }

  private func caption(_ text: String) -> some View {
    Text(text)
      .font(.caption2.weight(.medium).monospaced())
      .foregroundStyle(.white.opacity(0.4))
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private struct MapRow: Identifiable {
    var id: String { label }
    var label: String
    var file: String
    var now: String
    var then: String
  }

  private static let mapRows: [MapRow] = [
    .init(label: "Save", file: "RoutineFormView toolbar", now: "glassProminent", then: "Toolbar"),
    .init(label: "End Session", file: "FocusedWorkoutChrome", now: "glassProminent", then: "Toolbar"),
    .init(label: "Pager chevrons", file: "FocusedWorkoutChrome", now: "glass circle", then: "Toolbar"),
    .init(label: "Edit / Back", file: "Preview · Form", now: "system toolbar", then: "Toolbar"),
    .init(label: "Start Workout", file: "RoutinePreviewView", now: "brick 64 r20", then: "glass r20"),
    .init(label: "Add Exercise", file: "RoutineFormView", now: "brick 64 r20", then: "glass r20"),
    .init(label: "Log Set / Skip / DONE", file: "FocusedDockCapsuleButton", now: "capsule 56", then: "glass r20"),
    .init(label: "Log Set (card)", file: "WorkoutSessionView", now: "r16 6pt lip", then: "glass r20"),
    .init(label: "U ROCK", file: "WorkoutCelebration", now: "green r14", then: "glass r20"),
    .init(label: "Continue", file: "OnboardingView", now: "blue r14 h52", then: "glass r20"),
    .init(label: "Add Set", file: "WorkoutSessionView", now: "gray r10", then: "glass r20"),
    .init(label: "Rest 90s chip", file: "WorkoutSessionView", now: "capsule gray", then: "glass r20"),
    .init(label: "Delete Routine", file: "RoutineFormView", now: "capsule no lip", then: "glass r20"),
    .init(label: "Home play card", file: "HomeViewNew", now: "tile r26", then: "glass tile + play"),
    .init(label: "Expand / minus", file: "cards", now: "plain", then: "Plain"),
  ]
}

/// Proposed unified CTA — catalog only. Matches the glassProminent r20 experiment.
private struct CatalogGlassCTA: View {
  var title: String
  var systemImage: String
  var tint: Color
  var ink: Color
  var action: () -> Void = {}

  var body: some View {
    QSGlassButton(
      title: title,
      systemImage: systemImage,
      tint: tint,
      ink: ink,
      action: action
    )
  }
}

/// Glass tile chrome with a separate play control — catalog only.
private struct CatalogGlassHomeTile: View {
  @State private var lastAction = "Left opens the routine · play starts it"

  @ScaledMetric(relativeTo: .title2) private var iconBox: CGFloat = 64
  @ScaledMetric(relativeTo: .title) private var figureSize: CGFloat = 30
  @ScaledMetric(relativeTo: .largeTitle) private var playSize: CGFloat = 40
  @ScaledMetric(relativeTo: .body) private var tileMinHeight: CGFloat = 108
  @ScaledMetric(relativeTo: .body) private var inset: CGFloat = 16
  @ScaledMetric(relativeTo: .body) private var playHit: CGFloat = 72

  private let radius: CGFloat = 26
  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: radius, style: .continuous)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      tile
      Text(lastAction)
        .font(.caption.weight(.medium))
        .foregroundStyle(.white.opacity(0.55))
    }
  }

  private var tile: some View {
    ZStack(alignment: .trailing) {
      Button {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        lastAction = "Open routine"
      } label: {
        HStack(spacing: 16) {
          Image(systemName: "figure.strengthtraining.traditional")
            .font(.system(size: figureSize, weight: .heavy))
            .frame(width: iconBox, height: iconBox)
            .background(Color.black.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
          VStack(alignment: .leading, spacing: 8) {
            Text("BACK & BICEPS")
              .font(.title2.weight(.black))
              .lineLimit(2)
            Text("NEW")
              .font(.subheadline.weight(.bold))
              .fontDesign(.rounded)
              .opacity(0.7)
          }
          Spacer(minLength: 0)
          Color.clear
            .frame(width: playHit)
        }
        .foregroundStyle(.black)
        .padding(inset)
        .frame(maxWidth: .infinity, minHeight: tileMinHeight, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.roundedRectangle(radius: radius))
      .buttonSizing(.flexible)
      .controlSize(.small)
      .tint(Color.routineGreen)
      .foregroundStyle(.black)
      .accessibilityLabel("Open BACK & BICEPS")

      Button {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        lastAction = "Start workout"
      } label: {
        Image(systemName: "play.circle.fill")
          .font(.system(size: playSize, weight: .regular))
          .symbolRenderingMode(.palette)
          .foregroundStyle(.black, Color.black.opacity(0.10))
          .frame(width: playHit, height: playHit)
          .contentShape(Circle())
      }
      .buttonStyle(TilePressStyle())
      .padding(.trailing, inset)
      .zIndex(1)
      .accessibilityLabel("Start BACK & BICEPS")
    }
    .overlay {
      shape
        .strokeBorder(Color.black.opacity(0.25), lineWidth: 3)
        .allowsHitTesting(false)
    }
    .clipShape(shape)
  }
}

#Preview {
  NavigationStack {
    ButtonCatalogView()
      .environmentObject(HealthKitManager())
  }
}
