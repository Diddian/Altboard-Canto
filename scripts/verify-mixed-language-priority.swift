import Foundation
@main struct VerifyMixedLanguagePriority {
  static func main() {
    let choose = LanguagePriority.latinCodesForMixedEvidence
    precondition(choose(["yue", "en", "de"], true).isEmpty)
    precondition(choose(["yue", "en", "de"], false) == ["en", "de"])
    precondition(choose(["en", "yue", "de"], true) == ["en"])
    precondition(choose(["de", "yue", "en"], true) == ["de"])
    precondition(choose(["de", "en", "yue"], true) == ["de", "en"])
    precondition(choose(["zh-HK", "en", "de"], true).isEmpty)
    precondition(choose(["yue"], false).isEmpty)
    let P = LatinPhraseSuggestionPolicy.self
    precondition(P.suggestion(before: "Hong kong", caseOnly: true) == .init(source: "Hong kong", replacement: "Hong Kong"))
    precondition(P.suggestion(before: "Hong Kong", caseOnly: true) == nil)
    precondition(P.suggestion(before: "HONG KONG", caseOnly: true) == nil)
    precondition(P.suggestion(before: "Hong Keng", caseOnly: true) == nil)
    precondition(P.suggestion(before: "Hongkong", caseOnly: true) == nil)
    precondition(P.suggestion(before: "@Hong kong", caseOnly: true) == nil)
    precondition(!P.canReplace("Hong kong", before: "Hong kong", after: ".com", selection: nil))
    let index = EmojiTypingIndex(entries: [("flag: Hong Kong SAR China", "🇭🇰", "香港")])
    for value in ["HK", "Hong kong", "Hong Kong"] {
      precondition(index.match(before: value) == .init(source: value, emoji: "🇭🇰"))
    }
    precondition(index.match(before: "user@HK") == nil)
    precondition(index.match(before: "hk") == nil)
    print("Mixed language ordering and independent canonical casing/HK flag: 19/19")
  }
}
