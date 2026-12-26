import Foundation

enum KeyboardInteractionPolicy {
  enum FieldHint {
    case none, username, oneTimeCode, protected

    func showsAutoFillBar(sendsMessage: Bool, loginAction: Bool, address: Bool, numeric: Bool) -> Bool {
      switch self {
      case .protected: true
      case .none: false
      case .username: !sendsMessage && (address || loginAction)
      case .oneTimeCode: !sendsMessage && (numeric || loginAction)
      }
    }
  }

  /// A weak username hint on an ordinary Send composer is not a login form.
  /// Only deliberately tapped Latin text gets this narrow exception.
  static func allowsExplicitLatinSuggestion(manualAllowed: Bool, sendsMessage: Bool,
      ordinaryComposerKeyboard: Bool, ordinaryComposerContent: Bool, hint: FieldHint) -> Bool {
    switch hint {
    case .protected, .oneTimeCode: return false
    case .none, .username:
      return manualAllowed || (sendsMessage && ordinaryComposerKeyboard && ordinaryComposerContent)
    }
  }

  static let defaultHoldMilliseconds = 250
  static let holdRange = 150...800
  static let holdStep = 25

  static func holdMilliseconds(_ value: Int) -> Int {
    let bounded = min(holdRange.upperBound, max(holdRange.lowerBound, value))
    return ((bounded + holdStep / 2) / holdStep) * holdStep
  }
}
