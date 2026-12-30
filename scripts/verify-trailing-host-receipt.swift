import Foundation
@main struct TrailingHostReceipt {
  static func main() {
    typealias P = ChineseShapeBoundaryPolicy
    let doc=UUID(), epoch=UUID()
    func caret(_ before:String?, _ after:String?="", document:UUID?=nil, generation:UUID?=nil)->P.Caret {
      .init(document:document ?? doc,epoch:generation ?? epoch,before:before,after:after)
    }
    let prior=caret("word nei")
    func check(_ actual:P.Caret?,_ expected:Bool){precondition(P.confirmsTrailingReplacement(original:prior,current:actual,typed:"nei",replacement:"你")==expected)}
    check(caret("word 你"),true)
    check(caret("long earlier word 你"),true)
    check(prior,false)
    check(caret("word n你"),false)
    check(caret("你"),false)
    check(caret("word 你","changed"),false)
    check(caret("word 你",document:UUID()),false)
    check(caret("word 你",generation:UUID()),false)
    check(nil,false)
    print("PASS 9/9 exact host receipt, no write, partial write, changed owner")
  }
}
