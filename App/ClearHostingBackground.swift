import SwiftUI
import UIKit

/// Walks up the UIKit hierarchy and clears opaque backgrounds so the
/// home-indicator strip can stay visually transparent.
struct ClearHostingBackground: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    view.backgroundColor = .clear
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    DispatchQueue.main.async {
      var node: UIView? = uiView
      while let current = node {
        current.backgroundColor = .clear
        node = current.superview
      }
      uiView.window?.backgroundColor = .clear
    }
  }
}

enum WindowChromeClearer {
  static func clearOpaqueBackgrounds() {
    for scene in UIApplication.shared.connectedScenes {
      guard let windowScene = scene as? UIWindowScene else { continue }
      for window in windowScene.windows {
        window.backgroundColor = .clear
        window.rootViewController?.view.backgroundColor = .clear
      }
    }
  }
}
