import Foundation

enum SpeechModelRecommendation {

  static func speechCode(forIdentifier identifier: String) -> String? {
    guard let base = Locale(identifier: identifier).language.languageCode?.identifier else { return nil }
    let code = self.whisperAliases[base] ?? base
    return SpeechLanguages.all.contains(code) ? code : nil
  }

  static func speechCodes(from identifiers: [String]) -> [String] {
    var seen = Set<String>()
    return identifiers.compactMap(self.speechCode(forIdentifier:)).filter { seen.insert($0).inserted }
  }

  static func recommendedVariant(
    languages: [String],
    isSupported: (ModelVariant) -> Bool = { $0.isSupportedOnCurrentDevice },
  ) -> ModelVariant {
    let wanted = self.wanted(languages)
    if wanted.contains("yue") {
      for candidate in [ModelVariant.qwen3ASR17BCantoneseHK, .qwen3ASR17B, .qwen3ASR06B, .senseVoiceSmall] {
        if wanted.isSubset(of: candidate.supportedLanguages), isSupported(candidate) {
          return candidate
        }
      }
    }
    if wanted.isSubset(of: SpeechLanguages.parakeetV3), isSupported(.parakeetV3) {
      return .parakeetV3
    }
    if let full = self.whisperFallbacks.first(where: { wanted.isSubset(of: $0.supportedLanguages) && isSupported($0) }) {
      return full
    }
    let coverage = ModelLanguageCoverage(requested: languages)
    return ModelVariant.allCases.filter(isSupported).sorted {
      let left = coverage.score(supported: $0.supportedLanguages)
      let right = coverage.score(supported: $1.supportedLanguages)
      if left != right { return left > right }
      if $0.catalogRank != $1.catalogRank { return $0.catalogRank > $1.catalogRank }
      return $0.rawValue < $1.rawValue
    }.first ?? .whisperTiny
  }

  static func alternatives(
    languages: [String],
    excluding recommended: ModelVariant,
    isSupported: (ModelVariant) -> Bool = { $0.isSupportedOnCurrentDevice },
  ) -> [ModelVariant] {
    let wanted = self.wanted(languages)
    let candidates = ModelVariant.allCases.filter { variant in
      variant != recommended && isSupported(variant) && wanted.isSubset(of: variant.supportedLanguages)
    }
    return Array(candidates.sorted { $0.catalogRank > $1.catalogRank }.prefix(self.alternativesLimit))
  }

  static func preferredLanguages(for variant: ModelVariant, from languages: [String]) -> Set<String> {
    guard variant.supportsLanguageSelection else { return [] }
    return Set(languages.map(SpeechLanguages.recognitionCode(for:)).map(LanguagePriority.code)).intersection(variant.supportedLanguages)
  }

  private static let whisperAliases = ["nb": "no", "jv": "jw", "fil": "tl"]
  private static let whisperFallbacks: [ModelVariant] = [.whisperSmall, .whisperBase, .whisperTiny]
  private static let alternativesLimit = 3

  private static func wanted(_ languages: [String]) -> Set<String> {
    languages.isEmpty ? SpeechLanguages.all : Set(ModelLanguageCoverage(requested: languages).codes)
  }
}

/// Compare real supported-language sets, not invented cross-model benchmark scores.
/// Full coverage wins, then coverage count and the caller's ordered preferences.
struct ModelLanguageCoverage {
  let codes: [String]
  init(requested: [String]) {
    self.codes = LanguagePriority.ordered(requested.map(SpeechLanguages.recognitionCode(for:)))
  }

  func count(supported: Set<String>) -> Int {
    self.codes.filter(supported.contains).count
  }

  func score(supported: Set<String>) -> Int {
    let count = self.count(supported: supported)
    // Bounded weighted order tiebreaker; never outweigh one additional language.
    let priority = self.codes.prefix(16).enumerated().reduce(0) { total, pair in
      total + (supported.contains(pair.element) ? (16 - pair.offset) : 0)
    }
    return count * 137 + priority
  }
}
