import Foundation
@main struct VerifyPhraseReplacement {
  static func main() {
    typealias P = CantonesePhraseReplacementPolicy
    let checks: [(String,Bool)] = [
      ("explicit spaced conversion", P.canReplace("Nei meng ngo", with:"你明我", before:"previous Nei meng ngo",after:"",selection:nil)),
      ("literal English remains", P.canReplace("ngo gor ideal",with:"我個 ideal",before:"ngo gor ideal",after:"",selection:nil)),
      ("actual surplus remains",P.canReplace("diuuuu",with:"屌uuu",before:"diuuuu",after:"",selection:nil)),
      ("repeated Han",P.canReplace("diuuuu",with:"屌屌屌屌",before:"diuuuu",after:"",selection:nil)),
      ("punctuation unchanged",P.canReplace("dukkk???",with:"得得得???",before:"dukkk???",after:"",selection:nil)),
      ("selection denied",!P.canReplace("ngo",with:"我",before:"ngo",after:"",selection:"x")),
      ("stale suffix denied",!P.canReplace("ngo",with:"我",before:"nei",after:"",selection:nil)),
      ("missing context denied",!P.canReplace("ngo",with:"我",before:nil,after:nil,selection:nil)),
      ("unexpected punctuation denied",!P.canReplace("dukkk???",with:"得!",before:"dukkk???",after:"",selection:nil)),
      ("new Latin text denied",!P.canReplace("ngo gor ideal",with:"我個 other",before:"ngo gor ideal",after:"",selection:nil)),
      ("invalid target denied",!P.canReplace("ngo",with:"😄",before:"ngo",after:"",selection:nil)),
      ("no Han denied",!P.canReplace("ngo",with:"ngo",before:"ngo",after:"",selection:nil)),
      ("partial word prefix denied",!P.canReplace("ngo",with:"我",before:"xngo",after:"",selection:nil)),
      ("partial word suffix denied",!P.canReplace("ngo",with:"我",before:"ngo",after:"x",selection:nil)),
      ("111-character owned source accepted",P.canReplace(String(repeating:"a",count:111),with:"我",before:String(repeating:"a",count:111),after:"",selection:nil)),
      ("duplicate English denied",!P.canReplace("ngo ideal",with:"我 ideal ideal",before:"ngo ideal",after:"",selection:nil)),
      ("reordered English denied",!P.canReplace("ngo sample app",with:"我 app sample",before:"ngo sample app",after:"",selection:nil)),
      ("original English case preserved",P.canReplace("ngoIdeal",with:"我 Ideal",before:"ngoIdeal",after:"",selection:nil)),
      ("case mutation denied",!P.canReplace("ngoIdeal",with:"我 ideal",before:"ngoIdeal",after:"",selection:nil)),
      ("oversize denied",!P.canReplace(String(repeating:"a",count:257),with:"我",before:String(repeating:"a",count:257),after:"",selection:nil))
    ]
    for (name,passed) in checks { precondition(passed,name); print("PASS \(name)") }
    print("PASS \(checks.count)/\(checks.count)")
  }
}
