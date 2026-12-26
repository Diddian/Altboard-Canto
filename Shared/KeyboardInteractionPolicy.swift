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

  /// Treat unhinted ordinary text composers as text even if a host requests
  /// an ASCII keyboard and reports the default Return action. A weak username
  /// hint is still exceptional only on an explicit Send composer. Neither
  /// branch permits automatic replacement or changes the learning policy.
  static func allowsExplicitLatinSuggestion(manualAllowed: Bool, sendsMessage: Bool,
      ordinaryComposerKeyboard: Bool, ordinaryComposerContent: Bool, hint: FieldHint,
      defaultReturn: Bool = false) -> Bool {
    switch hint {
    case .protected, .oneTimeCode: return false
    case .username:
      return sendsMessage && ordinaryComposerKeyboard && ordinaryComposerContent
    case .none:
      return manualAllowed || ((sendsMessage || defaultReturn)
        && ordinaryComposerKeyboard && ordinaryComposerContent)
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
