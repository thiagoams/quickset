import SwiftUI
import UserNotifications
import UIKit

struct SettingsView: View {
  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @AppStorage(AppPreferenceKey.workoutSessionStyle) private var workoutSessionStyleRaw = WorkoutSessionStyle.cards.rawValue
  @AppStorage(AppPreferenceKey.soundEnabled) private var soundEnabled = true
  @AppStorage(AppPreferenceKey.hapticsEnabled) private var hapticsEnabled = true
  @AppStorage(AppPreferenceKey.restNotificationsEnabled) private var restNotificationsEnabled = true
  @AppStorage(AppPreferenceKey.intelligentRestEnabled) private var intelligentRestEnabled = false
  @AppStorage(HeartRateZoneDebug.cyclingStorageKey) private var fakeHeartZones = false
  @AppStorage(AppPreferenceKey.characterName) private var characterName = CharacterDefaults.name
  @AppStorage(AppPreferenceKey.characterCatchphrase) private var characterCatchphrase = CharacterDefaults.catchphrase
  @AppStorage(AppPreferenceKey.characterMonthlySetGoal) private var monthlySetGoalOverride = 0
  @AppStorage(AppPreferenceKey.iCloudSyncEnabled) private var iCloudSyncEnabled = true
  @ObservedObject private var cloud = CloudSyncService.shared
  @State private var showUnitsSheet = false
  @State private var showImporter = false
  @State private var shareURL: IdentifiedURL?
  @State private var importMessage: String?
  @State private var importError: String?
  @State private var isImportingHealth = false
  @State private var confirmClearHistory = false
  @State private var confirmDeleteRoutines = false
  @State private var showCharacterEditor = false
  @State private var showHealthPermissions = false
  @Environment(\.scenePhase) private var scenePhase

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  private var workoutSessionStyle: WorkoutSessionStyle {
    WorkoutSessionStyle(rawValue: workoutSessionStyleRaw) ?? .cards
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

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SettingsCharacterCard(
            name: characterName,
            catchphrase: characterCatchphrase,
            monthlySetGoal: monthlySetGoal,
            onEdit: { showCharacterEditor = true }
          )
          .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
          .listRowBackground(Color.clear)
        }

        Section {
          FreakPackCarousel(name: characterName)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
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
          Text("Fake heart zones: in a workout, tap the BPM or the zone to climb Z1…Z5 (one more tap returns to the live sensor), and press and hold to walk back down. The Watch follows this switch, so the rest detection can be walked through without lifting.")
        }
        #endif

        Section {
          Picker(selection: $workoutSessionStyleRaw) {
            ForEach(WorkoutSessionStyle.allCases) { style in
              Text(style.title).tag(style.rawValue)
            }
          } label: {
            Label("Workout layout", systemImage: "rectangle.split.2x1")
          }
          .onChange(of: workoutSessionStyleRaw) { _, _ in
            #if DEBUG
            WorkoutStageLayout.clearSelection()
            #endif
            CloudPrefsSync.push()
          }
        } footer: {
          Text(workoutSessionStyle.subtitle)
        }

        Section {
          Button {
            showUnitsSheet = true
          } label: {
            HStack {
              Label("Units of Measure", systemImage: "ruler")
              Spacer()
              Text(measurementSystem.title)
                .foregroundStyle(.secondary)
              Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
            }
          }
          .foregroundStyle(.primary)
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
          Text("Sound and haptics play in-app. Rest timer alerts notify you when a rest finishes in the background.")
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
          Text("The Watch follows your heart instead of a countdown. Fifteen seconds in zone 3 starts a set. When your heart falls off the peak, the rest begins, and once you are back in zone 1 the set is logged and the Watch buzzes you. Go now skips the wait. If zone 1 takes longer than three minutes, the set is logged anyway. Log Set still works, with the regular rest timer.")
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
        }

