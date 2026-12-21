import Foundation

enum LiveDictationNotice {
  private static let listening: [String: String] = [
    "en": "Listening…",
    "bg": "Слушам…",
    "cs": "Poslouchám…",
    "da": "Lytter…",
    "de": "Höre zu…",
    "el": "Ακούω…",
    "es": "Escuchando…",
    "et": "Kuulan…",
    "fi": "Kuuntelen…",
    "fr": "J’écoute…",
    "hi": "सुन रहे हैं…",
    "hr": "Slušam…",
    "hu": "Figyelek…",
    "it": "In ascolto…",
    "ja": "聞き取り中…",
    "ko": "듣는 중…",
    "lt": "Klausoma…",
    "lv": "Klausās…",
    "nl": "Luistert…",
    "no": "Lytter…",
    "pl": "Słucham…",
    "pt": "A ouvir…",
    "ro": "Ascult…",
    "ru": "Слушаю…",
    "sk": "Počúvam…",
    "sl": "Poslušam…",
    "sv": "Lyssnar…",
    "tr": "Dinleniyor…",
    "uk": "Слухаю…",
    "zh-Hant": "聆聽中…",
    "zh-Hans": "聆听中…",
  ]

  static func languageCode(_ code: String) -> String {
    let lower = code.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-").lowercased()
    if lower == "yue" || lower.hasPrefix("yue-") { return "zh-Hant" }
    if lower == "zh" || lower.hasPrefix("zh-") {
      return lower.contains("hans") || lower.contains("-cn") || lower.contains("-sg")
        ? "zh-Hans" : "zh-Hant"
    }
    let primary = String(lower.split(separator: "-").first ?? "en")
    return primary == "nb" || primary == "nn" ? "no" : primary
  }

  static func label(interfaceCode: String) -> String {
    listening[languageCode(interfaceCode)] ?? "Listening…"
  }

  static func supports(_ code: String) -> Bool {
    listening[languageCode(code)] != nil
  }
}
