import SwiftUI
import UserNotifications
import UIKit

struct SettingsView: View {
  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @AppStorage(AppPreferenceKey.measurementSystem) private var measurementSystemRaw = MeasurementSystem.metric.rawValue
  @AppStorage(AppPreferenceKey.soundEnabled) private var soundEnabled = true
  @AppStorage(AppPreferenceKey.hapticsEnabled) private var hapticsEnabled = true
  @AppStorage(AppPreferenceKey.restNotificationsEnabled) private var restNotificationsEnabled = true
  @AppStorage(AppPreferenceKey.characterEnabled) private var characterEnabled = true
  // @AppStorage(AppPreferenceKey.iCloudSyncEnabled) private var iCloudSyncEnabled = true
  // @ObservedObject private var cloud = CloudSyncService.shared
  @State private var showUnitsSheet = false
  @State private var showImporter = false
  @State private var shareURL: IdentifiedURL?
  @State private var importMessage: String?
  @State private var importError: String?
  @State private var isImportingHealth = false
  @State private var confirmClearHistory = false
  @State private var confirmDeleteRoutines = false

  private var measurementSystem: MeasurementSystem {
    MeasurementSystem(rawValue: measurementSystemRaw) ?? .metric
  }

  var body: some View {
    NavigationStack {
      Form {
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
          // .onChange(of: soundEnabled) { _, _ in CloudPrefsSync.push() }
          Toggle(isOn: $hapticsEnabled) {
            Label("Haptics", systemImage: "iphone.radiowaves.left.and.right")
          }
          // .onChange(of: hapticsEnabled) { _, _ in CloudPrefsSync.push() }
          Toggle(isOn: $restNotificationsEnabled) {
            Label("Rest Timer Alerts", systemImage: "bell.badge.fill")
          }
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
          Toggle(isOn: $characterEnabled) {
            Label("Character", systemImage: "figure.arms.open")
          }
          .onChange(of: characterEnabled) { _, _ in
            PhoneSyncService.shared.pushPreferences()
          }
        } header: {
          Text("Character")
        } footer: {
          Text("Shows the character card on workouts and History, plus the Watch rest character page and rest animation.")
        }

        // Paid Apple Developer: restore iCloud
        // Section {
        //   Toggle(isOn: $iCloudSyncEnabled) {
        //     Label("iCloud Sync", systemImage: "icloud.fill")
        //   }
        //   .onChange(of: iCloudSyncEnabled) { _, enabled in
        //     CloudSyncService.shared.setEnabled(enabled)
        //   }
        //   HStack {
        //     Text("Status")
        //     Spacer()
        //     Text(cloud.status.label)
        //       .foregroundStyle(.secondary)
        //   }
        // } header: {
        //   Text("iCloud")
        // } footer: {
        //   Text("Keeps routines, workout history, and your character backed up. Sign in with the same Apple ID to restore after reinstalling or on a new iPhone.")
        // }

        Section {
          Button {
            exportRoutines()
          } label: {
            Label("Export routines", systemImage: "square.and.arrow.up")
          }
          .disabled(store.routines.isEmpty)

          Button {
            showImporter = true
          } label: {
            Label("Import routines", systemImage: "square.and.arrow.down")
          }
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
              Label("Import from Apple Health", systemImage: "heart.text.square")
              Spacer()
              if isImportingHealth {
                ProgressView()
              }
            }
          }
          .disabled(isImportingHealth || !hkManager.isAvailable)

          Button("Clear workout history", role: .destructive) {
            confirmClearHistory = true
          }
          .disabled(!store.hasTestSessions)
        } header: {
          Text("History")
        } footer: {
          Text("Import Traditional Strength Training workouts from Apple Health into History. Clearing history only removes sessions under 15 minutes (test runs). Workouts 15 minutes or longer stay.")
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
          LabeledContent("Version", value: "1.0")
        }

