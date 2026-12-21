import Foundation

enum LatinSpeechCorrectionLearning {
  struct Rule: Codable, Hashable, Sendable {
    let language: String
    let heard: String
    let intended: String
  }

  static let storageKey = "canto.speech.verifiedLatinCorrections.v1"
  static let maximumRules = 40

  static func unambiguousLanguage(_ languages: [String]) -> String? {
    let codes = Set(languages.map {
      $0.lowercased().replacingOccurrences(of: "_", with: "-")
        .split(separator: "-").first.map(String.init) ?? ""
    })
    guard codes.count == 1, let code = codes.first,
          code != "und", (2...3).contains(code.count),
          code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    return code
  }

  private static func isWord(_ word: String) -> Bool {
    guard (2...32).contains(word.count),
          word.first?.isLetter == true, word.last?.isLetter == true else { return false }
    // Han edits use the character-span matcher, including unsegmented phrases.
    return word.unicodeScalars.allSatisfy {
      !(0x3400...0x9FFF).contains($0.value) && !(0x20000...0x323AF).contains($0.value)
        && (CharacterSet.letters.contains($0) || CharacterSet.nonBaseCharacters.contains($0)
            || "'’-\u{200C}\u{200D}".unicodeScalars.contains($0))
    }
  }

  static func wordPattern(_ text: String) -> String {
    let literal = NSRegularExpression.escapedPattern(for: text)
    let start = text.first?.isLetter == true ? #"(?<![\p{L}\p{M}\p{N}])(?<!\p{L}['’\-])"# : ""
    let end = text.last?.isLetter == true ? #"(?![\p{L}\p{M}\p{N}])(?!['’\-]\p{L})"# : ""
    return start + literal + end
  }

  static func singleWordChange(heard: String, intended: String, language: String) -> Rule? {
    guard unambiguousLanguage([language]) == language, heard != intended,
          (2...2000).contains(heard.count), (2...2000).contains(intended.count) else {
      return nil
    }
    let before = heard.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    let after = intended.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    guard before.count == after.count, (1...100).contains(before.count) else { return nil }
    var changed: (String, String)?
    for (old, new) in zip(before, after) where old != new {
      guard changed == nil, isWord(old), isWord(new),
            old.caseInsensitiveCompare(new) != .orderedSame else { return nil }
      changed = (old, new)
    }
    guard let changed else { return nil }
    return Rule(language: language, heard: changed.0, intended: changed.1)
  }

  static func recurringRules(in records: [HistoryRecord], minimumCount: Int = 3) -> [Rule] {
    var counts = [Rule: Int]()
    for record in records {
      guard record.outputLanguageCode?.isEmpty != false,
            let corrected = record.userCorrection,
            let language = unambiguousLanguage(record.recognitionLanguages),
            let rule = singleWordChange(
              heard: record.originalASR ?? record.transcription,
              intended: corrected, language: language
            ) else { continue }
      counts[rule, default: 0] += 1
    }
    let conflicting = Set(Dictionary(grouping: counts.keys, by: {
      $0.language + "|" + $0.heard.lowercased()
    }).filter { $0.value.count > 1 }.keys)
    return counts.filter { rule, count in
      count >= minimumCount &&
        !conflicting.contains(rule.language + "|" + rule.heard.lowercased())
    }.keys.sorted {
      $0.language == $1.language ? $0.heard < $1.heard : $0.language < $1.language
    }
  }

  static func read(defaults: UserDefaults?) -> [Rule] {
    guard let data = defaults?.data(forKey: storageKey),
          let decoded = try? JSONDecoder().decode([Rule].self, from: data)
    else { return [] }
    return Array(decoded.filter {
      unambiguousLanguage([$0.language]) == $0.language && isWord($0.heard) &&
        isWord($0.intended) && $0.heard != $0.intended
    }.prefix(maximumRules))
  }

  static func save(_ rules: [Rule], defaults: UserDefaults?) {
    guard let defaults else { return }
    let bounded = Array(rules.prefix(maximumRules))
    guard let data = try? JSONEncoder().encode(bounded) else { return }
    defaults.set(data, forKey: storageKey)
  }

  static func apply(
    _ recognized: String, languages: [String],
    defaults: UserDefaults?
  ) -> String {
    guard let language = unambiguousLanguage(languages),
          !recognized.isEmpty else { return recognized }
    var result = recognized
    for rule in read(defaults: defaults) where rule.language == language {
      let pattern = wordPattern(rule.heard)
      guard let expression = try? NSRegularExpression(pattern: pattern) else { continue }
      result = expression.stringByReplacingMatches(
        in: result,
        range: NSRange(result.startIndex..., in: result),
        withTemplate: NSRegularExpression.escapedTemplate(for: rule.intended)
      )
    }
    return result
  }
}
