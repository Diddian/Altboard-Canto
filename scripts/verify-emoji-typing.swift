import Foundation

@main
struct VerifyEmojiTyping {
  static func main() {
    let index = EmojiTypingIndex(entries: [
      (name: "guitar", emoji: "🎸", keywords: "instrument | Gitarre | music | 結他 | 吉他 | 電結他 | 电吉他"),
      (name: "black heart", emoji: "🖤", keywords: "heart | black | schwarzes Herz | 黑心"),
      (name: "red heart", emoji: "❤️", keywords: "heart | music"),
      (name: "grinning face", emoji: "😀", keywords: "grin | Guitar | 笑臉"),
      (name: "smiling face with sunglasses", emoji: "😎", keywords: "cool | sunglasses"),
      (name: "flag: Hong Kong SAR China", emoji: "🇭🇰", keywords: "香港 | Hongkong | flag"),
      (name: "flag: Japan", emoji: "🇯🇵", keywords: "日本 | flag"),
      (name: "flag: Germany", emoji: "🇩🇪", keywords: "Deutschland | 德國 | 德国 | flag"),
      (name: "flag: United States", emoji: "🇺🇸", keywords: "美国"),
      (name: "flag: Türkiye", emoji: "🇹🇷", keywords: "Turkey"),
      (name: "turkey", emoji: "🦃", keywords: "bird"),
      (name: "Japanese castle", emoji: "🏯", keywords: "日本 | Deutschland")
    ])
    precondition(index.suggestion(for: "guitar") == "🎸")
    precondition(index.suggestion(for: "Guitar") == "🎸")
    precondition(index.suggestion(for: "blackheart") == "🖤")
    precondition(index.suggestion(for: "gitarre") == "🎸")
    precondition(index.suggestion(for: "GITARRE") == "🎸")
    precondition(index.suggestion(for: "結他") == "🎸")
    precondition(index.suggestion(for: "吉他") == "🎸")
    precondition(index.suggestion(for: "black heart") == "🖤")
    precondition(index.suggestion(for: "schwarzes Herz") == "🖤")
    precondition(index.suggestion(for: "cool") == "😎")
    precondition(index.suggestion(for: "music") == nil, "ambiguous annotations are not promoted")
    precondition(index.suggestion(for: "heart") == nil, "ambiguous annotations are not promoted")
    for nonMatch in ["", "gu", "guit", "guitars", "guitar1", "guitar ", "black  heart", "guitarist", "結", "吉"] {
      precondition(index.suggestion(for: nonMatch) == nil,
                   "inexact active token must not suggest emoji: \(nonMatch)")
    }
    precondition(EmojiTypingIndex(entries: []).suggestion(for: "guitar") == nil)

    for input in ["HK", "Hong kong", "Hong Kong", "Hongkong", "香港"] {
      let match = EmojiTypingIndex.Match(source: input, emoji: "🇭🇰")
      precondition(index.suggestion(for: input) == "🇭🇰")
      precondition(index.match(before: input) == match)
      precondition(index.canReplace(match, before: input, after: " now", selection: nil))
      precondition(!index.canReplace(match, before: input, after: ".com", selection: nil))
      precondition(!index.canReplace(match, before: input, after: nil, selection: "text"))
    }
    for input in ["hk", "Hk", "US", "DE", "JP", "https://HK", "wordHK", "#HK", "HK1", "Hong Konger"] {
      precondition(index.match(before: input) == nil, "Unsafe flag candidate: \(input)")
    }
    precondition(EmojiTypingIndex(entries: []).suggestion(for: "HK") == nil)
    precondition(index.match(before: "go to Japan") == .init(source: "Japan", emoji: "🇯🇵"))
    precondition(index.suggestion(for: "Deutschland") == "🇩🇪")
    precondition(index.suggestion(for: "德國") == "🇩🇪")
    precondition(index.suggestion(for: "Turkey") == "🦃")
    precondition(index.suggestion(for: "日本") == "🇯🇵", "territory alias wins over a landmark keyword")
    precondition(index.suggestion(for: "德国") == "🇩🇪")
    precondition(index.suggestion(for: "flag") == nil, "shared flag labels stay ambiguous")
    let gothicHeart = EmojiTypingIndex.Match(source: "black heart", emoji: "🖤")
    let cantoneseGuitar = EmojiTypingIndex.Match(source: "結他", emoji: "🎸")
    precondition(index.match(before: "send black heart") == gothicHeart)
    precondition(index.match(before: "send black heart ") == nil)
    precondition(index.match(before: "我學結他") == cantoneseGuitar)
    precondition(index.match(before: "我學電結他") == .init(source: "電結他", emoji: "🎸"))
    precondition(index.match(before: "学电吉他") == .init(source: "电吉他", emoji: "🎸"))
    precondition(index.match(before: "I play Gitarre") == .init(source: "Gitarre", emoji: "🎸"))
    precondition(index.match(before: "name@guitar") == nil)
    precondition(index.match(before: "https://black heart") == nil)
    precondition(index.match(before: "user@結他") == nil)
    precondition(index.match(before: "#結他") == nil)
    precondition(index.match(before: "user@電結他") == nil)
    precondition(index.match(before: "#我學結他") == nil)
    precondition(index.canReplace(gothicHeart, before: "send black heart", after: " now", selection: nil))
    precondition(index.canReplace(cantoneseGuitar, before: "我學結他", after: "。", selection: nil))
    precondition(!index.canReplace(gothicHeart, before: "send black hearts", after: nil, selection: nil))
    precondition(!index.canReplace(cantoneseGuitar, before: "我學結他", after: "手", selection: nil))
    precondition(!index.canReplace(cantoneseGuitar, before: "我學結他", after: nil, selection: "手"))
    precondition(!index.canReplace(cantoneseGuitar, before: "我學電結他", after: nil, selection: nil))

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
