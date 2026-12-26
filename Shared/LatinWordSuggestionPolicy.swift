import Foundation

enum LatinWordSuggestionPolicy {
  struct Contractions {
    private let spellings: Set<String>
    private let missingApostrophe: [String: String]

    init(_ words: [String]) {
      spellings = Set(words.map { $0.lowercased() })
      // Short forms can be ordinary words (cant, wont, were, well).
      let negatives = words.filter { $0.hasSuffix("n't") && $0.count >= 6 }
      missingApostrophe = Dictionary(negatives.map { ($0.filter { $0 != "'" }, $0) },
                                     uniquingKeysWith: { first, _ in first })
    }

    func contains(_ word: String) -> Bool {
      spellings.contains(word.lowercased().replacingOccurrences(of: "’", with: "'"))
    }

    func completion(for typed: String, codes: [String]) -> String? {
      guard codes.contains("en"), !typed.dropFirst().contains(where: \.isUppercase),
            let word = missingApostrophe[typed.lowercased()] else { return nil }
      return LatinWordSuggestionPolicy.matchCapitalization(word, typed: typed)
    }
  }

  struct CheckerLocale: Equatable {
    let preference: String
    let identifier: String
  }

  static func preferredCodes(_ preferred: [String]) -> [String] {
    LanguagePriority.typingCodes(preferred).filter { $0 != "zh" && $0 != "yue" }
  }

  static func checkerLocales(preferred: [String], available: [String]) -> [CheckerLocale] {
    let codes = preferredCodes(preferred)
    var resolved = [CheckerLocale]()
    for code in codes {
      if let identifier = available.first(where: { candidate in
        let lower = candidate.lowercased()
        return lower == code || lower.hasPrefix(code + "_") || lower.hasPrefix(code + "-")
      }) {
        resolved.append(CheckerLocale(preference: code, identifier: identifier))
      }
    }
    return resolved
  }

  static func trailingWord(in context: String?) -> String? {
    guard let context, !context.isEmpty else { return nil }
    let characters = context.reversed().prefix { character in
      isLatinLetter(character) || character == "'" || character == "’"
    }
    let word = String(characters.reversed())
    guard (2...32).contains(word.count),
          let first = word.first, let last = word.last,
          isLatinLetter(first), isLatinLetter(last) else { return nil }
    return word
  }

  static func swipeLeadingSeparator(in context: String?) -> String {
    guard let last = context?.last else { return "" }
    return isLatinLetter(last) || last.isNumber ? " " : ""
  }

  static func canReplace(_ typed: String, in context: String?) -> Bool {
    guard let context, trailingWord(in: context) == typed else { return false }
    return context.hasSuffix(typed)
  }

  /// Ordinary tapped completions permit short and explicitly capitalized tokens,
  /// but must never edit an active selection or a prefix of a larger identifier.
  static func canReplaceExplicitWord(
    _ typed: String, before: String?, after: String?, selection: String?
  ) -> Bool {
    guard let before, canReplace(typed, in: before), selection?.isEmpty != false
    else { return false }
    let joiners = "@#_-/\\.'’+:"
    func joinsWord(_ character: Character) -> Bool {
      character.isNumber || isLatinLetter(character) || joiners.contains(character)
    }
    if before.dropLast(typed.count).last.map(joinsWord) == true { return false }
    guard let after, let next = after.first else { return true }
    if next == "." {
      // A sentence period is a valid boundary; a file/domain suffix is not.
      return after.dropFirst().first.map(joinsWord) != true
    }
    return !joinsWord(next)
  }

  /// Snapshot the actual visible token and cursor, not the entire document.
  /// Never edit with missing leading context, active selection, or a stale
  /// document/epoch. For known documents only, a changing context-window size
  /// is safe when both snapshots agree on the whole token + preceding boundary.
  struct ExplicitAnchor: Equatable {
    let typed: String
    let document: UUID?
    let epoch: UUID
    let before: String
    let after: String?

