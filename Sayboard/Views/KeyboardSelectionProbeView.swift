import SwiftUI
import UIKit

#if !APPSTORE
struct KeyboardInputFieldTesterView: View {
  @State private var testCase = InputFieldTestCase.plain
  @State private var status = "Not activated"

  var body: some View {
    Form {
      Section {
        Picker("Field type", selection: self.$testCase) {
          ForEach(InputFieldTestCase.allCases, id: \.self) { testCase in
            Text(testCase.rawValue).tag(testCase)
          }
        }
        KeyboardSelectionProbeField(
          status: self.$status, testCase: self.testCase
        )
        .id(self.testCase)
        .frame(height: 44)
        LabeledContent("Content type", value: self.testCase.contentType?.rawValue ?? "None")
        Text(self.status)
          .font(.system(.caption2, design: .monospaced))
      } footer: {
        Text("Use test text only. iOS controls whether a test field can show codes or credentials. The input language alone may be shared by multiple keyboards.")
      }
    }
    .onChange(of: self.testCase) { _, _ in self.status = "Not activated" }
    .navigationTitle("Input Field Tester")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private enum InputFieldTestCase: String, CaseIterable {
  case plain = "Plain text"
  case email = "Email address"
  case loginEmail = "Login email"
  case password = "Password"
  case newPassword = "New password"
  case oneTimeCode = "One-time code"

  var contentType: UITextContentType? {
    switch self {
    case .plain: nil
    case .email: .emailAddress
    case .loginEmail: .username
    case .password: .password
    case .newPassword: .newPassword
    case .oneTimeCode: .oneTimeCode
    }
  }

  var keyboardType: UIKeyboardType {
    switch self {
    case .email, .loginEmail: .emailAddress
    case .oneTimeCode: .numberPad
    default: .default
    }
  }

  var usesSecureEntry: Bool { self == .password || self == .newPassword }
}

private struct KeyboardSelectionProbeField: UIViewRepresentable {
  @Binding var status: String
  let testCase: InputFieldTestCase

  func makeCoordinator() -> Coordinator {
    Coordinator(status: self.$status)
  }

  func makeUIView(context: Context) -> UITextField {
    let field = UITextField(frame: .zero)
    let testCase = self.testCase
    field.borderStyle = .roundedRect
    field.placeholder = testCase.rawValue
    field.textContentType = testCase.contentType
    field.keyboardType = testCase.keyboardType
    field.isSecureTextEntry = testCase.usesSecureEntry
    field.delegate = context.coordinator
    context.coordinator.attach(to: field)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {}

  @MainActor
  final class Coordinator: NSObject, UITextFieldDelegate {
    private let status: Binding<String>
    private weak var field: UITextField?
    private var activeActivationID: String?

    init(status: Binding<String>) {
      self.status = status
      super.init()
    }

    func attach(to field: UITextField) {
      self.field = field
      NotificationCenter.default.addObserver(
        self, selector: #selector(inputModeChanged(_:)),
        name: UITextInputMode.currentInputModeDidChangeNotification, object: nil
      )
      NotificationCenter.default.addObserver(
        self, selector: #selector(keyboardDidShow(_:)),
        name: UIResponder.keyboardDidShowNotification, object: nil
      )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func textFieldDidBeginEditing(_ textField: UITextField) {
      self.activeActivationID = UUID().uuidString
      self.report(.editingBegan, notificationLanguage: nil)
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
      self.report(.editingEnded, notificationLanguage: nil)
      self.activeActivationID = nil
    }

    @objc private func inputModeChanged(_ note: Notification) {
      guard self.field?.isFirstResponder == true else { return }
      self.report(
        .inputModeChanged,
        notificationLanguage: (note.object as? UITextInputMode)?.primaryLanguage
      )
    }

    @objc private func keyboardDidShow(_ note: Notification) {
      guard self.field?.isFirstResponder == true else { return }
      self.report(.keyboardDidShow, notificationLanguage: nil)
    }

    private func report(
      _ event: KeyboardLifecycleTrace.HostSelectionEvent,
      notificationLanguage: String?
    ) {
      guard let field = self.field else { return }
      let language = field.textInputMode?.primaryLanguage
      let shown = language ?? "unknown"
      let notification = notificationLanguage ?? "unknown"
      self.status.wrappedValue =
        "\(event.rawValue): \(shown) | notification: \(notification)"
      KeyboardLifecycleTrace.recordHostInputMode(
        event, responderLanguage: language,
        notificationLanguage: notificationLanguage,
        keyboardType: field.keyboardType.rawValue,
        fieldIsFirstResponder: field.isFirstResponder,
        remembersSelection: false,
        activationID: self.activeActivationID
      )
    }
  }
}

#endif
