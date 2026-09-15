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

/// Native number-pad Done (`UIToolbar` + system `.done`).
private enum NumberPadDone {
  static func makeToolbar() -> UIToolbar {
    let width = max(UIScreen.main.bounds.width, 320)
    let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: width, height: 44))
    bar.autoresizingMask = [.flexibleWidth]
    bar.tintColor = .systemBlue
    bar.items = [
      UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
      UIBarButtonItem(barButtonSystemItem: .done, target: DismissTarget.shared, action: #selector(DismissTarget.dismissKeyboard))
    ]
    return bar
  }

  private final class DismissTarget: NSObject {
    static let shared = DismissTarget()

    @objc func dismissKeyboard() {
      UIApplication.shared.sendAction(
        #selector(UIResponder.resignFirstResponder),
        to: nil,
        from: nil,
        for: nil
      )
    }
  }
}

/// Always reports the Done bar. SwiftUI/List will otherwise clear `inputAccessoryView`
/// after the keyboard has already committed to a presentation without it.
private final class NumberPadField: UITextField {
  private let doneBar = NumberPadDone.makeToolbar()

  override init(frame: CGRect) {
    super.init(frame: frame)
    super.inputAccessoryView = doneBar
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var inputAccessoryView: UIView? {
    get { doneBar }
    set {}
  }
}

/// UIKit number field so the native Done accessory works inside sheets/Lists.
struct NumberPadTextField: UIViewRepresentable {
  @Binding var text: String
  var keyboard: UIKeyboardType
  var onEditingChanged: (Bool) -> Void = { _ in }

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text, onEditingChanged: onEditingChanged)
  }

  func makeUIView(context: Context) -> UITextField {
    let field = NumberPadField()
    field.delegate = context.coordinator
    field.keyboardType = keyboard
    field.textAlignment = .center
    field.textColor = .white
    field.tintColor = .systemBlue
    field.borderStyle = .none
    field.backgroundColor = .clear
    field.autocorrectionType = .no
    field.spellCheckingType = .no
    field.font = Self.numberFont
    field.text = text
    field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {
    context.coordinator.text = $text
    context.coordinator.onEditingChanged = onEditingChanged
    if field.keyboardType != keyboard {
      field.keyboardType = keyboard
    }
    if !field.isFirstResponder, field.text != text {
      field.text = text
    }
  }

  private static var numberFont: UIFont {
    let base = UIFont.systemFont(ofSize: 17, weight: .bold)
    guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
    return UIFont(descriptor: rounded, size: 17)
  }

  final class Coordinator: NSObject, UITextFieldDelegate {
    var text: Binding<String>
    var onEditingChanged: (Bool) -> Void

    init(text: Binding<String>, onEditingChanged: @escaping (Bool) -> Void) {
      self.text = text
      self.onEditingChanged = onEditingChanged
    }

    @objc func changed(_ field: UITextField) {
      let value = field.text ?? ""
      if text.wrappedValue != value {
        text.wrappedValue = value
      }
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
      onEditingChanged(true)
      DispatchQueue.main.async {
        textField.selectAll(nil)
      }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
      onEditingChanged(false)
    }
  }
}
