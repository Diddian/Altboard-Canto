import Foundation

@main
struct VerifyKeyboardInteractions {
  static func main() {
    typealias P = KeyboardInteractionPolicy
    precondition(P.defaultHoldMilliseconds == 250)
    precondition(P.holdMilliseconds(Int.min) == 150)
    precondition(P.holdMilliseconds(Int.max) == 800)
    precondition(P.holdMilliseconds(312) == 300)
    precondition(P.holdMilliseconds(313) == 325)
    for value in stride(from: 150, through: 800, by: 25) {
      precondition(P.holdMilliseconds(value) == value)
    }
    for hint in [P.FieldHint.username, .oneTimeCode] {
      precondition(!hint.showsAutoFillBar(sendsMessage: false, loginAction: false, address: false, numeric: false))
      precondition(!hint.showsAutoFillBar(sendsMessage: true, loginAction: false, address: true, numeric: true))
      precondition(hint.showsAutoFillBar(sendsMessage: false, loginAction: true, address: false, numeric: false))
    }
    precondition(P.FieldHint.oneTimeCode.showsAutoFillBar(
      sendsMessage: false, loginAction: false, address: false, numeric: true))
    precondition(P.FieldHint.username.showsAutoFillBar(
      sendsMessage: false, loginAction: false, address: true, numeric: false))
    precondition(!P.FieldHint.none.showsAutoFillBar(
      sendsMessage: false, loginAction: true, address: true, numeric: true))
    precondition(P.FieldHint.protected.showsAutoFillBar(
      sendsMessage: true, loginAction: false, address: false, numeric: false))
    let explicit: (Bool, Bool, Bool, Bool, P.FieldHint) -> Bool = {
      P.allowsExplicitLatinSuggestion(manualAllowed: $0, sendsMessage: $1,
        ordinaryComposerKeyboard: $2, ordinaryComposerContent: $3, hint: $4)
    }
    precondition(explicit(true, false, false, false, .none)) // ordinary existing host
    precondition(explicit(true, true, true, true, .none)) // WhatsApp-style send field
    precondition(explicit(false, true, true, true, .none)) // ordinary ASCII Send
    precondition(explicit(false, true, true, true, .username)) // weak hint on Send composer
    precondition(!explicit(false, false, true, true, .username)) // login or unknown action
    precondition(!explicit(false, true, false, true, .username)) // email/numeric/etc.
    precondition(!explicit(false, true, true, false, .none)) // nonordinary content
    precondition(!explicit(false, true, true, true, .oneTimeCode))
    precondition(!explicit(false, true, true, true, .protected))
    precondition(!explicit(true, true, true, true, .protected))
    // Representative host fixtures, not a claim about actual ChatGPT traits.
    func defaultComposer(_ keyboard: Bool, _ content: Bool, _ hint: P.FieldHint) -> Bool {
      P.allowsExplicitLatinSuggestion(manualAllowed: false, sendsMessage: false,
        ordinaryComposerKeyboard: keyboard, ordinaryComposerContent: content, hint: hint,
        defaultReturn: true)
    }
    precondition(defaultComposer(true, true, .none))
    precondition(!defaultComposer(true, true, .username))
    precondition(!defaultComposer(true, true, .protected))
    precondition(!defaultComposer(true, true, .oneTimeCode))
    precondition(!defaultComposer(false, true, .none))
    precondition(!defaultComposer(true, false, .none))
    // Actual typed access policy, independent of application or keyboard language.
    let normalAccess = P.HostSuggestionAccess(manual: true, explicitLatin: true,
      autoFillBar: false, taggedField: false)
    let weakSendAccess = P.HostSuggestionAccess(manual: false, explicitLatin: true,
      autoFillBar: false, taggedField: true)
    let restrictedAccess = P.HostSuggestionAccess(manual: false, explicitLatin: false,
      autoFillBar: true, taggedField: true)
    let restrictedHintAccess = P.HostSuggestionAccess(manual: false, explicitLatin: false,
      autoFillBar: false, taggedField: true)
    for safe in [normalAccess, weakSendAccess] {
      precondition(safe.canProbeContext)
      for denied in [restrictedAccess, restrictedHintAccess] {
        precondition(!denied.canProbeContext)
        precondition(safe.canAdopt(denied, verifiedNonSecure: false))
        precondition(!denied.canAdopt(safe, verifiedNonSecure: false))
        precondition(denied.canAdopt(safe, verifiedNonSecure: true))
        precondition(denied.canAdopt(denied, verifiedNonSecure: false))
      }
      precondition(safe.canAdopt(safe, verifiedNonSecure: false))
    }
    precondition(!weakSendAccess.canAdopt(normalAccess, verifiedNonSecure: false))
    precondition(weakSendAccess.canAdopt(normalAccess, verifiedNonSecure: true))
    precondition(normalAccess.canAdopt(weakSendAccess, verifiedNonSecure: false))
    precondition(!weakSendAccess.manual && weakSendAccess.explicitLatin)
    print("28 typed host access transitions passed")
    #if !APPSTORE
    typealias D = KeyboardFieldDiagnosticContext
    var reads = 0
    func capture(_ ca: Bool, _ ch: Bool, _ la: Bool, _ lh: Bool, _ secureVerified: Bool) -> D {
      D.capture(cachedAllowed: ca, cachedHint: ch, liveAllowed: la,
                liveHint: lh, verifiedNonSecure: secureVerified) {
        reads += 1
        return (false, true, false)
      }
    }
    // Restricted stage never reads even availability; no sensitive category is rendered.
    precondition(capture(false, false, false, false, false) == .restrictedCached)
    precondition(capture(true, false, false, false, false) == .restrictedLive)
    precondition(capture(false, true, false, true, true) == .restrictedHint)
    precondition(capture(true, false, false, true, true) == .restrictedHint)
    precondition(capture(false, false, false, true, true) == .restrictedCached)
    precondition(capture(false, true, false, false, true) == .restrictedCached)
    precondition(capture(false, true, false, true, false) == .restrictedCached)
    precondition(capture(true, false, false, true, false) == .restrictedLive)
    precondition(capture(false, false, true, false, true) == .restrictedCachedMismatch)
    precondition(capture(false, false, true, false, false) == .restrictedCached)
    precondition(capture(true, false, true, false, false) == .unavailable)
    precondition(D.restrictedCachedMismatch.hiddenLines == ["Restricted · cached mismatch"])
    precondition(reads == 0)
    precondition(D.restrictedCached.hiddenLines == ["Restricted · cached"])
    precondition(D.restrictedLive.hiddenLines == ["Restricted · live"])
    precondition(D.restrictedHint.hiddenLines == ["Restricted · hint"])
    precondition(D.unavailable.hiddenLines == ["Unavailable"])
    let normal = capture(true, false, true, false, true)
    precondition(normal == .available(before: false, after: true, selection: false))
    precondition(normal.hiddenLines == nil && reads == 1)
    precondition(D.capture(cachedAllowed: true, cachedHint: false, liveAllowed: true,
      liveHint: false, verifiedNonSecure: true) { (false, false, false) }
      == .available(before: false, after: false, selection: false))
    print("20 private diagnostic reason/read-order checks passed")
    #endif
    print("Keyboard hold, chat toolbar, explicit Latin and credential routing checks passed")
  }
}
