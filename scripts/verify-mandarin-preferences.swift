import Foundation

@main
struct VerifyMandarinPreferences {
  static func main() {
    typealias L = SpeechLanguages
    precondition(L.addingPreferredLanguage("zh-hant", to: ["en", "zh", "yue"])
      == ["en", "zh-hant", "yue"])
    precondition(L.addingPreferredLanguage("zh-hans", to: ["zh-hant", "en", "yue"])
      == ["zh-hans", "en", "yue"])
    precondition(L.addingPreferredLanguage("zh-hans", to: ["zh-hant", "en", "zh", "yue"])
      == ["zh-hans", "en", "yue"])
    precondition(L.addingPreferredLanguage("zh-hant", to: ["yue", "en"])
      == ["yue", "en", "zh-hant"])
    precondition(L.addingPreferredLanguage("en", to: ["en", "zh-hans"]) == ["en", "zh-hans"])
    precondition(L.addingPreferredLanguage("de", to: ["en", "zh-hans"]) == ["en", "zh-hans", "de"])
    precondition(L.explicitMandarinScript(" zh_Hant ") == "zh-hant")
    precondition(L.recognitionCode(for: "zh-hans") == "zh")
    precondition(L.recognitionCode(for: "yue") == "yue")
    precondition(L.selectableCodes(for: ["yue", "en"]) == ["yue", "en"])
    precondition(L.selectableCodes(for: ["yue", "zh"]) == ["yue", "zh-hant", "zh-hans"])
    precondition(SpeechLanguageNames.name(for: "ja") == "日本語")
    precondition(SpeechLanguageNames.matches("zh-hant", query: "Mandarin", locale: Locale(identifier: "de")))
    precondition(SpeechLanguageNames.matches("ar", query: "Arabisch", locale: Locale(identifier: "de")))
    precondition(!SpeechLanguageNames.matches("en", query: "Mandarin", locale: Locale(identifier: "en")))
    print("Mandarin priority migration, native labels, and localized search passed")
  }
}
