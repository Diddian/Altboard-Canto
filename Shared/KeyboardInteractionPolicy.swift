import Foundation

enum KeyboardInteractionPolicy {
  static let defaultHoldMilliseconds = 350
  static let holdRange = 200...800
  static let holdStep = 25
  static let modifierDefaultGain = -12
  static let deleteDefaultGain = -14
  static let gainRange = -30...0
  static let gainStep = 2

  static func holdMilliseconds(_ value: Int) -> Int {
    let bounded = min(holdRange.upperBound, max(holdRange.lowerBound, value))
    return ((bounded + holdStep / 2) / holdStep) * holdStep
  }

  static func soundGain(_ value: Int) -> Int {
    let bounded = min(gainRange.upperBound, max(gainRange.lowerBound, value))
    return -(((-bounded + gainStep / 2) / gainStep) * gainStep)
  }

  static func soundResource(kind: String, gain: Int) -> String {
    let base = "altboard-key-" + kind
    let level = soundGain(gain)
    return level == 0 ? base : base + "-gain-" + String(-level)
  }
}