        Section {
          Toggle(isOn: $iCloudSyncEnabled) {
            Label("iCloud Sync", systemImage: "icloud.fill")
          }
          .tint(.green)
          .onChange(of: iCloudSyncEnabled) { _, enabled in
            CloudSyncService.shared.setEnabled(enabled)
          }
          HStack {
            Text("Status")
            Spacer()
            Text(cloud.status.label)
              .foregroundStyle(.secondary)
          }
        } header: {
          Text("iCloud")
        } footer: {
          Text("Keeps routines, workout history, and your character backed up. Sign in with the same Apple ID to restore after reinstalling or on a new iPhone.")
        }

        Section {
          Button {
            exportRoutines()
          } label: {
            settingsActionLabel("Export routines", systemImage: "square.and.arrow.up")
          }
          .buttonStyle(.plain)
          .disabled(store.routines.isEmpty)

          Button {
            showImporter = true
          } label: {
            settingsActionLabel("Import routines", systemImage: "square.and.arrow.down")
          }
          .buttonStyle(.plain)
        } header: {
          Text("Routines")
        } footer: {
          Text("CSV with columns routine, exercise, sets, reps, kg, rest. Same routine name updates that workout; new names are added.")
        }

        Section {
          Button {
            Task { await importHealthHistory() }
          } label: {
            HStack {
              settingsActionLabel("Import from Apple Health", systemImage: "heart.text.square")
              Spacer()
              if isImportingHealth {
                ProgressView()
              }
            }
          }
          .buttonStyle(.plain)
          .disabled(isImportingHealth || !hkManager.isAvailable)

          Button("Delete workouts", role: .destructive) {
            confirmClearHistory = true
          }
          .disabled(store.sessions.isEmpty)
        } header: {
          Text("History")
        } footer: {
          Text("Import Traditional Strength Training workouts from Apple Health into History. Deleting workouts removes them from this iPhone only. An in-progress workout stays, and Apple Health is not changed.")
        }

        Section {
          Button("Delete all routines", role: .destructive) {
            confirmDeleteRoutines = true
          }
          .disabled(store.routines.isEmpty && !store.hasTestSessions)
        } header: {
          Text("Data")
        } footer: {
          Text("Deletes every routine and test sessions under 15 minutes. Workouts 15 minutes or longer stay in History.")
        }

        Section("About") {
          LabeledContent("Version", value: "1.5")
          NavigationLink {
            PrivacyPolicyView()
          } label: {
            Label("Privacy Policy", systemImage: "hand.raised.fill")
          }
        }

