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
