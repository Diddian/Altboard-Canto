import Foundation

@main struct LiveTextTranslationLocalizationSmoke {
  static func main() {
    guard CommandLine.arguments.count == 2, let bundle = Bundle(path: CommandLine.arguments[1]) else {
      fatalError("Usage: smoke <compiled strings bundle>")
    }
    let fixtures: [(String, String, String)] = [
      ("en", "Translation", "300 milliseconds"), ("de-DE", "Übersetzung", "300 Millisekunden"),
      ("zh-Hant-HK", "翻譯", "300 毫秒"), ("yue-HK", "翻譯", "300 毫秒"),
      ("zh-TW", "翻譯", "300 毫秒"), ("zh-Hans-CN", "翻译", "300 毫秒"),
      ("fr", "Translation", "300 milliseconds")
    ]
    for (identifier, title, duration) in fixtures {
      let locale = Locale(identifier: identifier)
      precondition(LiveTextTranslationStrings.text("Translation", locale: locale, bundle: bundle) == title, identifier + " title")
      precondition(LiveTextTranslationStrings.text("\(300) milliseconds", locale: locale, bundle: bundle) == duration, identifier + " duration")
    }
    print("\(fixtures.count * 2) native localized title/duration checks passed")
  }
}
