import SwiftUI
import UserNotifications
import UIKit

struct SettingsView: View {
  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @AppStorage(AppPreferenceKey.workoutSessionStyle) private var workoutSessionStyleRaw = WorkoutSessionStyle.bensoleta.rawValue
  @AppStorage(AppPreferenceKey.soundEnabled) private var soundEnabled = true
  @AppStorage(AppPreferenceKey.hapticsEnabled) private var hapticsEnabled = true
  @AppStorage(AppPreferenceKey.restNotificationsEnabled) private var restNotificationsEnabled = true
  @AppStorage(AppPreferenceKey.intelligentRestEnabled) private var intelligentRestEnabled = false
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var fakeHeartZones = false
  @AppStorage(AppPreferenceKey.debugEvolutionStage) private var debugEvolutionStage: Int?
  @State private var showsEvolutionScene = false
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
  @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0
  @AppStorage(AppPreferenceKey.iCloudSyncEnabled) private var iCloudSyncEnabled = true
  @ObservedObject private var cloud = CloudSyncService.shared
  @State private var showsEvolution = false
  @State private var showsRestGuide = false
  @State private var showCharacterEditor = false
  @State private var showHealthPermissions = false
  @Environment(\.scenePhase) private var scenePhase

  private var workoutSessionStyle: WorkoutSessionStyle {
    WorkoutSessionStyle(rawValue: workoutSessionStyleRaw) ?? .bensoleta
  }

  private func settingsActionLabel(_ title: String, systemImage: String) -> some View {
    Label {
      Text(title)
        .foregroundStyle(.white)
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(.white)
    }
  }

  private var goalRoutine: WorkoutRoutine? {
    store.routines
      .filter { $0.lastSessionDate != nil }
      .max(by: { ($0.lastSessionDate ?? .distantPast) < ($1.lastSessionDate ?? .distantPast) })
      ?? store.routines.first
  }

  private var suggestedMonthlySetGoal: Int {
    CharacterDefaults.suggestedMonthlySetGoal(setsPerSession: goalRoutine?.targetSetsPerSession ?? 0)
  }

  private var monthlySetGoal: Int {
    monthlySetGoalOverride > 0 ? monthlySetGoalOverride : suggestedMonthlySetGoal
  }

