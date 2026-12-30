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

  /// Context-hidden ordinary composers may offer suffix-only, explicit local completions.
  /// Never infer safety from a host identity, return action alone, or a nil secure trait.
  static func allowsLocalLatinCompletion(verifiedNonSecure: Bool, ordinaryKeyboard: Bool,
      ordinaryContent: Bool, composerReturn: Bool, sendsMessage: Bool, autoFillBar: Bool, hint: FieldHint) -> Bool {
    guard verifiedNonSecure, ordinaryKeyboard, ordinaryContent, composerReturn, !autoFillBar else { return false }
    switch hint {
    case .none: return true
    case .username: return sendsMessage
    case .protected, .oneTimeCode: return false
    }
  }

  /// A typed access snapshot; never carries text, host identity or credential values.
  struct HostSuggestionAccess: Equatable {
    let manual: Bool
    let explicitLatin: Bool
    let autoFillBar: Bool
    let taggedField: Bool

    var canProbeContext: Bool { !self.taggedField && (self.manual || self.explicitLatin) }

    // Restrictions take effect immediately. Incomplete optional proxy traits
    // must not silently turn a previously restricted field into a permissive one.
    func canAdopt(_ live: Self, verifiedNonSecure: Bool) -> Bool {
      let expandsAccess = (!self.manual && live.manual)
        || (!self.explicitLatin && live.explicitLatin)
        || (self.autoFillBar && !live.autoFillBar)
        || (self.taggedField && !live.taggedField)
      return !expandsAccess || verifiedNonSecure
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

/// A short-lived receipt for a word entered by this keyboard, never host context.
struct LocalLatinOwner: Equatable, Sendable {
  let document: UUID
  let epoch: UUID
}

struct LocalLatinPrefix: Equatable, Sendable {
  let text: String
  let owner: LocalLatinOwner

  static func appending(_ character: String, to previous: Self?, owner: LocalLatinOwner) -> Self? {
    guard character.count == 1, character.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    let prior = previous?.owner == owner ? previous?.text ?? "" : ""
    guard prior.count < 32 else { return nil }
    return .init(text: prior + character, owner: owner)
  }

  /// A tap only appends a genuine suffix of the exact case-preserving prefix.
  /// It cannot replace, capitalize, delete or expand arbitrary host text.
  func suffix(for candidate: String, currentOwner: LocalLatinOwner) -> String? {
    guard self.owner == currentOwner, (2...32).contains(self.text.count),
          candidate.count <= 36, candidate.hasPrefix(self.text), candidate.count > self.text.count else { return nil }
    let suffix = String(candidate.dropFirst(self.text.count))
    guard suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'") }) else { return nil }
    return suffix
  }
}

#if !APPSTORE
/// Local development-only diagnostic result. Restricted states expose only
/// the failed check, never field contents, credential types or availability.
enum KeyboardFieldDiagnosticContext: Equatable {
  case unavailable, restrictedCached, restrictedCachedMismatch, restrictedLive, restrictedHint, restrictedVerificationUnavailable, restrictedLiveUnverified
  case restrictedPolicy, hintContextHidden
  case available(before: Bool, after: Bool, selection: Bool)

  static func capture(cachedAllowed: Bool, cachedHint: Bool, liveAllowed: Bool,
                      liveHint: Bool, verifiedNonSecure: Bool, securityKnown: Bool,
                      read: () -> (Bool, Bool, Bool)) -> Self {
    guard cachedAllowed else {
      // A mismatch is advisory only: even a verified ordinary live field cannot
      // expose context availability while the cached gate remains restrictive.
      if liveAllowed && verifiedNonSecure { return .restrictedCachedMismatch }
      if liveAllowed { return .restrictedVerificationUnavailable }
      if !securityKnown { return .restrictedLiveUnverified }
      return cachedHint && liveHint && verifiedNonSecure ? .restrictedHint : .restrictedLive
    }
    guard liveAllowed else {
      if !securityKnown { return .restrictedLiveUnverified }
      return liveHint && verifiedNonSecure ? .restrictedHint : .restrictedLive
    }
    guard verifiedNonSecure else { return .restrictedVerificationUnavailable }
    let (before, after, selection) = read()
    return .available(before: before, after: after, selection: selection)
  }

  var hiddenLines: [String]? {
    switch self {
    case .unavailable: return ["Unavailable"]
    case .restrictedCached: return ["Restricted · cached"]
    case .restrictedCachedMismatch: return ["Restricted · cached mismatch"]
    case .restrictedLive: return ["Restricted · live"]
    case .restrictedHint: return ["Restricted · hint"]
    case .restrictedVerificationUnavailable: return ["Restricted · verification unavailable"]
    case .restrictedLiveUnverified: return ["Restricted · live / unverified"]
    case .restrictedPolicy: return ["Restricted · policy"]
    case .hintContextHidden: return ["Restricted · hint context hidden"]
    case .available: return nil
    }
  }
}
#endif
