import Foundation

/// A small, offline phrase vocabulary for high-confidence, tap-only corrections.
/// The keyboard's existing Latin lexicon continues to own general word completion.
enum LatinPhraseSuggestionPolicy {
  struct Match: Equatable {
    let source: String
    let replacement: String
  }

  /// A whole-phrase action subsumes the same case-only target. Compare only
  /// displayed actions; hidden preferences are already applied at the caller.
  static func distinctCaseCorrection(_ correction: String?, phrase: String?) -> String? {
    guard let correction, isDistinctCompletion(correction, from: [phrase].compactMap({ $0 })) else { return nil }
    return correction
  }

  static func isDistinctCompletion(_ candidate: String, from displayed: [String]) -> Bool {
    !displayed.contains { candidate.caseInsensitiveCompare($0) == .orderedSame }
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
    var isProperName: Bool { surface.first?.isUppercase == true }
  }

  private static let entries = phrases.map { value in
    Entry(surface: value, words: value.lowercased().split(separator: " ").map(String.init))
  }
  private static let compact = Dictionary(uniqueKeysWithValues: entries.map {
    ($0.words.joined(), $0)
  })

  static func suggestion(before: String?, allowsEnglishPhrases: Bool = true,
                         caseOnly: Bool = false) -> Match? {
    guard let before else { return nil }
    // Read a bounded tail, but validate any proposed span against the actual host.
    let words = before.suffix(48).split(separator: " ", omittingEmptySubsequences: false)
    guard let final = words.last else { return nil }
    let finalWord = String(final.reversed().prefix(while: isLetter).reversed())
    guard !finalWord.isEmpty else { return nil }

    // Prefer the longest exact known name (including case-only fixes), then
    // unambiguous spans with exactly one word one edit away.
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
      if let exact = entries.first(where: { $0.words == normalized }) {
        guard exact.isProperName, source != exact.surface, source != source.uppercased()
        else { return nil }
        return Match(source: source, replacement: exact.surface)
      }
      if caseOnly { continue }
      var found: String?
      var ambiguous = false
      for entry in entries where entry.words.count == count && (entry.isProperName || allowsEnglishPhrases) {
        let changes = (0..<count).filter { normalized[$0] != entry.words[$0] }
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

    guard !caseOnly, let split = compact[finalWord.lowercased()], (split.isProperName || allowsEnglishPhrases),
          canReplace(finalWord, before: before, after: nil, selection: nil) else { return nil }
    return Match(source: finalWord, replacement: capitalization(split.surface, source: finalWord))
  }

  struct Variant {
    let word: String
    let score: Int
  }

  /// Correct one token of a real two- or three-word span, using candidates
  /// from the selected language dictionaries, not the editorial vocabulary.
  static func contextualSuggestion(
    before: String?, variants: (String, [String], [String]) -> [Variant]
  ) -> Match? {
    guard let before else { return nil }
    var tokens = before.suffix(48).split(separator: " ", omittingEmptySubsequences: false)
      .suffix(3).map(String.init)
    guard tokens.count >= 2 else { return nil }
    if let first = tokens.first {
      tokens[0] = String(first.reversed().prefix(while: isLetter).reversed())
    }
    while tokens.count >= 2 && !tokens.allSatisfy({
      (1...24).contains($0.count) && $0.allSatisfy(isLetter)
    }) { tokens.removeFirst() }
    guard tokens.count >= 2 else { return nil }
    let source = tokens.joined(separator: " ")
    guard canReplace(source, before: before, after: nil, selection: nil) else { return nil }

    var results: [String: (surface: String, score: Int)] = [:]
    for index in tokens.indices.reversed() where tokens[index].count >= 3 {
      let typed = tokens[index]
      for variant in variants(typed, Array(tokens.prefix(index)),
                              Array(tokens.suffix(tokens.count - index - 1))).prefix(8) {
        guard (3...24).contains(variant.word.count), variant.word.allSatisfy(isLetter),
              LatinWordSuggestionPolicy.oneEditApart(typed.lowercased(), variant.word.lowercased())
        else { continue }
        var result = tokens
        result[index] = LatinWordSuggestionPolicy.matchCapitalization(variant.word, typed: typed)
        let surface = result.joined(separator: " ")
        let key = surface.lowercased()
        if (results[key]?.score ?? Int.min) < variant.score {
          results[key] = (surface, variant.score)
        }
      }
    }
    let ranked = results.values.sorted {
      $0.score == $1.score ? $0.surface < $1.surface : $0.score > $1.score
    }
    guard let best = ranked.first,
          ranked.dropFirst().first.map({ best.score - $0.score >= 4 }) != false else { return nil }
    return Match(source: source, replacement: best.surface)
  }

  static func isContextualReplacement(_ source: String, with replacement: String) -> Bool {
    let from = source.split(separator: " ", omittingEmptySubsequences: false)
    let to = replacement.split(separator: " ", omittingEmptySubsequences: false)
    guard (2...3).contains(from.count), from.count == to.count,
          to.allSatisfy({ (1...24).contains($0.count) && $0.allSatisfy(isLetter) })
    else { return false }
    let changed = from.indices.filter { from[$0].lowercased() != to[$0].lowercased() }
    guard changed.count == 1, let index = changed.first else { return false }
    return LatinWordSuggestionPolicy.oneEditApart(from[index].lowercased(), to[index].lowercased())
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
    LatinWordSuggestionPolicy.isLatinLetter(value)
  }

  private static func isBoundary(_ value: Character) -> Bool {
    value.isWhitespace || ",!?;:()[]{}“”‘’\"".contains(value)
  }
}