        Section {
          MakerCard()
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
        }
      }
      .navigationTitle("Settings")
      .qsLargeTitle()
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
      .onChange(of: measurementSystemRaw) { _, _ in CloudPrefsSync.push() }
      .alert("Apple Health", isPresented: $showHealthPermissions) {
        Button("OK", role: .cancel) {}
      } message: {
        Text("You can manage your Apple Health permissions in Settings > Apps > Health > Data Access & Devices > QuickSet.")
      }
      .sheet(isPresented: $showUnitsSheet) {
        UnitsOfMeasureSheet(selectionRaw: $measurementSystemRaw)
          .presentationDetents([.medium])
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
      .sheet(item: $shareURL) { item in
        ActivityShareSheet(items: [item.url])
          .presentationDetents([.medium])
      }
      .fileImporter(
        isPresented: $showImporter,
        allowedContentTypes: [.commaSeparatedText, .plainText, .utf8PlainText]
      ) { result in
        importRoutines(from: result)
      }
      .alert("Routines imported", isPresented: Binding(
        get: { importMessage != nil },
        set: { if !$0 { importMessage = nil } }
      )) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(importMessage ?? "")
      }
      .alert("Couldn’t import", isPresented: Binding(
        get: { importError != nil },
        set: { if !$0 { importError = nil } }
      )) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(importError ?? "")
      }
      .confirmationDialog("Delete workouts", isPresented: $confirmClearHistory, titleVisibility: .visible) {
        Button("Today", role: .destructive) {
          store.deleteSessions(startedOnOrAfter: Calendar.current.startOfDay(for: Date()))
        }
        Button("This week", role: .destructive) {
          let start = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start
            ?? Calendar.current.startOfDay(for: Date())
          store.deleteSessions(startedOnOrAfter: start)
        }
        Button("This month", role: .destructive) {
          let start = Calendar.current.dateInterval(of: .month, for: Date())?.start
            ?? Calendar.current.startOfDay(for: Date())
          store.deleteSessions(startedOnOrAfter: start)
        }
        Button("Everything", role: .destructive) {
          store.deleteSessions(startedOnOrAfter: nil)
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("Removes those workouts from History on this iPhone. An in-progress workout stays. Apple Health is not changed.")
      }
      .alert("Delete all routines?", isPresented: $confirmDeleteRoutines) {
        Button("Delete", role: .destructive) {
          store.deleteAllRoutines()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This deletes every routine and any session shorter than 15 minutes. Workouts that lasted 15 minutes or more stay in History.")
      }
    }
  }

  private func importHealthHistory() async {
    guard !isImportingHealth else { return }
    isImportingHealth = true
    defer { isImportingHealth = false }
    if !hkManager.isWorkoutSharingAuthorized {
      await hkManager.requestAuthorization()
      guard hkManager.isWorkoutSharingAuthorized else {
        openHealthAppAccess()
        return
      }
    }
    do {
      let raw = try await hkManager.fetchTraditionalStrengthSessions()
      let incoming = await hkManager.enrichSessionsWithCalories(raw)
      let added = store.importHealthSessions(incoming)
      if added == 0 {
        importMessage = incoming.isEmpty
          ? "No Traditional Strength Training workouts found in Apple Health."
          : "Nothing new to import — everything is already in History."
      } else {
        importMessage = added == 1
          ? "Imported 1 workout into History."
          : "Imported \(added) workouts into History."
      }
    } catch {
      importError = error.localizedDescription
    }
  }

  /// Health permissions live under Settings → Apps → Health → Data Access & Devices,
  /// not on this app's own Settings page.
  private func openHealthAppAccess() {
    let candidates = [
      "settings-navigation://com.apple.Settings.Apps/com.apple.Health/SOURCES_ITEM",
      "x-apple-health://",
    ].compactMap(URL.init(string:))
    openFirstAvailable(candidates)
  }

  private func openFirstAvailable(_ urls: [URL], index: Int = 0) {
    guard urls.indices.contains(index) else { return }
    UIApplication.shared.open(urls[index], options: [:]) { opened in
      if !opened {
        self.openFirstAvailable(urls, index: index + 1)
      }
    }
  }

  private func exportRoutines() {
    do {
      let url = try RoutineCSV.writeTemporaryFile(from: store.routines)
      shareURL = IdentifiedURL(url: url)
    } catch {
      importError = error.localizedDescription
    }
  }

  private func importRoutines(from result: Result<URL, Error>) {
    switch result {
    case .failure(let error):
      importError = error.localizedDescription
    case .success(let url):
      let accessed = url.startAccessingSecurityScopedResource()
      defer { if accessed { url.stopAccessingSecurityScopedResource() } }
      do {
        let text: String
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
          text = utf8
        } else {
          text = try String(contentsOf: url, encoding: .isoLatin1)
        }
        let incoming = try RoutineCSV.parse(text)
        store.importRoutines(incoming)
        let names = incoming.map(\.name).joined(separator: ", ")
        importMessage = incoming.count == 1
          ? "Updated \(names)."
          : "Imported \(incoming.count) routines: \(names)."
      } catch {
        importError = error.localizedDescription
      }
    }
  }
}

