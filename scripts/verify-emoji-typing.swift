import Foundation

@main
struct VerifyEmojiTyping {
  static func main() {
    let index = EmojiTypingIndex(entries: [
      (name: "guitar", emoji: "🎸", keywords: "instrument | Gitarre | music"),
      (name: "black heart", emoji: "🖤", keywords: "heart | black"),
      (name: "red heart", emoji: "❤️", keywords: "heart | music"),
      (name: "grinning face", emoji: "😀", keywords: "grin | Guitar | 笑臉"),
      (name: "smiling face with sunglasses", emoji: "😎", keywords: "cool | sunglasses")
    ])
    precondition(index.suggestion(for: "guitar") == "🎸")
    precondition(index.suggestion(for: "Guitar") == "🎸")
    precondition(index.suggestion(for: "blackheart") == "🖤")
    precondition(index.suggestion(for: "gitarre") == "🎸")
    precondition(index.suggestion(for: "cool") == "😎")
    precondition(index.suggestion(for: "music") == nil, "ambiguous annotations are not promoted")
    precondition(index.suggestion(for: "heart") == nil, "ambiguous annotations are not promoted")
    for nonMatch in ["", "gu", "guit", "guitars", "guitar1", "guitar ", "black heart", "guitarist"] {
      precondition(index.suggestion(for: nonMatch) == nil,
                   "inexact active token must not suggest emoji: \(nonMatch)")
    }
    precondition(EmojiTypingIndex(entries: []).suggestion(for: "guitar") == nil)

    let canReplace = LatinWordSuggestionPolicy.canAutomaticallyReplace
    precondition(canReplace("guitar", "play guitar", nil, nil))
    precondition(canReplace("blackheart", "send blackheart", " today", nil))
    precondition(!canReplace("guitar", "play piano", nil, nil))
    precondition(!canReplace("guitar", "play guitar ", nil, nil))
    precondition(!canReplace("guitar", "play guitar", "ist", nil))
    precondition(!canReplace("guitar", "play guitar", nil, "selected"))
    precondition(!canReplace("guitar", "name@guitar", nil, nil))
    print("Offline exact emoji typing and safe replacement policy verified")
  }
}
