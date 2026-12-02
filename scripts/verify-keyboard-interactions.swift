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
    precondition(P.soundGain(Int.min) == -30)
    precondition(P.soundGain(Int.max) == 0)
    precondition(P.soundGain(-11) == -12)
    precondition(P.soundGain(-9) == -10)
    precondition(P.modifierDefaultGain == -12 && P.deleteDefaultGain == -14)
    for kind in ["modifier", "delete"] {
      precondition(P.soundResource(kind: kind, gain: 0) == "altboard-key-" + kind)
      for level in stride(from: -30, through: -2, by: 2) {
        precondition(P.soundResource(kind: kind, gain: level) == "altboard-key-" + kind + "-gain-" + String(-level))
      }
    }
    print("Keyboard interaction range, quantization and resource names PASS")
  }
}
