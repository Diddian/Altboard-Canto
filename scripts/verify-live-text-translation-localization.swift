import Foundation

@main struct LiveTextTranslationLocalizationSmoke {
  static func main() {
    guard CommandLine.arguments.count == 2, let bundle = Bundle(path: CommandLine.arguments[1]) else {
      fatalError("Usage: smoke <compiled strings bundle>")
    }
    let fixtures: [(String, String, String, String)] = [
      ("en", "Translation", "300 milliseconds", "Auto"), ("de-DE", "Übersetzung", "300 Millisekunden", "Automatisch"),
      ("zh-Hant-HK", "翻譯", "300 毫秒", "自動"), ("yue-HK", "翻譯", "300 毫秒", "自動"),
      ("zh-TW", "翻譯", "300 毫秒", "自動"), ("zh-Hans-CN", "翻译", "300 毫秒", "自动"),
      ("fr", "Translation", "300 milliseconds", "Auto")
    ]
    for (identifier, title, duration, auto) in fixtures {
      let locale = Locale(identifier: identifier)
      precondition(LiveTextTranslationStrings.text("Translation", locale: locale, bundle: bundle) == title, identifier + " title")
      precondition(LiveTextTranslationStrings.text("Auto", locale: locale, bundle: bundle) == auto, identifier + " auto")
      precondition(LiveTextTranslationStrings.text("\(300) milliseconds", locale: locale, bundle: bundle) == duration, identifier + " duration")
    }
    print("\(fixtures.count * 3) native localized title/duration checks passed")
  }
}
