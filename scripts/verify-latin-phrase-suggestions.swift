import Foundation

@main
struct VerifyLatinPhraseSuggestions {
  static func main() {
    typealias P = LatinPhraseSuggestionPolicy
    let positive: [(String, String, String)] = [
      ("blackheart", "blackheart", "black heart"),
      ("Send BLACKHEART", "BLACKHEART", "BLACK HEART"),
      ("In Hong Keng", "Hong Keng", "Hong Kong"),
      ("Hong kong", "Hong kong", "Hong Kong"),
      ("Meet in hong kong", "hong kong", "Hong Kong"),
      ("New york city", "New york city", "New York City"),
      ("They moved to costa rica", "costa rica", "Costa Rica"),
      ("hong knog", "hong knog", "Hong Kong"),
      ("We visited New Yrok City", "New Yrok City", "New York City"),
      ("Talk to you in United Arab Emriates", "United Arab Emriates", "United Arab Emirates"),
      ("goodmorning", "goodmorning", "good morning"),
    ]
    for (context, source, replacement) in positive {
      precondition(P.suggestion(before: context) == .init(source: source, replacement: replacement),
                   "Missing expected phrase for \(context)")
    }
    for value in ["black heart", "heart", "household", "Keng", "Hong Kong",
                  "Hong  Keng", "Hong\nKeng", "@blackheart", "user@blackheart",
                  "https://blackheart", "note.blackheart", "blackheart.", "1blackheart",
                  "香港blackheart", "New Yrok Cuty", String(repeating: "a", count: 60) + "blackheart"] {
      precondition(P.suggestion(before: value) == nil, "Unsafe offer for \(value)")
    }
    for hold in ["HONG KONG", "New York City", "Good morning", "good morning", "HK"] {
      precondition(P.suggestion(before: hold) == nil)
    }
    precondition(P.suggestion(before: "Hong kong", allowsEnglishPhrases: false)
      == .init(source: "Hong kong", replacement: "Hong Kong"))
    precondition(P.suggestion(before: "Hong Keng", allowsEnglishPhrases: false)
      == .init(source: "Hong Keng", replacement: "Hong Kong"))
    precondition(P.suggestion(before: "blackheart", allowsEnglishPhrases: false) == nil)
    precondition(P.suggestion(before: "good mornign", allowsEnglishPhrases: false) == nil)
    precondition(!P.canReplace("Hong kong", before: "Hong kong", after: ".org", selection: nil))
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: "er", selection: nil))
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: ".com", selection: nil))
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: nil, selection: "selection"))
    precondition(!P.canReplace("Hong Keng", before: "Other document", after: nil, selection: nil))
    precondition(P.canReplace("Hong Keng", before: "In Hong Keng", after: " to visit", selection: nil))
    func variants(_ word: String, _ prefix: [String], _ suffix: [String]) -> [P.Variant] {
      switch (word, prefix.last, suffix.first) {
      case ("hert", "broken", _): [.init(word: "heart", score: 55), .init(word: "hurt", score: 37)]
      case ("hert", "badly", _): [.init(word: "hurt", score: 55), .init(word: "heart", score: 37)]
      case ("lgiht", _, _): [.init(word: "light", score: 50)]
      case ("bule", _, "winter"): [.init(word: "blue", score: 50)]
      case ("brötcehn", _, _): [.init(word: "brötchen", score: 50)]
      case ("unkown", _, _): [.init(word: "unknown", score: 50), .init(word: "unown", score: 50)]
      default: []
      }
    }
    for (input, expected) in [
      ("broken hert", "broken heart"), ("badly hert", "badly hurt"),
      ("soft winter lgiht", "soft winter light"), ("bule winter light", "blue winter light"),
      ("frische brötcehn", "frische brötchen"),
    ] {
      precondition(P.contextualSuggestion(before: input, variants: variants)
        == .init(source: input, replacement: expected), "No corpus-backed correction for \(input)")
      precondition(P.isContextualReplacement(input, with: expected))
    }
    precondition(P.contextualSuggestion(before: "broken heart", variants: variants) == nil)
    precondition(P.contextualSuggestion(before: "really unkown", variants: variants) == nil)
    precondition(P.contextualSuggestion(before: "@broken hert", variants: variants) == nil)
    precondition(!P.isContextualReplacement("bule winter lgiht", with: "blue winter light"))
    precondition(P.distinctCaseCorrection("Hong Kong", phrase: "HONG KONG") == nil)
    precondition(P.distinctCaseCorrection("German", phrase: nil) == "German")
    precondition(P.distinctCaseCorrection("Straße", phrase: "Straßenbahn") == "Straße")
    precondition(!P.isDistinctCompletion("gErMaN", from: ["German"]))
    precondition(P.isDistinctCompletion("Gitarre", from: ["Gitarren", "Guitar"]))
    precondition(P.isDistinctCompletion("結他", from: ["吉他"]))
    print("Latin phrase and distinct candidate checks passed")
  }
}
