import SwiftUI

@main
struct AppDefinition: App {
  @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate

  var body: some Scene {
    WindowGroup {
      ContentView()
    }
  }
}
