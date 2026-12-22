import Foundation

/// A small, offline phrase vocabulary for high-confidence, tap-only corrections.
/// The keyboard's existing Latin lexicon continues to own general word completion.
enum LatinPhraseSuggestionPolicy {
  struct Match: Equatable {
    let source: String
    let replacement: String
  }

  private static let phrases = [
    "black heart", "broken heart", "red heart", "white heart", "blue heart",
    "green heart", "purple heart", "yellow heart", "good morning", "good night",
    "thank you", "see you later", "happy birthday", "best regards", "no problem",
    "Hong Kong", "New York", "New York City", "Los Angeles", "San Francisco",
    "United Kingdom", "United States", "United Arab Emirates", "South Korea",
    "New Zealand", "South Africa", "Costa Rica", "Buenos Aires", "Mexico City",
    "Ho Chi Minh", "Hong Kong Island",
  ]

  private struct Entry {
    let surface: String
    let words: [String]
  }

  private static let entries = phrases.map { value in
    Entry(surface: value, words: value.lowercased().split(separator: " ").map(String.init))
  }
  private static let compact = Dictionary(uniqueKeysWithValues: entries.map {
    ($0.words.joined(), $0.surface)
  })

  static func suggestion(before: String?) -> Match? {
    guard let before else { return nil }
    // Read a bounded tail, but validate any proposed span against the actual host.
    let words = before.suffix(48).split(separator: " ", omittingEmptySubsequences: false)
    guard let final = words.last else { return nil }
    let finalWord = String(final.reversed().prefix(while: isLetter).reversed())
    guard !finalWord.isEmpty else { return nil }

    // Longest span wins, provided exactly one word is one edit away.
    for count in [3, 2] where words.count >= count {
      var tail = words.suffix(count).map(String.init)
      if let first = tail.first {
        tail[0] = String(first.reversed().prefix(while: isLetter).reversed())
      }
      guard tail.allSatisfy({ (2...20).contains($0.count) && $0.allSatisfy(isLetter) }) else {
        continue
      }
      let source = tail.joined(separator: " ")
      guard canReplace(source, before: before, after: nil, selection: nil) else { continue }
      let normalized = tail.map { $0.lowercased() }
      var found: String?
      var ambiguous = false
      for entry in entries where entry.words.count == count {
        let changes = (0..<count).filter { normalized[$0] != entry.words[$0] }
        if changes.isEmpty {
          // A correct known phrase is never corrected into another one.
          return nil
        }
        guard changes.count == 1, let index = changes.first,
              normalized[index].count >= 3, entry.words[index].count >= 3,
              LatinWordSuggestionPolicy.oneEditApart(normalized[index], entry.words[index])
        else { continue }
        if found != nil { ambiguous = true; break }
        found = entry.surface
      }
      if let found, !ambiguous {
        return Match(source: source, replacement: capitalization(found, source: source))
      }
    }

    guard let split = compact[finalWord.lowercased()],
          canReplace(finalWord, before: before, after: nil, selection: nil) else { return nil }
    return Match(source: finalWord, replacement: capitalization(split, source: finalWord))
  }

  static func canReplace(_ source: String, before: String?, after: String?,
                         selection: String?) -> Bool {
    guard let before, before.hasSuffix(source), selection?.isEmpty != false,
          (4...48).contains(source.count) else { return false }
    let parts = source.split(separator: " ", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count),
          parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(isLetter) }) else { return false }
    // Refuse to touch URLs, tags, usernames, mid-word text or a live selection.
    return before.dropLast(source.count).last.map(isBoundary) != false
      && (after?.first).map(isBoundary) != false
  }

  private static func capitalization(_ value: String, source: String) -> String {
    if source == source.uppercased() { return value.uppercased() }
    // Keep place names canonical; preserve initial uppercase for ordinary phrases.
    return source.first?.isUppercase == true
      ? value.prefix(1).uppercased() + value.dropFirst() : value
  }

  private static func isLetter(_ value: Character) -> Bool {
    value.isASCII && value.isLetter
  }

  private static func isBoundary(_ value: Character) -> Bool {
    value.isWhitespace || ",!?;:()[]{}“”‘’\"".contains(value)
  }
}
