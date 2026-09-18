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
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.visible)
        }
    }
}

/// Black status-bar items on the yellow home chrome only. Does not change
/// SwiftUI color scheme, so History/Settings/glass buttons stay dark.
enum StatusBarAppearance {
    static var homeTabSelected = true
    static var homeChromeVisible = true
    /// Yellow header is still under the status bar. Scrolls away with the stripe.
    static var homeYellowUnderStatusBar = true

    static var wantsDarkContent: Bool {
        homeTabSelected && homeChromeVisible && homeYellowUnderStatusBar
    }

    static func setHomeTabSelected(_ selected: Bool) {
        homeTabSelected = selected
        refresh()
    }

    static func setHomeChromeVisible(_ visible: Bool) {
        homeChromeVisible = visible
        refresh()
    }

    static func setHomeYellowUnderStatusBar(_ under: Bool) {
        guard homeYellowUnderStatusBar != under else { return }
        homeYellowUnderStatusBar = under
        refresh()
    }

    static var windowTopInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        return window?.safeAreaInsets.top ?? 59
    }

    static func refresh() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                guard let root = window.rootViewController else { continue }
                installIfNeeded(on: root)
                UIView.animate(withDuration: 0.2) {
                    root.setNeedsStatusBarAppearanceUpdate()
                }
            }
        }
    }

    private static var installedClasses = Set<ObjectIdentifier>()

    private static func installIfNeeded(on root: UIViewController) {
        let cls: AnyClass = type(of: root)
        let key = ObjectIdentifier(cls)
        guard !installedClasses.contains(key) else { return }
        installedClasses.insert(key)

        let styleSel = #selector(getter: UIViewController.preferredStatusBarStyle)
        let styleBlock: @convention(block) (UIViewController) -> UIStatusBarStyle = { _ in
            StatusBarAppearance.wantsDarkContent ? .darkContent : .lightContent
        }
        addOverride(cls, selector: styleSel, imp: imp_implementationWithBlock(styleBlock), types: "i@:")

        let childSel = #selector(getter: UIViewController.childForStatusBarStyle)
        let childBlock: @convention(block) (UIViewController) -> UIViewController? = { vc in
            vc.presentedViewController
        }
        addOverride(cls, selector: childSel, imp: imp_implementationWithBlock(childBlock), types: "@@:")
    }

    private static func addOverride(_ cls: AnyClass, selector: Selector, imp: IMP, types: UnsafePointer<CChar>) {
        if !class_addMethod(cls, selector, imp, types),
           let method = class_getInstanceMethod(cls, selector) {
            method_setImplementation(method, imp)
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
  var fontSize: CGFloat = 17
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
    field.font = Self.numberFont(size: fontSize)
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
    let font = Self.numberFont(size: fontSize)
    if field.font != font {
      field.font = font
    }
    if !field.isFirstResponder, field.text != text {
      field.text = text
    }
  }

  private static func numberFont(size: CGFloat) -> UIFont {
    let base = UIFont.systemFont(ofSize: size, weight: .bold)
    guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
    return UIFont(descriptor: rounded, size: size)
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
