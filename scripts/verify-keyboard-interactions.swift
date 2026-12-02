import Foundation

@main
struct VerifyKeyboardInteractions {
  static func main() {
    typealias P = KeyboardInteractionPolicy
    precondition(P.defaultHoldMilliseconds == 350)
    precondition(P.holdMilliseconds(Int.min) == 200)
    precondition(P.holdMilliseconds(Int.max) == 800)
    precondition(P.holdMilliseconds(312) == 300)
    precondition(P.holdMilliseconds(313) == 325)
    for value in stride(from: 200, through: 800, by: 25) {
      precondition(P.holdMilliseconds(value) == value)
    }
    print("Keyboard hold range and quantization PASS")
  }
}