        Section {
          MakerCard()
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } footer: {
          Text("“In place of the old wants, satisfied by the production of the country, we find new wants, requiring for their satisfaction the products of distant lands and climes. In place of the old local and national seclusion and self-sufficiency, we have intercourse in every direction, universal inter-dependence of nations. Think about it. DO U FEEL ME?”")
        }
      }
      .navigationTitle("Settings")
      .qsLargeTitle()
      .preferredColorScheme(.dark)
      // .onChange(of: measurementSystemRaw) { _, _ in CloudPrefsSync.push() }
      .sheet(isPresented: $showUnitsSheet) {
        UnitsOfMeasureSheet(selectionRaw: $measurementSystemRaw)
          .presentationDetents([.medium])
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
      .alert("Clear workout history?", isPresented: $confirmClearHistory) {
        Button("Clear", role: .destructive) {
          store.clearHistory()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This removes sessions shorter than 15 minutes. Workouts that lasted 15 minutes or more stay in History.")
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
                  .foregroundStyle(selectionRaw == system.rawValue ? Color.brand : .secondary)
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
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .bold()
        }
      }
    }
  }
}

private enum MakerInfo {
  static let name = "Thiago A.M.S."
  static let email = "thiagoams3@gmail.com"
  static let instagramURL = URL(string: "https://www.instagram.com/pizzariadofelix")
  static let illustrationAsset = "MakerIllustration"

  static let lines = [
    "Same as it ever was",
    "I've been designing since the macromedia flash days, pal. Those were the days",
    "DO U READ COMICS? you should"
  ]
}

struct MakerCard: View {
  @State private var lineIndex = 0

  private static let instagramPink = Color(red: 225/255, green: 48/255, blue: 108/255)

  private var hasIllustration: Bool {
    UIImage(named: MakerInfo.illustrationAsset) != nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 14) {
        illustration

        VStack(alignment: .leading, spacing: 6) {
          Text("MADE BY \(MakerInfo.name.uppercased())")
            .font(.system(size: 13, weight: .black))
            .tracking(0.5)
            .foregroundStyle(Color.routineGreen)

          Text("“\(MakerInfo.lines[lineIndex])”")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        RoundedRectangle(cornerRadius: 14)
          .fill(Color.routineGreen.opacity(0.06))
          .onTapGesture { cycleLine() }
          .accessibilityAddTraits(.isButton)
          .accessibilityLabel("Another quote from the maker")
      }
      .clipShape(RoundedRectangle(cornerRadius: 14))

      HStack(spacing: 8) {
        if let mail = URL(string: "mailto:\(MakerInfo.email)?subject=QuickSet") {
          pill(title: "Say hi", icon: "envelope.fill", tint: Color.brand, url: mail)
        }
        if let instagram = MakerInfo.instagramURL {
          pill(title: "Instagram", icon: "camera.fill", tint: Self.instagramPink, url: instagram)
        }
      }
    }
    .padding(.vertical, 4)
  }

  private func cycleLine() {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    withAnimation(.spring(duration: 0.3)) {
      lineIndex = (lineIndex + 1) % MakerInfo.lines.count
    }
  }

  private var illustration: some View {
    Group {
      if hasIllustration {
        Image(MakerInfo.illustrationAsset)
          .resizable()
          .scaledToFill()
      } else {
        VStack(spacing: 4) {
          Image(systemName: "scribble.variable")
            .font(.title3)
          Text("YOUR\nART")
            .font(.system(size: 9, weight: .black))
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.routineGreen.opacity(0.55))
      }
    }
    .frame(width: 84, height: 84)
    .background(Color.routineGreen.opacity(0.08))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .overlay {
      if !hasIllustration {
        RoundedRectangle(cornerRadius: 12)
          .strokeBorder(
            Color.routineGreen.opacity(0.35),
            style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
          )
      }
    }
    .accessibilityLabel("Illustration by the maker")
  }

  private func pill(title: String, icon: String, tint: Color, url: URL) -> some View {
    Link(destination: url) {
      HStack(spacing: 6) {
        Image(systemName: icon)
          .font(.subheadline.bold())
        Text(title)
          .font(.subheadline.bold())
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity)
      .frame(minHeight: 44)
      .background(tint, in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}

#Preview {
  SettingsView()
    .environment(WorkoutStore())
    .environmentObject(HealthKitManager())
}
