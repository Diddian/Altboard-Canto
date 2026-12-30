import Foundation

@main struct VerifySpacedCantonese {
  static func main() {
    let id = UUID(), epoch = UUID()
    func caret(_ before: String?, _ after: String? = "", document: UUID? = nil,
               nonce: UUID? = nil) -> ChineseShapeBoundaryPolicy.Caret {
      .init(document: document ?? id, epoch: nonce ?? epoch, before: before, after: after)
    }
    let prefix = SpacedCantonesePrefix(literal: "Nei ", caret: caret("previous Nei "))
    let checks: [(String, Bool)] = [
      ("same owner, preserve case", prefix.fullInput("meng", at: caret("previous Nei Meng")) == "Nei Meng"),
      ("changed document", prefix.fullInput("meng", at: caret("previous Nei meng", document: UUID())) == nil),
      ("changed epoch", prefix.fullInput("meng", at: caret("previous Nei meng", nonce: UUID())) == nil),
      ("changed suffix", prefix.fullInput("meng", at: caret("previous Nei mIng")) == nil),
      ("changed following text", prefix.fullInput("meng", at: caret("previous Nei meng", "changed")) == nil),
      ("unavailable or restricted context", prefix.fullInput("meng", at: nil) == nil),
      ("truncated host context", prefix.fullInput("meng", at: caret("Nei meng")) == nil),
      ("tone marker left to legacy", prefix.fullInput("meng1", at: caret("previous Nei meng1")) == nil),
      ("empty current context", prefix.fullInput("", at: caret("previous Nei ")) == nil)
    ]
    for (name, passed) in checks {
      precondition(passed, name)
      print("PASS \(name)")
    }
    print("PASS \(checks.count)/\(checks.count)")
  }
}
