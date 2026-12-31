import SwiftUI
import UIKit

@main
struct AppDefinition: App {
    init() {
        // Before any view. A mirrored workout can launch the app in the background,
        // and HealthKit drops the session if this handler is not set yet.
        WorkoutMirroring.shared.register()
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
    /// Screens that always want a white clock (History, Settings) raise this while
    /// visible. The tab bar sends viewWillAppear/Disappear on every switch, so it
    /// never gets stuck the way the `selectedTab` binding can.
    private static var forceLightCount = 0

    /// The yellow DONE screen is over everything.
    private static var isUnderFinish = false

    static func setUnderFinish(_ under: Bool) {
        guard isUnderFinish != under else { return }
        isUnderFinish = under
        refresh()
    }

    static var wantsDarkContent: Bool {
        isUnderFinish || forceLightCount == 0 && homeTabSelected && homeChromeVisible && homeYellowUnderStatusBar
    }

    static func pushForceLight() {
        forceLightCount += 1
        refresh()
    }

    static func popForceLight() {
        forceLightCount = max(0, forceLightCount - 1)
        refresh()
    }

    static func setHomeTabSelected(_ selected: Bool) {
        guard homeTabSelected != selected else { return }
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
                installTree(on: root)
                UIView.animate(withDuration: 0.2) {
                    root.setNeedsStatusBarAppearanceUpdate()
                }
            }
        }
    }

    private static var installedClasses = Set<ObjectIdentifier>()

    private static func installTree(on vc: UIViewController) {
        installIfNeeded(on: vc)
        for child in vc.children {
            installTree(on: child)
        }
        if let presented = vc.presentedViewController {
            installTree(on: presented)
        }
    }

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

        // Don't defer to tab/nav children — they often report `.default` (black clock)
        // on Settings/History. Only a presented cover may own the status bar.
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

/// White status-bar items on the dark History and Settings bars. iOS 26 paints
/// the clock from the navigation bar, and a light photo or card behind a
/// transparent edge otherwise flips it to black.
struct LightStatusBar: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.coordinator = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var isForcingLight = false
    }

    final class Controller: UIViewController {
        var coordinator: Coordinator?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard let coordinator, !coordinator.isForcingLight else { return }
            coordinator.isForcingLight = true
            StatusBarAppearance.pushForceLight()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let coordinator, coordinator.isForcingLight else { return }
            coordinator.isForcingLight = false
            StatusBarAppearance.popForceLight()
        }
    }
}

/// Native number-pad Done (`UIToolbar` + system `.done`).
private enum NumberPadDone {
  static func makeToolbar() -> UIToolbar {
    let width = max(UIScreen.main.bounds.width, 320)
    let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: width, height: 44))
    bar.autoresizingMask = [.flexibleWidth]
    bar.tintColor = .white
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
  var maximumFontSize: CGFloat? = nil
  var minimumHeight: CGFloat? = nil
  var onEditingChanged: (Bool) -> Void = { _ in }
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
    field.adjustsFontForContentSizeCategory = maximumFontSize == nil
    field.font = numberFont()
    field.text = text
    field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.setContentHuggingPriority(.required, for: .vertical)
    field.setContentCompressionResistancePriority(.required, for: .vertical)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {
    context.coordinator.text = $text
    context.coordinator.onEditingChanged = onEditingChanged
    if field.keyboardType != keyboard {
      field.keyboardType = keyboard
    }
    let font = numberFont()
    if field.font != font {
      field.font = font
    }
    if !field.isFirstResponder, field.text != text {
      field.text = text
    }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
    guard let minimumHeight else { return nil }
    return CGSize(
      width: proposal.width ?? uiView.intrinsicContentSize.width,
      height: max(minimumHeight, uiView.intrinsicContentSize.height)
    )
  }

  private func numberFont() -> UIFont {
    let size = fontSize
    let base = UIFont.systemFont(ofSize: size, weight: .bold)
    let designed: UIFont
    if let rounded = base.fontDescriptor.withDesign(.rounded) {
      designed = UIFont(descriptor: rounded, size: size)
    } else {
      designed = base
    }
    let style: UIFont.TextStyle
    switch size {
    case 34...: style = .largeTitle
    case 22..<34: style = .title2
    case 17..<22: style = .body
    default: style = .callout
    }
    let metrics = UIFontMetrics(forTextStyle: style)
    if let maximumFontSize {
      return metrics.scaledFont(for: designed, maximumPointSize: maximumFontSize)
    }
    return metrics.scaledFont(for: designed)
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