  /// Only when iCloud needs something from the person.
  private var cloudProblem: String? {
    switch cloud.status {
    case .unavailable, .error: cloud.status.label
    case .off, .syncing, .synced: nil
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SettingsStage(
            name: characterName,
            catchphrase: characterCatchphrase,
            monthlySetGoal: monthlySetGoal,
            onShowEvolution: { showsEvolution = true }
          )
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
        }
        // Edge to edge, so the lockers slide off the screen and not off a card.
        .listSectionMargins(.horizontal, 0)
        .listSectionSeparator(.hidden)

        Section {
          Picker(selection: $measurementSystemRaw) {
            Text("Kilograms").tag(MeasurementSystem.metric.rawValue)
            Text("Pounds").tag(MeasurementSystem.imperial.rawValue)
          } label: {
            Label("Units", systemImage: "ruler")
          }
          .onChange(of: measurementSystemRaw) { _, _ in CloudPrefsSync.push() }
          Picker(selection: $workoutSessionStyleRaw) {
            ForEach(WorkoutSessionStyle.allCases) { style in
              Text(style.title).tag(style.rawValue)
            }
          } label: {
            Label("Layout", systemImage: "rectangle.split.2x1")
          }
          .onChange(of: workoutSessionStyleRaw) { _, _ in
            #if DEBUG
            WorkoutStageLayout.clearSelection()
            #endif
            CloudPrefsSync.push()
          }
        } header: {
          Text("Workouts")
        } footer: {
          Text(workoutSessionStyle.subtitle)
        }

        Section {
          Toggle(isOn: $soundEnabled) {
            Label("Sound", systemImage: "speaker.wave.2.fill")
          }
          .tint(.green)
          .onChange(of: soundEnabled) { _, _ in CloudPrefsSync.push() }
          Toggle(isOn: $hapticsEnabled) {
            Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
          }
          .tint(.green)
          .onChange(of: hapticsEnabled) { _, _ in CloudPrefsSync.push() }
          Toggle(isOn: $restNotificationsEnabled) {
            Label("Rest Timer Alerts", systemImage: "bell.badge.fill")
          }
          .tint(.green)
          .onChange(of: restNotificationsEnabled) { _, enabled in
            if !enabled {
              UNUserNotificationCenter.current()
                .removePendingNotificationRequests(withIdentifiers: ["qs.rest.timer.done"])
            }
          }
        } header: {
          Text("Sound & Alerts")
        } footer: {
          Text("Alerts tell you when a rest ends and the app is in the background.")
        }

        Section {
          Toggle(isOn: $intelligentRestEnabled) {
            Label("Intelligent Rest", systemImage: "waveform.path.ecg")
          }
          .tint(.green)
          .onChange(of: intelligentRestEnabled) { _, _ in
            CloudPrefsSync.push()
            PhoneSyncService.shared.pushPreferences()
          }
        } footer: {
          Text("The Watch follows your heart instead of a countdown. Best for big lifts, drop sets and supersets. [Learn more…](quickset:rest-guide)")
            .tint(.stageYellow)
            .environment(\.openURL, OpenURLAction { _ in
              showsRestGuide = true
              return .handled
            })
        }

        Section {
          Button(action: { showHealthPermissions = true }) {
            HStack {
              Label("Apple Health", systemImage: "heart.fill")
              Spacer()
              Text(hkManager.isWorkoutSharingAuthorized ? "Connected" : "Not connected")
                .foregroundStyle(.secondary)
              Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
            }
          }
          .foregroundStyle(.primary)
          Toggle(isOn: $iCloudSyncEnabled) {
            Label {
              Text("iCloud Sync")
              if let cloudProblem {
                Text(cloudProblem)
              }
            } icon: {
              Image(systemName: "icloud.fill")
            }
          }
          .tint(.green)
          .onChange(of: iCloudSyncEnabled) { _, enabled in
            CloudSyncService.shared.setEnabled(enabled)
          }
          NavigationLink {
            RoutinesHistoryPage()
          } label: {
            Label("Routines & History", systemImage: "folder.fill")
          }
        } header: {
          Text("Health & Data")
        } footer: {
          Text("iCloud keeps your routines, history and character backed up. Use the same Apple ID to get them back on a new iPhone.")
        }

        Section("About") {
          LabeledContent("Version", value: "1.5")
          NavigationLink("Privacy Policy") {
            PrivacyPolicyView()
          }
        }

        #if DEBUG
        Section {
          Toggle(isOn: $fakeHeartZones) {
            Label("Fake heart zones", systemImage: "waveform.path.ecg.rectangle")
          }
          .tint(.green)
          .onChange(of: fakeHeartZones) { _, enabled in
            if !enabled { hkManager.clearDebugHeartRateZone() }
            // The Watch fakes its own BPM with the same switch — it owns the
            // workout session, so this is what makes the rest detection testable.
            PhoneSyncService.shared.pushPreferences()
          }
          Picker(selection: $debugEvolutionStage) {
            Text("Earned").tag(Int?.none)
            ForEach(EvolutionStage.allCases) { stage in
              Text(stage.title.capitalized).tag(Int?.some(stage.rawValue))
            }
          } label: {
            settingsActionLabel("Evolution stage", systemImage: "figure.strengthtraining.traditional")
          }
          .onChange(of: debugEvolutionStage) { _, _ in
            PhoneSyncService.shared.pushPreferences()
          }
          Button {
            showsEvolutionScene = true
          } label: {
            settingsActionLabel("Play evolution scene", systemImage: "sparkles")
          }
          .fullScreenCover(isPresented: $showsEvolutionScene) {
            // Into the stage picked above, or into Ham when that is Chicken.
            let to = max(1, EvolutionStage.current.rawValue)
            EvolutionScene(change: .init(
              from: EvolutionStage(rawValue: to - 1) ?? .chicken,
              to: EvolutionStage(rawValue: to) ?? .ham
            )) { showsEvolutionScene = false }
          }
          NavigationLink {
            ButtonCatalogView()
          } label: {
            settingsActionLabel("Button lab", systemImage: "hand.tap")
          }
          .listRowSeparator(.visible)
          NavigationLink {
            WorkoutLayoutLabView()
          } label: {
            settingsActionLabel("Workout layouts", systemImage: "rectangle.3.group")
          }
          NavigationLink {
            FreakPackLabView()
          } label: {
            settingsActionLabel("Card Lab", systemImage: "slider.horizontal.3")
          }
          NavigationLink {
            OnboardingDemoLabView()
          } label: {
            settingsActionLabel("Onboarding demo", systemImage: "play.rectangle.fill")
          }
        } header: {
          Text("Developer")
        } footer: {
          Text("Fake heart zones: in a workout, tap the BPM or the zone to climb Z1…Z5 (one more tap returns to the live sensor), and press and hold to walk back down. The Watch follows this switch, so Intelligent Rest can be walked through without lifting.")
        }
        #endif

        Section {
          MakerCard()
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
        }
      }
      .contentMargins(.top, 0, for: .scrollContent)
      .navigationTitle("Settings")
      .toolbarTitleDisplayMode(.inlineLarge)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Edit character", systemImage: "pencil") { showCharacterEditor = true }
        }
      }
      .navigationDestination(isPresented: $showsEvolution) {
        EvolutionPage(name: characterName)
      }
      .preferredColorScheme(.dark)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .background { LightStatusBar() }
      .onAppear {
        StatusBarAppearance.refresh()
        hkManager.refreshSharingAuthorization()
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active {
          hkManager.refreshSharingAuthorization()
        }
      }
      .alert("Apple Health", isPresented: $showHealthPermissions) {
        Button("OK", role: .cancel) {}
      } message: {
        Text("You can manage your Apple Health permissions in Settings > Apps > Health > Data Access & Devices > QuickSet.")
      }
      .sheet(isPresented: $showsRestGuide) {
        RestGuideSheet()
          .presentationDetents([.medium, .large])
      }
      .sheet(isPresented: $showCharacterEditor) {
        CharacterEditSheet(
          name: $characterName,
          catchphrase: $characterCatchphrase,
          monthlySetGoalOverride: $monthlySetGoalOverride,
          suggestedGoal: suggestedMonthlySetGoal,
          suggestedRoutineName: goalRoutine?.name,
          suggestedSetsPerSession: goalRoutine?.targetSetsPerSession ?? 0
        )
      }
    }
  }
}

