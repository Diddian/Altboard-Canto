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

  /// A typed access snapshot; never carries text, host identity or credential values.
  struct HostSuggestionAccess: Equatable {
    let manual: Bool
    let explicitLatin: Bool
    let autoFillBar: Bool
    let taggedField: Bool

    var canProbeContext: Bool { self.manual || self.explicitLatin }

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

#if !APPSTORE
/// Local development-only diagnostic result. Restricted states expose only
/// the failed check, never field contents, credential types or availability.
enum KeyboardFieldDiagnosticContext: Equatable {
  case unavailable, restrictedCached, restrictedCachedMismatch, restrictedLive, restrictedHint, restrictedVerificationUnavailable, restrictedLiveUnverified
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
    case .available: return nil
    }
  }
}
#endif
