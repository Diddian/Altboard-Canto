import Foundation
@main struct VerifyVoiceProgressText {
  static func main() {
    typealias P = VoiceProgressTextPolicy
    let long = "START " + String(repeating:"廣東話 test ",count:400) + " END"
    let received=P.admitted(long)
    precondition(received.text == long && !received.limited)
    precondition(P.admitted(nil,previous:long).text==long)
    let huge=String(repeating:"廣",count:P.textByteLimit)
    let limited=P.admitted(huge,previous:long)
    precondition(limited.text==long && limited.limited)
    precondition(P.admitted(huge).text==nil && P.admitted(huge).limited)
    precondition(P.admitted(String(repeating:"a",count:P.textByteLimit)).text?.utf8.count==P.textByteLimit)
    print("PASS 5/5 complete original progress, no silent clipping, bounded overflow")
  }
}
