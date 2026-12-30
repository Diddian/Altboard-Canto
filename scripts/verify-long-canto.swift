import Foundation
@main struct VerifyLongCantonese {
  static func main() {
    var composition = JyutpingComposition()
    for _ in 0..<256 { precondition(composition.append("a")) }
    precondition(!composition.append("a") && composition.buffer.count == 256)
    print("PASS 256-character bounded reversible composition")
    let choices:[String:[CantoneseNgramDecoder.MixedPiece]] = [
      "ngo":[.init(text:"我",romanization:"ngo5",penalty:0,imported:false)],
      "nei":[.init(text:"你",romanization:"nei5",penalty:0,imported:false)],
      "ge":[.init(text:"嘅",romanization:"ge3",penalty:0,imported:false)]
    ]
    func decode(_ source:String, partial:Bool=false) -> [CantoneseNgramDecoder.MixedResult] {
      CantoneseNgramDecoder.decodeMixed(source,limit:5, choices:{ choices[$0] ?? [] },
        frequency:{_ in 0},wordFrequency:{_ in 0},isLexical:{_,_ in false},
        recognizesLatin:{$0=="sample"},mayHaveChoice:{choices[$0] != nil},allowUnknown:partial)
    }
    let raw=String(repeating:"ngoneige",count:25)
    let result=decode(raw)
    precondition(result.first?.text == String(repeating:"我你嘅",count:25))
    precondition(result.first?.unrecognizedCount == 0)
    print("PASS 200-character rolling lattice exact full path")
    let mixed=String(repeating:"ngosamplenei",count:12)
    let target=String(repeating:"我 sample 你",count:12)
    precondition(decode(mixed).first?.text == target)
    print("PASS embedded genuine Latin words get surrounding spaces")
    let missing=String(repeating:"ngoneige",count:14)+"xxxx"
    precondition(decode(missing).isEmpty)
    let partial=decode(missing,partial:true)
    precondition(partial.first?.text.hasSuffix(" xxxx")==true && (partial.first?.unrecognizedCount ?? 0)>0)
    print("PASS unrecognized suffix remains literal and explicitly flagged")
    precondition(decode(String(repeating:"ngo",count:86)).isEmpty)
    print("PASS input beyond verified window rejected")
  }
}
