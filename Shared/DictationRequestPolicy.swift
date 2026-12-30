import Foundation
import CryptoKit

enum DictationRequestPolicy {
  static func destinationFingerprint(sessionToken: String?, document: UUID?) -> String? {
    guard let sessionToken, UUID(uuidString: sessionToken) != nil,
          let document else { return nil }
    let input = Data("altboard-destination-v1:\(sessionToken):\(document.uuidString)".utf8)
    return Data(SHA256.hash(data: input)).base64EncodedString()
  }

  static func isSameDestination(
    sessionToken: String?, document: UUID?, fingerprint: String?
  ) -> Bool {
    guard let fingerprint, !fingerprint.isEmpty,
          let actual = destinationFingerprint(sessionToken: sessionToken, document: document)
    else { return false }
    return actual == fingerprint
  }

  static func originProcessMarker(
    token: String?, process: (pid: Int, version: Int)?
  ) -> String? {
    guard let token, UUID(uuidString: token) != nil,
          let process, process.pid > 0 else { return nil }
    let input = Data("altboard-host-v1:\(token):\(process.pid):\(process.version)".utf8)
    return Data(SHA256.hash(data: input)).base64EncodedString()
  }

  struct Focus: Equatable {
    let document: UUID
    let epoch: UUID
    private let before: String
    private let after: String

    init(document: UUID, epoch: UUID, before: String?, after: String?) {
      self.document = document
      self.epoch = epoch
      self.before = String((before ?? "").suffix(48))
      self.after = String((after ?? "").prefix(48))
    }

    func appending(_ text: String) -> Focus {
      .init(document: self.document, epoch: self.epoch,
            before: self.before + text, after: self.after)
    }

    func matches(_ current: Focus?) -> Bool {
      current == self
    }
  }

  static func shouldPreserveColdStartRequest(
    token: String?, isRecentKeyboardRequest: Bool, cancelled: Bool
  ) -> Bool {
    guard isRecentKeyboardRequest, !cancelled,
          let token, UUID(uuidString: token) != nil else { return false }
    return true
  }

  static func isCurrent(started: String?, current: String?, cancelled: Bool) -> Bool {
    guard let started, !started.isEmpty, !cancelled else { return false }
    return started == current
  }

  static func hasRecentAudioHeartbeat(_ value: TimeInterval, now: TimeInterval) -> Bool {
    value > 0 && now >= value && now - value <= 3
  }

  static func mayShowRecording(
    requestToken: String?, currentToken: String?, cancelled: Bool,
    recording: Bool, sessionActive: Bool, captureAcknowledged: Bool,
    heartbeat: TimeInterval, now: TimeInterval
  ) -> Bool {
    guard let requestToken, UUID(uuidString: requestToken) != nil else { return false }
    return isCurrent(started: requestToken, current: currentToken, cancelled: cancelled)
      && recording && sessionActive && captureAcknowledged
      && hasRecentAudioHeartbeat(heartbeat, now: now)
  }

  static func shouldRequestWarmSession(
    keyboardActive: Bool, appActive: Bool, heartbeat: TimeInterval,
    now: TimeInterval, practiceFocused: Bool, modelLoading: Bool = false
  ) -> Bool {
    practiceFocused || appActive || keyboardActive || modelLoading
      || hasRecentAudioHeartbeat(heartbeat, now: now)
  }

  static func shouldRestartUnacknowledgedRecording(
    requestToken: String?, currentToken: String?, cancelled: Bool,
    acknowledged: Bool, heartbeat: TimeInterval, now: TimeInterval
  ) -> Bool {
    isCurrent(started: requestToken, current: currentToken, cancelled: cancelled)
      && !acknowledged && !hasRecentAudioHeartbeat(heartbeat, now: now)
  }

  static func shouldOpenColdFallback(
    requestToken: String?, currentToken: String?, cancelled: Bool,
    keyboardVisible: Bool, recording: Bool, appAcknowledged: Bool,
    heartbeat: TimeInterval, now: TimeInterval
  ) -> Bool {
    _ = heartbeat
    _ = now
    return isCurrent(started: requestToken, current: currentToken, cancelled: cancelled)
      && keyboardVisible && !recording && !appAcknowledged
  }

}
