import Foundation

enum DictationCapturePolicy {
  enum Confirmation: Equatable {
    case waiting, confirmed, unavailable, timedOut
  }

  static let confirmationTimeout: TimeInterval = 2

  static func isPendingStart(startedAt: TimeInterval, now: TimeInterval) -> Bool {
    guard startedAt.isFinite, now.isFinite, startedAt > 0 else { return false }
    let elapsed = now - startedAt
    return elapsed >= 0 && elapsed < self.confirmationTimeout
  }

  static func canRejectUnacceptedRequest(
    activeToken: String?, recording: Bool, finalizing: Bool, ownsCapture: Bool
  ) -> Bool {
    activeToken == nil && !recording && !finalizing && !ownsCapture
  }

  /// Before the app has acknowledged actual microphone frames, a held
  /// release cannot be considered completed speech. An app acknowledgment
  /// takes precedence over a delayed keyboard rendering of Recording.
  static func shouldCancelUnarmedHeldStop(
    starting: Bool, keyboardAcknowledged: Bool, appAcknowledged: Bool
  ) -> Bool {
    starting && !keyboardAcknowledged && !appAcknowledged
  }

  /// A receipt is one atomic property-list record, never separate value and
  /// owner writes. Legacy unowned outcomes are not eligible for keyboard UI.
  static func outcomeReceipt(raw: String, token: String?) -> [String: String]? {
    guard let token, UUID(uuidString: token) != nil, !raw.isEmpty else { return nil }
    return ["token": token, "outcome": raw]
  }

  static func matchingOutcome(_ receipt: [String: Any]?, token: String?) -> String? {
    guard let token, UUID(uuidString: token) != nil,
          receipt?["token"] as? String == token else { return nil }
    return receipt?["outcome"] as? String
  }

  static func shouldDeferRequestedStop(
    confirmation: Confirmation, awaitingConfirmation: Bool
  ) -> Bool {
    awaitingConfirmation && confirmation == .waiting
  }

  static func confirmation(
    sessionHealthy: Bool, ownsCapture: Bool,
    outputFrames: Int, elapsed: TimeInterval
  ) -> Confirmation {
    guard sessionHealthy, ownsCapture else { return .unavailable }
    if outputFrames > 0 { return .confirmed }
    guard elapsed.isFinite, elapsed >= 0, elapsed < self.confirmationTimeout else {
      return .timedOut
    }
    return .waiting
  }
}
