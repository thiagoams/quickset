import SwiftUI
import UIKit

/// Settings > Routines & History. Moving data in and out, and deleting it.
struct RoutinesHistoryPage: View {
  @Environment(WorkoutStore.self) private var store
  @EnvironmentObject private var hkManager: HealthKitManager
  @State private var showImporter = false
  @State private var shareURL: IdentifiedURL?
  @State private var importMessage: String?
  @State private var importError: String?
  @State private var isImportingHealth = false
  @State private var confirmClearHistory = false
  @State private var confirmDeleteRoutines = false

  var body: some View {
    Form {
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

        Button("Delete workouts", role: .destructive) {
          confirmClearHistory = true
        }
        .disabled(store.sessions.isEmpty)
        .confirmationDialog("Delete workouts", isPresented: $confirmClearHistory, titleVisibility: .visible) {
          Button("Today", role: .destructive) {
            store.deleteSessions(startedOnOrAfter: Calendar.current.startOfDay(for: Date()))
          }
          Button("This week", role: .destructive) { deleteSessions(inCurrent: .weekOfYear) }
          Button("This month", role: .destructive) { deleteSessions(inCurrent: .month) }
          Button("Everything", role: .destructive) {
            store.deleteSessions(startedOnOrAfter: nil)
          }
          Button("Cancel", role: .cancel) {}
        } message: {
          Text("Removes those workouts from History on this iPhone. An in-progress workout stays. Apple Health is not changed.")
        }
      } header: {
        Text("History")
      } footer: {
        Text("Imports Traditional Strength Training workouts. Deleting removes them from this iPhone only. Apple Health is not changed.")
      }

      Section {
        Button("Delete all routines", role: .destructive) {
          confirmDeleteRoutines = true
        }
        .disabled(store.routines.isEmpty && !store.hasTestSessions)
      } footer: {
        Text("Also deletes test sessions under 15 minutes. Longer workouts stay in History.")
      }
    }
    .navigationTitle("Routines & History")
    .navigationBarTitleDisplayMode(.inline)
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
    .alert("Import finished", isPresented: Binding(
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
    .alert("Delete all routines?", isPresented: $confirmDeleteRoutines) {
      Button("Delete", role: .destructive) {
        store.deleteAllRoutines()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This deletes every routine and any session shorter than 15 minutes. Workouts that lasted 15 minutes or more stay in History.")
    }
  }

  private func deleteSessions(inCurrent period: Calendar.Component) {
    let start = Calendar.current.dateInterval(of: period, for: Date())?.start
      ?? Calendar.current.startOfDay(for: Date())
    store.deleteSessions(startedOnOrAfter: start)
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
