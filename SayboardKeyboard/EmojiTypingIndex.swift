import Foundation

/// Exact, offline candidates from the existing Unicode/CLDR picker data.
struct EmojiTypingIndex: Sendable {
  struct Match: Equatable, Sendable {
    let source: String
    let emoji: String
  }

  private let words: [String: String]
  private let flagCodes: [String: String]

  // Region letters are frequently ordinary words or abbreviations (US, IN, DE).
  // Only deliberately approved uppercase codes get the separate two-letter path.
  private static let unambiguousFlagCodes: Set<String> = ["HK"]
  private static let shortenedCLDRRegionSuffixes = [" SAR China"]

  init(entries: [(name: String, emoji: String, keywords: String)]) {
    var names = [String: String]()
    var joinedNames = [String: String]()
    var keywordMatches = [String: String]()
    var ambiguousKeywords = Set<String>()
    var regionNames = [String: String]()
    var localizedRegionMatches = [String: String]()
    var ambiguousRegionKeywords = Set<String>()
    var codes = [String: String]()

    for entry in entries {
      let isRegion = Self.flagRegionCode(entry.emoji) != nil && entry.name.hasPrefix("flag: ")
      if let code = Self.flagRegionCode(entry.emoji), isRegion {
        var name = String(entry.name.dropFirst("flag: ".count))
        for suffix in Self.shortenedCLDRRegionSuffixes where name.hasSuffix(suffix) {
          name = String(name.dropLast(suffix.count))
        }
        let joined = name.split(whereSeparator: \.isWhitespace).joined()
        for alias in Set([name, joined]) {
          if let key = Self.key(alias) { regionNames[key] = regionNames[key] ?? entry.emoji }
        }
        if Self.unambiguousFlagCodes.contains(code) { codes[code] = entry.emoji }
      }
      if let key = Self.key(entry.name) {
        names[key] = names[key] ?? entry.emoji
      }
      let terms = entry.name.split(whereSeparator: \.isWhitespace)
      if terms.count > 1, let key = Self.key(terms.joined()) {
        joinedNames[key] = joinedNames[key] ?? entry.emoji
      }

      for annotation in entry.keywords.split(separator: "|") {
        guard let key = Self.key(String(annotation).trimmingCharacters(in: .whitespaces)) else { continue }
        // A territory label can also annotate landmarks or food. A
        // uniquely matching regional flag takes priority over those broad
        // keywords, not over an actual exact emoji name (e.g. turkey).
        if isRegion, !ambiguousRegionKeywords.contains(key) {
          if let prior = localizedRegionMatches[key], prior != entry.emoji {
            localizedRegionMatches.removeValue(forKey: key)
            ambiguousRegionKeywords.insert(key)
          } else {
            localizedRegionMatches[key] = entry.emoji
          }
        }
        guard !ambiguousKeywords.contains(key) else { continue }
        if let prior = keywordMatches[key], prior != entry.emoji {
          keywordMatches.removeValue(forKey: key)
          ambiguousKeywords.insert(key)
        } else {
          keywordMatches[key] = entry.emoji
        }
      }
    }

    regionNames.merge(localizedRegionMatches) { first, _ in first }
    self.words = names.merging(joinedNames) { first, _ in first }
      .merging(regionNames) { first, _ in first }
      .merging(keywordMatches) { first, _ in first }
    self.flagCodes = codes
  }

  func suggestion(for word: String) -> String? {
    if let flag = self.flagCodes[word] { return flag }
    guard let key = Self.key(word) else { return nil }
    return self.words[key]
  }

  func match(before: String?) -> Match? {
    guard let before, let last = before.last, last.isLetter else { return nil }
    let tail = Array(before.suffix(49))
    if Self.isHan(last) {
      // Han words are written without spaces. Check the longest exact suffix first.
      let runLength = tail.reversed().prefix(while: Self.isHan).count
      let runStart = tail.count - runLength
      if runStart > 0 && !Self.isBoundary(tail[runStart - 1]) { return nil }
      let count = min(8, runLength)
      guard count >= 2 else { return nil }
      for length in stride(from: count, through: 2, by: -1) {
        let start = tail.count - length
        if start > 0 {
          let previous = tail[start - 1]
          guard Self.isHan(previous) || Self.isBoundary(previous) else { continue }
        }
        let source = String(tail[start...])
        if let emoji = suggestion(for: source) { return Match(source: source, emoji: emoji) }
      }
      return nil
    }

    var start = tail.count
    var best: Match?
    for _ in 0..<3 {
      let end = start
      while start > 0, tail[start - 1].isLetter, !Self.isHan(tail[start - 1]) {
        start -= 1
      }
      guard start < end else { break }
      if start == 0 || Self.isBoundary(tail[start - 1]) {
        let source = String(tail[start...])
        if let emoji = suggestion(for: source) { best = Match(source: source, emoji: emoji) }
      }
      guard start > 1, tail[start - 1] == " " else { break }
      start -= 1
    }
    return best
  }

  func canReplace(_ match: Match, before: String?, after: String?, selection: String?) -> Bool {
    guard selection?.isEmpty != false, self.match(before: before) == match else { return false }
    return (after?.first).map(Self.isBoundary) != false
  }

  private static func flagRegionCode(_ emoji: String) -> String? {
    let values = emoji.unicodeScalars.map(\.value)
    let regionalA: UInt32 = 0x1F1E6
    guard values.count == 2, values.allSatisfy({ (regionalA...0x1F1FF).contains($0) })
    else { return nil }
    return String(decoding: values.map { UInt8($0 - regionalA + 65) }, as: UTF8.self)
  }

  private static func key(_ word: String) -> String? {
    let parts = word.split(separator: " ", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count),
          parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) }) else { return nil }
    if word.allSatisfy(Self.isHan) {
      guard (2...8).contains(word.count) else { return nil }
    } else {
      let maxLength = parts.count == 1 ? 32 : 48
      guard (3...maxLength).contains(word.count) else { return nil }
    }
    return word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                        locale: Locale(identifier: "en_US_POSIX"))
  }

  private static func isHan(_ character: Character) -> Bool {
    guard let first = character.unicodeScalars.first else { return false }
    switch first.value {
    case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
      return true
    default:
      return false
    }
  }

  private static func isBoundary(_ character: Character) -> Bool {
    character.isWhitespace || ",!?;()[]{}“”‘’\"，。！？；（）【】《》「」".contains(character)
  }
}