private struct IdentifiedURL: Identifiable {
  let id = UUID()
  let url: URL
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
  var items: [Any]

  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }

  func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct UnitsOfMeasureSheet: View {
  @Binding var selectionRaw: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(MeasurementSystem.allCases) { system in
            Button {
              selectionRaw = system.rawValue
            } label: {
              HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                  Text(system.title)
                    .foregroundStyle(.primary)
                  Text(system.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: selectionRaw == system.rawValue ? "checkmark.circle.fill" : "circle")
                  .font(.title3)
                  .foregroundStyle(selectionRaw == system.rawValue ? Color.white : .secondary)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        } footer: {
          Text("Weights are stored in kilograms and converted for display.")
        }
      }
      .navigationTitle("Units of Measure")
      .navigationBarTitleDisplayMode(.inline)
      .tint(.white)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
            .foregroundStyle(.white)
        }
      }
    }
  }
}

private struct SettingsCharacterCard: View {
  var name: String
  var catchphrase: String
  var monthlySetGoal: Int
  var onEdit: () -> Void

  private struct Stage {
    var title: String
    var locked: Bool
  }

  private static let stages = [
    Stage(title: "CHICKEN", locked: false),
    Stage(title: "600 SETS", locked: true),
    Stage(title: "1200 SETS", locked: true),
  ]
  private static let card = Color(white: 0.16)
  private static let avatarYellow = Color(red: 251 / 255, green: 251 / 255, blue: 1 / 255)
  private static let stageYellow = Color(red: 1, green: 0.90, blue: 0.12)
  private static let phraseOrange = Color(red: 0.93, green: 0.42, blue: 0.05)
  private static let reactionGIF = "SettingsCharacterTap"