/// How Intelligent Rest reads a workout, one step per row.
private struct RestGuideSheet: View {
  @Environment(\.dismiss) private var dismiss

  private static let steps = [
    "Finish your set and tap Log Set. The rest starts with no countdown.",
    "Your heart slows down. The Watch follows it, zone by zone.",
    "Back in zone 1, the Watch buzzes you. Time to lift.",
    "If a set never takes you out of zone 1, the regular countdown takes over after 30 seconds.",
    "Warmup sets always use the countdown.",
    "Go now ends the rest early. After three minutes it ends anyway, unless you planned a longer one.",
  ]

  var body: some View {
    NavigationStack {
      List(Self.steps, id: \.self) { Text($0) }
        .navigationTitle("Intelligent Rest")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { dismiss() }
          }
        }
    }
    .preferredColorScheme(.dark)
  }
}

private enum MakerInfo {
  static let name = "Thiago A.M.S."
  static let role = "Artist & UX designer"
  static let bio = "I make zines. SPREAD THE WORD: READ COMICS, BE AWESOME."
  static let email = "thiagoams3@gmail.com"
  static let instagramURL = URL(string: "https://www.instagram.com/pizzariadofelix")
  static let portraitAsset = "MakerPortrait"
  static let placeholders = Array(repeating: "TEXT TO BE WRITTEN", count: 7)
}

struct MakerCard: View {
  @State private var didCopyEmail = false

  private static let instagramPink = Color(red: 225/255, green: 48/255, blue: 108/255)
  private static let card = Color(white: 0.11)
  private static let chip = Color(white: 0.18)

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("WHO MADE\nTHIS FUCKING\nSICKO ASS\nAPP?!")
        .font(.system(size: 34, weight: .black))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      Text("Hope you like this thing.")
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(.white)

