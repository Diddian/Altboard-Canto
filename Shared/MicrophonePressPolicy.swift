import Foundation

struct MicrophonePressPolicy {
  enum InitialState: Equatable {
    case idle
    case starting
    case recording
    case locked
  }

  enum ReleaseAction: Equatable {
    case none
    case tap
    case stop
  }

  static let holdThreshold: TimeInterval = 0.28

  private var beganAt: TimeInterval?
  private var initialState = InitialState.idle
  private var startedOnHold = false
  private var activeThreshold = Self.holdThreshold

  var isActive: Bool { beganAt != nil }

  mutating func begin(at time: TimeInterval, state: InitialState,
                      holdThreshold: TimeInterval = Self.holdThreshold) -> Bool {
    guard beganAt == nil else { return false }
    beganAt = time
    activeThreshold = holdThreshold.isFinite && holdThreshold > 0 ? holdThreshold : Self.holdThreshold
    initialState = state
    startedOnHold = false
    return true
  }

  mutating func activateHold(at time: TimeInterval) -> Bool {
    guard let beganAt, initialState == .idle, !startedOnHold,
          time - beganAt >= activeThreshold else { return false }
    startedOnHold = true
    return true
  }

  mutating func release(at time: TimeInterval) -> ReleaseAction {
    guard let beganAt else { return .none }
    let held = startedOnHold || time - beganAt >= activeThreshold
    let action: ReleaseAction
    switch initialState {
    case .idle:
      // A late timer cannot retrospectively record a released hold.
      // Treat the contact as a tap rather than starting and immediately stopping.
      action = startedOnHold ? .stop : .tap
    case .starting, .recording:
      action = held ? .stop : .tap
    case .locked:
      action = .tap
    }
    cancel()
    return action
  }

  mutating func cancel() {
    beganAt = nil
    initialState = .idle
    startedOnHold = false
  }
}

enum MicrophoneHoldStopIntent {
  private static let key = "canto.dictation.holdStopSession.v1"

  @discardableResult
  static func request(for token: String?, defaults: UserDefaults) -> Bool {
    guard let token, !token.isEmpty else { return false }
    defaults.set(token, forKey: key)
    defaults.synchronize()
    return true
  }

  static func isRequested(for token: String?, defaults: UserDefaults) -> Bool {
    guard let token, !token.isEmpty else { return false }
    defaults.synchronize()
    return defaults.string(forKey: key) == token
  }

  static func consume(for token: String?, defaults: UserDefaults) -> Bool {
    guard isRequested(for: token, defaults: defaults) else { return false }
    clear(defaults: defaults)
    return true
  }

  static func clear(defaults: UserDefaults) {
    defaults.removeObject(forKey: key)
    defaults.synchronize()
  }
}
