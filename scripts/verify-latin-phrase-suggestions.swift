import Foundation

@main
struct VerifyLatinPhraseSuggestions {
  static func main() {
    typealias P = LatinPhraseSuggestionPolicy
    let positive: [(String, String, String)] = [
      ("blackheart", "blackheart", "black heart"),
      ("Send BLACKHEART", "BLACKHEART", "BLACK HEART"),
      ("In Hong Keng", "Hong Keng", "Hong Kong"),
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
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: "er", selection: nil))
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: ".com", selection: nil))
    precondition(!P.canReplace("Hong Keng", before: "Hong Keng", after: nil, selection: "selection"))
    precondition(!P.canReplace("Hong Keng", before: "Other document", after: nil, selection: nil))
    precondition(P.canReplace("Hong Keng", before: "In Hong Keng", after: " to visit", selection: nil))
    print("Latin phrase policy: 28 checks passed")
  }
}
