import SwiftUI

struct SettingsView: View {
  @Environment(WorkoutStore.self) private var store

  var body: some View {
    NavigationStack {
      Form {
        Section("Data") {
          Button("Delete all routines", role: .destructive) {
            store.routines.removeAll()
            store.save()
          }
        }

        Section("About") {
          LabeledContent("Version", value: "1.0")
        }
      }
      .navigationTitle("Settings")
    }
  }
}
