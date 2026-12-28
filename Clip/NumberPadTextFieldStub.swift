import SwiftUI
import UIKit

/// Copied from App/App.swift for Clip membership (App.swift cannot be shared — `@main` clash).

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
