import Foundation

enum CantoneseOutput {
  static func normalizeForOutput(
    _ text: String, options: VoiceOutputConfiguration
  ) -> String {
    if options.isSimplifiedChinese {
      return VoiceOutputScriptPolicy.simplify(text)
    }
    switch options.target {
    case .cantonese, .traditionalChinese:
      return normalize(text)
    case .custom:
      let code = options.customLanguage.lowercased()
      return ["zh-hant", "zh-hk", "zh-tw"].contains(code) ? normalize(text) : text
    case .original, .english, .german:
      return text
    }
  }

  static func normalizeDictation(
    _ text: String, options: VoiceOutputConfiguration, preferredLanguages: [String]
  ) -> String {
    if options.target == .original {
      return sourceText(text, preferredLanguages: preferredLanguages).text
    }
    return normalizeForOutput(text, options: options)
  }

  /// Display/translation source only. Never write these derived glyphs back into ASR history.
  static func sourceText(
    _ text: String, preferredLanguages: [String]
  ) -> (text: String, isCantonese: Bool) {
    guard hasChineseText(text) else { return (text, false) }
    // A Latin-language preference above Cantonese cannot explain Han output.
    // Where Cantonese competes with Mandarin or Japanese, use the saved priority.
    let firstHanLanguage = preferredLanguages.first { ["yue", "zh", "ja"].contains(LanguagePriority.code($0)) }
    if let firstHanLanguage {
      if LanguagePriority.code(firstHanLanguage) == "yue" {
        return (traditionalize(text), true)
      }
      switch SpeechLanguages.explicitMandarinScript(firstHanLanguage) {
      case "zh-hant": return (traditionalize(text), false)
      case "zh-hans": return (VoiceOutputScriptPolicy.simplify(text), false)
      default: break
      }
    }
    return (text, false)
  }

  static func normalize(_ text: String) -> String {
    guard hasChineseText(text) else { return text }
    return traditionalize(text)
  }

  private static func traditionalize(_ text: String) -> String {
    text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
  }

  private static func hasChineseText(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    let containsHan = scalars.contains { $0.properties.isIdeographic }
    let containsJapaneseKana = scalars.contains {
      (0x3040...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value)
        || (0xFF66...0xFF9F).contains($0.value)
    }
    return containsHan && !containsJapaneseKana
  }
}

/// Offline hints for this language pair. Do not edit the transcript or replace
/// a term unconditionally: the intended sense depends on the surrounding turn.
enum CantoneseGermanMeaning {
  private static let grandfatherTerms = ["阿爺", "阿爷", "爺爺", "爷爷", "外公", "阿公", "公公", "祖父", "外祖父", "老爺", "老爷"]
  private static let sourceGrandfather = try! NSRegularExpression(
    pattern: #"\b(?:grandfather|granddad|grandpa|grampa|opa|opi|gro(?:ß|ss)v[aä]ter)\p{L}*\b"#,
    options: .caseInsensitive
  )
  private static let germanGrandfather = try! NSRegularExpression(
    pattern: #"\b(?:opa|opi|gro(?:ß|ss)v[aä]ter)(?:s|n)?\b"#, options: .caseInsensitive
  )

  static func promptHint(source: String, enabled: Bool, retry: Bool) -> String {
    guard enabled else { return "" }
    var hint = """
      Write idiomatic spoken German. Keep the speaker's stance and address; do not make a grammatical calque. Distinguish Cantonese sentence particles from literal words. Preserve the force of a question, surprise or annoyance through normal German wording, and keep the original negation.
      """
    if source.contains("大佬") {
      hint += """
       Interpret 大佬 in context: as direct informal address, use a natural equivalent such as „Mann“, „Alter“, or „Komm schon“, depending on tone. If it actually refers to an older brother, use „älterer Bruder“; in a leadership context it may mean „Boss“. It never means „Großvater“ by itself.
      """
    }
    if retry {
      hint += " Check German verb placement and clauses before returning only the translation."
    }
    return hint
  }

  static func preservesKinship(source: String, output: String, enabled: Bool) -> Bool {
    guard enabled, source.contains("大佬"),
          !grandfatherTerms.contains(where: source.contains),
          !matches(sourceGrandfather, in: source) else { return true }
    return !matches(germanGrandfather, in: output)
  }

  private static func matches(_ expression: NSRegularExpression, in text: String) -> Bool {
    expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}