    func matches(_ current: Self) -> Bool {
      guard typed == current.typed, document == current.document, epoch == current.epoch,
            LatinWordSuggestionPolicy.canReplaceExplicitWord(typed, before: before, after: after, selection: nil),
            LatinWordSuggestionPolicy.canReplaceExplicitWord(typed, before: current.before, after: current.after, selection: nil)
      else { return false }
      if before == current.before && after == current.after { return true }
      guard document != nil else { return false }
      if before != current.before {
        let shorter = before.count <= current.before.count ? before : current.before
        let longer = before.count <= current.before.count ? current.before : before
        guard shorter.count > typed.count, longer.hasSuffix(shorter) else { return false }
      }
      if after == current.after { return true }
      guard let after, let right = current.after, !after.isEmpty, !right.isEmpty else { return false }
      return after.hasPrefix(right) || right.hasPrefix(after)
    }
  }

  static func matchCapitalization(_ suggestion: String, typed: String) -> String {
    guard let first = typed.first, first.isUppercase else { return suggestion }
    if typed.count > 1 && typed == typed.uppercased() {
      return suggestion.uppercased()
    }
    return suggestion.prefix(1).uppercased() + suggestion.dropFirst()
  }

  static func uniqueCorrection(_ candidates: Set<String>, typed: String) -> String? {
    guard candidates.count == 1, let word = candidates.first else { return nil }
    return matchCapitalization(word, typed: typed)
  }

  static func splitPhraseCorrections(
    for typed: String, dictionary: [String], limit: Int = 3
  ) -> [String] {
    guard (6...28).contains(typed.count), limit > 0 else { return [] }
    let known = Dictionary(dictionary.map { ($0.lowercased(), $0) },
                           uniquingKeysWith: { first, _ in first })
    return joinedWordCorrections(for: typed, limit: limit,
      known: { known[$0] },
      nearby: { input in
        dictionary.filter { oneEditApart(input, $0.lowercased()) }.sorted()
      }).map { matchCapitalization($0, typed: typed) }
  }

  static func fallbackCandidates(
    for typed: String, dictionary: [String], limit: Int = 12
  ) -> [String] {
    guard (2...32).contains(typed.count), limit > 0 else { return [] }
    let normalized = typed.lowercased()
    if dictionary.contains(where: { $0.lowercased() == normalized }) { return [] }
    var results: [String] = []
    var seen = Set<String>()
    func append(_ word: String) {
      let lower = word.lowercased()
      guard word.count <= 36, lower != normalized,
            seen.insert(lower).inserted else { return }
      results.append(word)
    }
    for word in dictionary where results.count < limit {
      if word.lowercased().hasPrefix(normalized) { append(word) }
    }
    if typed.count >= 4 && results.count < limit {
      for word in dictionary where results.count < limit {
        if oneEditApart(normalized, word.lowercased()) { append(word) }
      }
    }
    return results
  }

  static func oneEditApart(_ input: String, _ candidate: String) -> Bool {
    let lhs = Array(input), rhs = Array(candidate)
    guard !lhs.isEmpty, abs(lhs.count - rhs.count) <= 1,
          lhs != rhs else { return false }
    if lhs.count == rhs.count {
      let differences = lhs.indices.filter { lhs[$0] != rhs[$0] }
      if differences.count == 1 { return true }
      return differences.count == 2
        && differences[1] == differences[0] + 1
        && lhs[differences[0]] == rhs[differences[1]]
        && lhs[differences[1]] == rhs[differences[0]]
    }
    let longer = lhs.count > rhs.count ? lhs : rhs
    let shorter = lhs.count > rhs.count ? rhs : lhs
    var i = 0, j = 0, skipped = false
    while i < longer.count && j < shorter.count {
      if longer[i] == shorter[j] {
        i += 1
        j += 1
      } else {
        if skipped { return false }
        skipped = true
        i += 1
      }
    }
    return true
  }

  static func isLatinLetter(_ character: Character) -> Bool {
    !character.unicodeScalars.isEmpty && character.unicodeScalars.allSatisfy { scalar in
      switch scalar.value {
      case 0x0041...0x005A, 0x0061...0x007A, 0x00C0...0x024F,
           0x0300...0x036F: return true
      default: return false
      }
    }
  }
}

