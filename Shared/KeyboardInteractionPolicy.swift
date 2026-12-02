import Foundation

enum KeyboardInteractionPolicy {
  static let defaultHoldMilliseconds = 350
  static let holdRange = 200...800
  static let holdStep = 25

  static func holdMilliseconds(_ value: Int) -> Int {
    let bounded = min(holdRange.upperBound, max(holdRange.lowerBound, value))
    return ((bounded + holdStep / 2) / holdStep) * holdStep
  }
}
