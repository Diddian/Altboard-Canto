import Foundation
import NaturalLanguage

/// Auto is a source-selection policy, not a fabricated dialect or script label.
/// The recognizer works entirely on-device; explicit user selections always win.
enum LiveTextSourceLanguage {
  static let automatic = "auto"

  static func resolve(_ text: String, selection: String) -> String? {
    resolve(text, selection: selection, detect: Self.detect)
  }

  static func resolve(_ text: String, selection: String,
                      detect: (String) -> (code: String, confidence: Double, runnerUp: Double)?) -> String? {
    guard selection == Self.automatic else { return selection.isEmpty ? nil : selection }
    let scalars = text.unicodeScalars
    let hasHan = scalars.contains { $0.properties.isIdeographic }
    let hasKana = scalars.contains {
      (0x3040...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value)
        || (0xFF66...0xFF9F).contains($0.value)
    }
    let hasLatin = scalars.contains {
      (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value)
        || (0x00C0...0x024F).contains($0.value)
    }
    // Use the existing colloquial marker policy, not script alone. Kana makes
    // Cantonese unlikely; preserve Japanese text for the model instead.
    if hasHan && !hasKana,
       ConversationTurnPolicy.sourceLanguage(for: text, detected: nil) == "yue" { return "yue" }
    // Han characters alone cannot distinguish colloquial Cantonese, Mandarin,
    // written Traditional/Simplified Chinese or short Japanese phrases.
    if hasHan && !hasKana { return nil }
    if hasKana && hasLatin { return nil }
    guard scalars.filter({ CharacterSet.letters.contains($0) }).count >= 6,
          let result = detect(text), result.confidence >= 0.75,
          result.confidence - result.runnerUp >= 0.20 else { return nil }
    let code = result.code.lowercased()
    guard !code.hasPrefix("zh"), code != "yue", code != "und", !code.isEmpty else { return nil }
    return code
  }

  private static func detect(_ text: String) -> (code: String, confidence: Double, runnerUp: Double)? {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    let candidates = recognizer.languageHypotheses(withMaximum: 2).sorted {
      $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value
    }
    guard let first = candidates.first else { return nil }
    return (first.key.rawValue, first.value, candidates.dropFirst().first?.value ?? 0)
  }
}
