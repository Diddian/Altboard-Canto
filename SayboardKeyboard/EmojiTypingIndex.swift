import Foundation

/// One exact, offline lookup per word; unlike the picker, never matches partial keywords.
struct EmojiTypingIndex: Sendable {
  private let words: [String: String]

  init(entries: [(name: String, emoji: String, keywords: String)]) {
    var names = [String: String]()
    var joinedNames = [String: String]()
    var keywordMatches = [String: String]()
    var ambiguousKeywords = Set<String>()

    for entry in entries {
      if let key = Self.key(entry.name) {
        names[key] = names[key] ?? entry.emoji
      } else {
        let terms = entry.name.split(whereSeparator: \.isWhitespace)
        if terms.count > 1, let key = Self.key(terms.joined()) {
          joinedNames[key] = joinedNames[key] ?? entry.emoji
        }
      }

      for annotation in entry.keywords.split(separator: "|") {
        guard let key = Self.key(String(annotation).trimmingCharacters(in: .whitespaces)),
              !ambiguousKeywords.contains(key) else { continue }
        if let prior = keywordMatches[key], prior != entry.emoji {
          keywordMatches.removeValue(forKey: key)
          ambiguousKeywords.insert(key)
        } else {
          keywordMatches[key] = entry.emoji
        }
      }
    }

    self.words = names.merging(joinedNames) { first, _ in first }
      .merging(keywordMatches) { first, _ in first }
  }

  func suggestion(for word: String) -> String? {
    guard let key = Self.key(word) else { return nil }
    return self.words[key]
  }

  private static func key(_ word: String) -> String? {
    guard (3...32).contains(word.count), word.allSatisfy(\.isLetter) else { return nil }
    return word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                        locale: Locale(identifier: "en_US_POSIX"))
  }
}
