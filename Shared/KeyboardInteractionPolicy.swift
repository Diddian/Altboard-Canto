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

  static let defaultHoldMilliseconds = 250
  static let holdRange = 150...800
  static let holdStep = 25

  static func holdMilliseconds(_ value: Int) -> Int {
    let bounded = min(holdRange.upperBound, max(holdRange.lowerBound, value))
    return ((bounded + holdStep / 2) / holdStep) * holdStep
  }
}
