import Foundation

enum OperationPhase: String, Codable, Sendable {
  case requested, accepted, running, busy, completed, cancelled, failed, rejected
  var isTerminal: Bool {
    switch self {
    case .busy, .completed, .cancelled, .failed, .rejected: true
    case .requested, .accepted, .running: false
    }
  }
}

struct DictationDelivery: Codable, Equatable, Sendable {
  let schemaVersion: Int
  let resultID: UUID
  let sessionToken: String
  let destinationEpoch: UUID?
  let text: String

  func canInsert(requestToken: String?, currentEpoch: UUID) -> Bool {
    schemaVersion == 1 && requestToken == sessionToken
      && destinationEpoch == currentEpoch && !text.isEmpty
  }
}

enum DictationRecoveryPolicy {
  static func canOffer(_ delivery: DictationDelivery, isOwnedByAI: (UUID) -> Bool) -> Bool {
    !delivery.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !isOwnedByAI(delivery.resultID)
  }

  static func canInsertInField(isSecure: Bool, isPasswordField: Bool, hasSelection: Bool) -> Bool {
    !isSecure && !isPasswordField && !hasSelection
  }
}

enum OperationPolicy {
  static func mayTransition(from previous: OperationPhase?, to next: OperationPhase) -> Bool {
    guard let previous else {
      return next != .accepted && next != .running && next != .completed
    }
    if previous.isTerminal { return previous == next }
    switch next {
    case .requested: return previous == .requested
    case .accepted: return previous == .requested || previous == .accepted
    case .running: return true
    case .busy, .rejected: return previous == .requested
    case .completed, .cancelled, .failed: return true
    }
  }

  static func ownsCancellation(requested: String?, active: String?) -> Bool {
    guard let requested, !requested.isEmpty else { return false }
    return requested == active
  }

  static func canBeginTextWork(capturing: Bool, speechWorkers: Int) -> Bool {
    !capturing && speechWorkers == 0
  }

  static func sameDownload(
    task: Int?, session: String?, currentTask: Int?, currentSession: String?
  ) -> Bool {
    task != nil && task == currentTask && session == currentSession
  }
}

enum LiveDeliveryPolicy {
  static func accepts(
    token: String, requestToken: String?, currentToken: String?,
    revision: Int, lastRevision: Int,
    updatedAt: TimeInterval, now: TimeInterval,
    destinationEpoch: UUID?, currentEpoch: UUID
  ) -> Bool {
    guard UUID(uuidString: token) != nil,
          token == requestToken, token == currentToken,
          destinationEpoch == currentEpoch,
          revision > lastRevision, revision > 0,
          updatedAt.isFinite, now.isFinite else { return false }
    let age = now - updatedAt
    return age >= -5 && age <= 30
  }

  static func matchesField(
    ownedDocument: UUID?, currentDocument: UUID?,
    ownedEpoch: UUID?, currentEpoch: UUID,
    anchor: String, before: String?,
    expectedAfter: String?, after: String?,
    selectedText: String?
  ) -> Bool {
    guard let ownedDocument, let currentDocument,
          ownedDocument == currentDocument,
          ownedEpoch == currentEpoch,
          !anchor.isEmpty,
          before?.hasSuffix(anchor) == true,
          expectedAfter == after else { return false }
    return selectedText?.isEmpty ?? true
  }
}

/// Live source packets contain completed, non-overlapping recognition segments.
/// The same in-memory owner may append only their exact cumulative suffix.
struct LiveHostDraft {
  let token: String
  private(set) var source: String = ""

  func suffix(for cumulative: String, token: String) -> String? {
    guard token == self.token, !cumulative.isEmpty, cumulative.hasPrefix(self.source) else { return nil }
    return String(cumulative.dropFirst(self.source.count))
  }

  mutating func confirm(_ cumulative: String, token: String) {
    guard self.suffix(for: cumulative, token: token) != nil else { return }
    self.source = cumulative
  }
}

enum LiveFinalPlan: Equatable {
  case unchanged
  case append(String)
  case replace(String)
  case review
}

enum LiveFinalReconciliation {
  static func plan(
    partial: String, final: String, marked: String,
    prefix: String, before: String?
  ) -> LiveFinalPlan {
    guard !partial.isEmpty, !marked.isEmpty, !final.isEmpty else { return .review }
    if partial == final { return .unchanged }
    if final.hasPrefix(partial) {
      return .append(String(final.dropFirst(partial.count)))
    }
    guard before?.hasSuffix(marked) == true else { return .review }
    return .replace(prefix + final)
  }
}

enum LiveFinalDeliveryPolicy {
  static func mayReconcile(
    delivery: DictationDelivery,
    requestToken: String?, ownerToken: String?,
    currentEpoch: UUID, ownerEpoch: UUID?,
    requestDocument: UUID?, ownedDocument: UUID?, currentDocument: UUID?,
    anchor: String, before: String?,
    expectedAfter: String?, after: String?, selectedText: String?,
    blockedToken: String?, blockedKeyboardToken: String?,
    cancelled: Bool
  ) -> Bool {
    guard !cancelled,
          delivery.canInsert(requestToken: requestToken, currentEpoch: currentEpoch),
          UUID(uuidString: delivery.sessionToken) != nil,
          ownerToken == delivery.sessionToken,
          ownerEpoch == currentEpoch,
          let requestDocument, requestDocument == ownedDocument,
          blockedToken != delivery.sessionToken,
          blockedKeyboardToken != delivery.sessionToken else { return false }

    return LiveDeliveryPolicy.matchesField(
      ownedDocument: ownedDocument, currentDocument: currentDocument,
      ownedEpoch: ownerEpoch, currentEpoch: currentEpoch,
      anchor: anchor, before: before,
      expectedAfter: expectedAfter, after: after, selectedText: selectedText
    )
  }
}