  @State private var playingReaction = false
  @State private var reactionID = 0
  @State private var reactionTask: Task<Void, Never>?
  @State private var shiningIndex: Int?
  @State private var shine: CGFloat = 0
  @State private var shineTask: Task<Void, Never>?
  @State private var reactionFeedback = UIImpactFeedbackGenerator(style: .medium)

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      profile
      Rectangle()
        .fill(Color.white.opacity(0.12))
        .frame(height: 1)
      evolution
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Self.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay(alignment: .topTrailing) { pencil }
    .buttonStyle(.plain)
    .task {
      // Warm the GIF cache and prepare haptic so first tap has no latency.
      reactionFeedback.prepare()
      await prewarmCharacterGIFs(["SettingsCharacter", Self.reactionGIF])
    }
  }

  private var profile: some View {
    HStack(alignment: .center, spacing: 16) {
      Button(action: playReaction) {
        avatar
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Poke \(displayName)")

      Button(action: onEdit) {
        VStack(alignment: .leading, spacing: 6) {
          Text(displayName)
            .font(.system(size: 28, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.trailing, 40)
          Text(displayPhrase)
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Self.phraseOrange, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
          VStack(alignment: .leading, spacing: 1) {
            Text("Goal")
              .font(.system(size: 15, weight: .bold, design: .rounded))
              .foregroundStyle(.white.opacity(0.45))
            Text("\(monthlySetGoal) sets/month")
              .font(.system(size: 20, weight: .bold, design: .rounded))
              .foregroundStyle(.white)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Edit \(displayName)")
    }
  }

  private var pencil: some View {
    Button(action: onEdit) {
      Image(systemName: "pencil")
        .font(.system(size: 22, weight: .regular))
        .foregroundStyle(.white)
        .frame(width: 32, height: 32)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Edit \(displayName)")
    .padding(.top, 12)
    .padding(.trailing, 14)
  }

  private var evolution: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Evolution")
        .font(.system(size: 22, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)

      HStack(alignment: .bottom, spacing: 0) {
        ForEach(Self.stages.indices, id: \.self) { index in
          if index > 0 {
            dashedConnector
          }
          stageColumn(index)
        }
      }
    }
  }

  private func playReaction() {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      reactionFeedback.impactOccurred()
      reactionFeedback.prepare()  // ready for next tap
    }
    reactionTask?.cancel()
    reactionID += 1
    playingReaction = true
    let token = reactionID
    reactionTask = Task { @MainActor in
      let duration = await characterGIFDuration(named: Self.reactionGIF)
      guard !Task.isCancelled, token == reactionID else { return }
      try? await Task.sleep(for: .seconds(duration))
      guard !Task.isCancelled, token == reactionID else { return }
      playingReaction = false
    }
  }

  /// Same yellow square as Home, cropped so the character sits in it.
  private var avatar: some View {
    Color.clear
      .frame(width: 118, height: 96)
      .overlay {
          ZStack(alignment: .center) {
          RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Self.avatarYellow)
            .frame(width: 104, height: 80)
             .offset(y: 0)
          Group {
            if playingReaction {
              CharacterGIFArt(name: Self.reactionGIF, fit: true)
                .id(reactionID)
            } else {
              CharacterGIFArt(name: "SettingsCharacter", fit: true)
            }
          }
          .frame(width: 116, height: 144)
          .offset(y: -12)
         
        }
          .frame(width: 118, height: 106, alignment: .center)
      
      }
      .accessibilityHidden(true)
  }

  private var displayName: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = trimmed.isEmpty ? CharacterDefaults.name : trimmed
    let letters = raw.filter(\.isLetter)
    if !letters.isEmpty, letters.allSatisfy(\.isUppercase) {
      return raw.lowercased().capitalized
    }
    return raw
  }

  private var displayPhrase: String {
    let trimmed = catchphrase.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = trimmed.isEmpty ? CharacterDefaults.catchphrase : trimmed
    return raw.uppercased()
  }

  private var dashedConnector: some View {
    Rectangle()
      .fill(.clear)
      .frame(width: 18, height: 2)
      .overlay {
        Path { path in
          path.move(to: CGPoint(x: 0, y: 1))
          path.addLine(to: CGPoint(x: 18, y: 1))
        }
        .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
      }
      .padding(.bottom, 12)
  }

  private func stageColumn(_ index: Int) -> some View {
    Button {
      pulse(index)
    } label: {
      VStack(spacing: 10) {
        figure(Self.stages[index])
          .frame(maxWidth: .infinity)
          .frame(height: 112, alignment: .bottom)
        tag(index)
      }
    }
    .buttonStyle(.plain)
    .frame(maxWidth: .infinity)
    .accessibilityLabel(Self.stages[index].title)
  }

  @ViewBuilder
  private func figure(_ stage: Stage) -> some View {
    if stage.locked {
      Image("EvolutionSilhouette")
        .resizable()
        .scaledToFit()
        .frame(maxHeight: 100)
        .overlay {
          Image("EvolutionLock")
            .resizable()
            .scaledToFit()
            .frame(width: 34, height: 34)
        }
    } else {
      CharacterGIFArt(name: "EvolutionChicken", fit: true)
        .frame(maxHeight: 84)
    }
  }

  private func tag(_ index: Int) -> some View {
    let stage = Self.stages[index]
    let amount = shiningIndex == index ? shine : 0
    return Text(stage.title)
      .font(.system(size: 12, weight: .black, design: .rounded))
      .foregroundStyle(.black)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(stage.locked ? Color.white : Self.stageYellow, in: Capsule())
      .overlay {
        Capsule()
          .fill(
            LinearGradient(
              colors: [.white.opacity(0), .white.opacity(0.9 * amount), .white.opacity(0)],
              startPoint: .leading,
              endPoint: .trailing
            )
          )
          .offset(x: (amount * 2 - 1) * 36)
          .allowsHitTesting(false)
      }
      .clipShape(Capsule())
      .scaleEffect(1 + 0.04 * amount)
  }

  private func pulse(_ index: Int) {
    let hapticsOn = UserDefaults.standard.object(forKey: AppPreferenceKey.hapticsEnabled) as? Bool ?? true
    if hapticsOn {
      let impact = UIImpactFeedbackGenerator(style: .soft)
      impact.prepare()
      impact.impactOccurred(intensity: 0.9)
    }
    shineTask?.cancel()
    shiningIndex = index
    shine = 0
    withAnimation(.easeOut(duration: 0.28)) {
      shine = 1
    }
    shineTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(280))
      guard !Task.isCancelled else { return }
      withAnimation(.easeIn(duration: 0.45)) {
        shine = 0
      }
    }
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
