import Foundation

enum PersonalVocabularyExport {
  struct CorrectionEntry: Encodable {
    let language: String
    let heard: String
    let intended: String
  }

  struct SpellingEntry: Encodable {
    let scope: String
    let spelling: String
    let text: String
    let canonical: String
    let confirmed: Bool
  }

  private struct Payload: Encodable {
    let schemaVersion: Int
    let cantoneseSelections: [String: Int]
    let latinSelections: [String: Int]
    let hiddenSuggestions: [String]
    let romanizationPreferenceCounts: [String: Int]
    let confirmedChineseWords: [String: Int]
    let shapeSelections: [String: Int]
    let shapeGenerationPreferences: [String: Int]
    let strokePrefixSelections: [String: Int]
    let manualSpeechCorrections: [CorrectionEntry]
    let personalCantoneseSpellings: [SpellingEntry]
  }

  static func encode(cantonese: [String: Int], latin: [String: Int], hiddenWords: [String] = [],
                     romanization: [String: Int], confirmedChinese: [String: Int] = [:],
                     shapes: [String: Int] = [:], shapeGenerations: [String: Int] = [:],
                     strokePrefixes: [String: Int] = [:],
                     manualCorrections: [CorrectionEntry] = [],
                     personalSpellings: [SpellingEntry] = []) throws -> Data {
    func bounded(_ counts: [String: Int]) -> [String: Int] {
      Dictionary(uniqueKeysWithValues: counts.compactMap { key, value in
        guard (1...128).contains(key.count), (1...10_000).contains(value) else { return nil }
        return (key, value)
      })
    }
    let corrected = Array(manualCorrections.filter {
      (2...3).contains($0.language.count) && $0.language.allSatisfy({ $0.isASCII && $0.isLetter })
        && (1...80).contains($0.heard.count)
        && (1...80).contains($0.intended.count)
        && $0.heard != $0.intended
    }.prefix(90))
    let payload = Payload(schemaVersion: 3, cantoneseSelections: bounded(cantonese),
                          latinSelections: bounded(latin),
                          hiddenSuggestions: hiddenWords,
                          romanizationPreferenceCounts: bounded(romanization),
                          confirmedChineseWords: bounded(confirmedChinese),
                          shapeSelections: bounded(shapes),
                          shapeGenerationPreferences: bounded(shapeGenerations),
                          strokePrefixSelections: bounded(strokePrefixes),
                          manualSpeechCorrections: corrected,
                          personalCantoneseSpellings: Array(personalSpellings.prefix(384)))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(payload)
  }
}
