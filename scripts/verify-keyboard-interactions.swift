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
    print("Keyboard hold, chat toolbar, explicit Latin and credential routing checks passed")
  }
}
