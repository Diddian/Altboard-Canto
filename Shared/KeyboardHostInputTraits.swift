import UIKit

struct KeyboardHostInputTraits: Equatable {
  var keyboardType: UIKeyboardType = .default
  var returnKeyType: UIReturnKeyType = .default
  var contentType: String?
  var autocapitalizationType: UITextAutocapitalizationType = .sentences
  var autocorrectionType: UITextAutocorrectionType = .default
  var enablesReturnKeyAutomatically = false
  var hasText = false
  var isSecureTextEntry = false

  private var fieldHint: KeyboardInteractionPolicy.FieldHint {
    if self.isSecureTextEntry { return .protected }
    guard let contentType = self.contentType else { return .none }
    switch contentType {
    case UITextContentType.password.rawValue, UITextContentType.newPassword.rawValue: return .protected
    case UITextContentType.username.rawValue: return .username
    case UITextContentType.oneTimeCode.rawValue: return .oneTimeCode
    default: return .none
    }
  }

  // A hint still restricts correction even when it is too weak to replace the toolbar.
  var supportsSystemAutoFill: Bool { self.fieldHint != .none }

  var showsAutoFillBar: Bool {
    self.fieldHint.showsAutoFillBar(
      sendsMessage: self.returnKeyType == .send,
      loginAction: [.next, .go, .join, .continue].contains(self.returnKeyType),
      address: self.keyboardType == .emailAddress,
      numeric: [.numberPad, .asciiCapableNumberPad, .phonePad, .decimalPad].contains(self.keyboardType)
    )
  }

  var bottomShortcuts: [String] {
    switch self.keyboardType {
    case .emailAddress: return ["@", "."]
    case .URL: return [".", "/", ".com"]
    case .webSearch: return ["."]
    case .twitter: return ["@", "#"]
    case .namePhonePad: return ["+", "#"]
    case .phonePad: return ["+", "*", "#"]
    case .decimalPad: return ["."]
    default:
      if self.contentType == UITextContentType.emailAddress.rawValue {
        return ["@", "."]
      }
      if self.contentType == UITextContentType.URL.rawValue {
        return [".", "/", ".com"]
      }
      return []
    }
  }

  var usesASCIITypingOnly: Bool {
    switch self.keyboardType {
    case .emailAddress, .URL, .asciiCapable:
      true
    default:
      self.contentType == UITextContentType.emailAddress.rawValue
        || self.contentType == UITextContentType.URL.rawValue
    }
  }

  var prefersLowercase: Bool {
    if self.autocapitalizationType == .none { return true }
    if self.keyboardType == .emailAddress || self.keyboardType == .URL {
      return true
    }
    return self.contentType == UITextContentType.emailAddress.rawValue
      || self.contentType == UITextContentType.URL.rawValue
  }

  /// A normal field can disable automatic replacements without forbidding
  /// suggestions the person explicitly taps. Protected and specialized fields
  /// still get neither route.
  var allowsManualTextSuggestions: Bool {
    !(self.usesASCIITypingOnly || self.supportsSystemAutoFill
      || self.keyboardType == .webSearch || self.keyboardType == .numberPad
      || self.keyboardType == .phonePad || self.keyboardType == .decimalPad
      || self.keyboardType == .namePhonePad || self.keyboardType == .asciiCapableNumberPad)
  }

  var allowsExplicitLatinTextSuggestions: Bool {
    KeyboardInteractionPolicy.allowsExplicitLatinSuggestion(
      manualAllowed: self.allowsManualTextSuggestions,
      sendsMessage: self.returnKeyType == .send,
      ordinaryComposerKeyboard: self.keyboardType == .default || self.keyboardType == .asciiCapable,
      ordinaryComposerContent: self.contentType == nil || self.contentType == UITextContentType.username.rawValue,
      hint: self.fieldHint,
      defaultReturn: self.returnKeyType == .default
    )
  }

  var disallowsAutoCorrection: Bool {
    self.autocorrectionType == .no || !self.allowsManualTextSuggestions
  }

  var prefersNumberPage: Bool {
    switch self.keyboardType {
    case .numbersAndPunctuation, .numberPad, .decimalPad, .asciiCapableNumberPad,
         .phonePad:
      true
    default:
      false
    }
  }

  var returnEnabled: Bool {
    !self.enablesReturnKeyAutomatically || self.hasText
  }

  var returnAppearance: KeyboardReturnAppearance {
    switch self.returnKeyType {
    case .default:
      KeyboardReturnAppearance(icon: "return.left", title: "Return", prominent: false)
    case .go:
      KeyboardReturnAppearance(icon: "arrow.right", title: "Go", prominent: true)
    case .next:
      KeyboardReturnAppearance(icon: "arrow.right", title: "Next", prominent: true)
    case .done:
      KeyboardReturnAppearance(icon: "checkmark", title: "Done", prominent: true)
    case .search:
      KeyboardReturnAppearance(icon: "magnifyingglass", title: "Search", prominent: true)
    case .google:
      KeyboardReturnAppearance(icon: nil, title: "Google", prominent: true)
    case .yahoo:
      KeyboardReturnAppearance(icon: nil, title: "Yahoo", prominent: true)
    case .send:
      KeyboardReturnAppearance(icon: "arrow.up", title: "Send", prominent: true)
    case .join:
      KeyboardReturnAppearance(icon: nil, title: "Join", prominent: true)
    case .route:
      KeyboardReturnAppearance(icon: nil, title: "Route", prominent: true)
    case .emergencyCall:
      KeyboardReturnAppearance(icon: nil, title: "Emergency", prominent: true)
    case .continue:
      KeyboardReturnAppearance(icon: "arrow.right", title: "Continue", prominent: true)
    @unknown default:
      KeyboardReturnAppearance(icon: "return.left", title: "Return", prominent: false)
    }
  }
}

struct KeyboardReturnAppearance: Equatable {
  let icon: String?
  let title: String
  let prominent: Bool
}
