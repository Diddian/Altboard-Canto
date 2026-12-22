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
    print("Keyboard hold, chat toolbar and credential routing checks passed")
  }
}
