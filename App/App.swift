import SwiftUI
import UIKit

@main
struct AppDefinition: App {
    init() {
        let titleFont = UIFont.systemFont(ofSize: 17, weight: .black)
        let largeFont = UIFont.systemFont(ofSize: 64, weight: .black)
        let titles: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.white,
            .font: titleFont
        ]
        let largeTitles: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.white,
            .font: largeFont
        ]

        // Only restyle the type. Leave backgrounds to the system so iOS 26
        // can put Liquid Glass on the bar when it collapses.
        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.shadowColor = .clear
        scrollEdge.titleTextAttributes = titles
        scrollEdge.largeTitleTextAttributes = largeTitles

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.shadowColor = .clear
        scrolled.titleTextAttributes = titles
        scrolled.largeTitleTextAttributes = largeTitles

        let nav = UINavigationBar.appearance()
        nav.prefersLargeTitles = true
        nav.scrollEdgeAppearance = scrollEdge
        nav.compactScrollEdgeAppearance = scrollEdge
        nav.standardAppearance = scrolled
        nav.compactAppearance = scrolled
        nav.tintColor = .white
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .persistentSystemOverlays(.visible)
        }
    }
}
