import Foundation

enum CantoneseOutput {
  static func normalizeForOutput(
    _ text: String, options: VoiceOutputConfiguration
  ) -> String {
    if options.isSimplifiedChinese {
      return VoiceOutputScriptPolicy.simplify(text)
    }
    switch options.target {
    case .cantonese:
      return CantoneseCorrections.normalizeColloquialSpelling(normalize(text))
    case .traditionalChinese:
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
        return (CantoneseCorrections.normalizeColloquialSpelling(traditionalize(text)), true)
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

/// Quality gates for generated spoken Cantonese, not raw speech-recognition text.
enum CantoneseTranslationQuality {
  static func applies(to options: VoiceOutputConfiguration) -> Bool {
    options.target == .cantonese
      || (options.target == .custom && LanguagePriority.code(options.customLanguage) == "yue")
  }

  static func hint(source: String, retry: Bool) -> String {
    var instruction = """
      Translate into everyday Hong Kong spoken Cantonese (Traditional Chinese). Give a short, natural translation,       not a word-by-word gloss. Never echo source clauses, add fillers, or repeat characters.       Keep a question a question, and a choice between alternatives a choice, not a denial or answer.
      """
    if dineInChoice(source) {
      instruction += " In ordering food, dine-in and takeaway are 「喺度食」 and 「拎走」. Use 「定係」 to ask which one."
    }
    if retry {
      instruction += " Use one short, complete sentence. Do not copy German words that are not proper names."
    }
    return instruction
  }

  static func usable(_ output: String, source: String, enabled: Bool) -> Bool {
    guard enabled else { return true }
    guard output.count <= max(32, min(320, source.count * 3 + 12)) else { return false }
    let stream = output.unicodeScalars.filter {
      !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0)
    }
    let han = stream.filter { $0.properties.isIdeographic }
    if han.isEmpty {
      // Preserve bare amounts/IDs composed of numbers, punctuation and spaces.
      return stream.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }
    let normalized = Array(stream)
    for length in 1...4 {
      let repeats = length == 1 ? 6 : 4
      let span = length * repeats
      guard normalized.count >= span else { continue }
      for start in 0...(normalized.count - span) {
        guard normalized[start].properties.isIdeographic else { continue }
        if (length..<span).allSatisfy({ normalized[start + $0] == normalized[start + $0 % length] }) {
          return false
        }
      }
    }
    if dineInChoice(source) {
      let lower = output.lowercased()
      let choices = ["定係", "定系", "或者", "抑或", "還是", "还是"]
      let hasChoice = choices.contains(where: output.contains)
        || output.range(of: #"(?<![決决肯一設设固規规指預预穩稳暫暂淡])定(?![要義义律額额期])"#,
                        options: .regularExpression) != nil
      return hasChoice && !hasDineInWord(lower) && !lower.contains("mitnehmen")
    }
    return true
  }

  private static func dineInChoice(_ source: String) -> Bool {
    let lower = source.lowercased()
    return hasDineInWord(lower) && lower.contains("mitnehmen")
      && lower.range(of: #"\boder\b"#, options: .regularExpression) != nil
  }

  private static func hasDineInWord(_ lower: String) -> Bool {
    lower.contains("hieressen") || lower.contains("hier essen") || lower.contains("vor ort essen")
  }
}
