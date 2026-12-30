import Foundation
@main struct VerifyFinalDictationDelivery {
  static func main() {
    typealias Gate = FinalDictationDeliveryGate
    struct Receipt: Equatable { let document: Int; let suffix: String }
    let before = Receipt(document:1,suffix:"old"), expected = Receipt(document:1,suffix:"old text")
    let changed = Receipt(document:2,suffix:"old text")
    var events = [String](), claimed = false
    func attempt(_ receipt: Receipt?, ack: Bool = true, target: Receipt = expected) -> Gate.Outcome {
      Gate.attempt(before:before,expected:target,claim:{
        events.append("claim"); guard !claimed else { return false }; claimed=true; return true
      }, write:{events.append("write")}, verify:{events.append("verify"); return receipt},
      acknowledge:{events.append("ack"); return ack})
    }
    func reset() {events.removeAll(); claimed=false}
    precondition(attempt(expected) == .confirmed && events == ["claim","write","verify","ack"])
    events.removeAll(); precondition(attempt(expected) == .uncertain && events == ["claim"])
    reset(); precondition(attempt(before) == .uncertain && events == ["claim","write","verify"])
    events.removeAll(); precondition(attempt(expected) == .uncertain && events == ["claim"])
    reset(); precondition(attempt(nil) == .uncertain && events == ["claim","write","verify"])
    reset(); precondition(attempt(changed) == .uncertain && events == ["claim","write","verify"])
    reset(); precondition(attempt(expected,ack:false) == .uncertain && events == ["claim","write","verify","ack"])
    reset(); precondition(attempt(before,target:before) == .notAttempted && events.isEmpty)
    print("PASS 8/8 final delivery receipt, refusal, stale host and at-most-once checks")
  }
}