      VStack(alignment: .leading, spacing: 2) {
        ForEach(MakerInfo.placeholders.indices, id: \.self) { index in
          Text(MakerInfo.placeholders[index])
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(.white.opacity(0.85))
        }
      }

      Text("Do you have feedback? Message me!\nIf I beat anxiety, I’ll reply it.")
        .font(.system(size: 16, weight: .regular))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)

      Button(action: copyEmail) {
        HStack(spacing: 10) {
          Text(MakerInfo.email)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text("|")
            .foregroundStyle(.white.opacity(0.35))
          Image(systemName: didCopyEmail ? "checkmark" : "doc.on.doc")
          Text(didCopyEmail ? "Copied" : "Copy E-mail")
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white.opacity(0.9))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Self.chip, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(didCopyEmail ? "Email copied" : "Copy email")

      HStack(alignment: .center, spacing: 12) {
        Image(MakerInfo.portraitAsset)
          .resizable()
          .scaledToFill()
          .frame(width: 92, height: 92)
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          .accessibilityLabel("Photo of \(MakerInfo.name)")

        VStack(alignment: .leading, spacing: 2) {
          Text(MakerInfo.name)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
          Text(MakerInfo.role)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
          Text(MakerInfo.bio)
            .font(.system(size: 14, weight: .regular))
            .italic()
            .foregroundStyle(.white.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
        }
      }

      HStack(spacing: 16) {
        if let mail = URL(string: "mailto:\(MakerInfo.email)?subject=QuickSet") {
          actionLink(title: "Say hi", icon: "envelope.fill", tint: Color.brand, url: mail)
        }
        if let instagram = MakerInfo.instagramURL {
          actionLink(title: "Instagram", icon: "camera.fill", tint: Self.instagramPink, url: instagram)
        }
      }
    }
    .padding(20)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Self.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
  }

  private func copyEmail() {
    UIPasteboard.general.string = MakerInfo.email
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    didCopyEmail = true
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(1.5))
      didCopyEmail = false
    }
  }

  private func actionLink(title: String, icon: String, tint: Color, url: URL) -> some View {
    Link(destination: url) {
      HStack(spacing: 6) {
        Image(systemName: icon)
          .font(.subheadline.bold())
        Text(title)
          .font(.subheadline.bold())
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .frame(minHeight: 48)
      .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    .buttonStyle(.plain)
  }
}

private struct PrivacyPolicyView: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text("Privacy Policy")
          .font(.largeTitle.bold())
        Text("Updated October 7, 2026")
          .foregroundStyle(.secondary)
        policy("What QuickSet is", "QuickSet is a workout app for iPhone and Apple Watch. It logs sets, rest timers, and routines on your devices.")
        policy("Health", "With your permission, QuickSet reads and saves workouts, heart rate, resting heart rate, active calories, and date of birth through Apple Health. This is used to record the session, show history, and color heart-rate zones. QuickSet does not send this data to a server.")
        policy("iCloud", "If iCloud Sync is on, routines, workout history, and your character are stored in your personal iCloud. That copy is yours. QuickSet cannot read it.")
        policy("Apple Music", "If you put a song on a share card, QuickSet can read what you recently played in Apple Music. The title is only used on that card.")
        policy("Notifications", "Rest timer alerts are local notifications on your device. QuickSet does not run a notification server.")
        policy("What we don’t do", "QuickSet does not track you, show ads, sell data, or ask you to make an account.")
        policy("Your choices", "You can turn off Health access in Settings > Apps > Health > Data Access & Devices > QuickSet. You can turn off iCloud Sync and Rest Timer Alerts inside QuickSet. Deleting the app removes its on-device data. Your Apple Health records stay unless you delete them in the Health app.")
        policy("Contact", "Thiago A.M.S. — thiagoams3@gmail.com")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(24)
    }
    .background(Color(red: 10 / 255, green: 11 / 255, blue: 14 / 255).ignoresSafeArea())
    .navigationTitle("Privacy Policy")
    .navigationBarTitleDisplayMode(.inline)
    .preferredColorScheme(.dark)
  }

  private func policy(_ title: String, _ body: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.title3.bold())
      Text(body)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

#Preview {
  SettingsView()
    .environment(WorkoutStore())
    .environmentObject(HealthKitManager())
}
