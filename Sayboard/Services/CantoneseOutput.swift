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
      switch preferredLanguages.first {
      case "yue", "zh-hant": return normalize(text)
      case "zh-hans":
        return hasChineseText(text) ? VoiceOutputScriptPolicy.simplify(text) : text
      default: break
      }
    }
    return normalizeForOutput(text, options: options)
  }

  static func normalize(_ text: String) -> String {
    guard hasChineseText(text) else { return text }
    return text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
  }

  private static func hasChineseText(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    let containsHan = scalars.contains { (0x3400...0x9FFF).contains($0.value) }
    let containsJapaneseKana = scalars.contains {
      (0x3040...0x30FF).contains($0.value)
    }
    return containsHan && !containsJapaneseKana
  }
}
