import Foundation

@main
enum VerifyLiveDictationNotice {
  static func main() {
    let supported = [
      "en", "bg", "cs", "da", "de", "el", "es", "et", "fi", "fr", "hi", "hr",
      "hu", "it", "ja", "ko", "lt", "lv", "nl", "no", "pl", "pt", "ro", "ru",
      "sk", "sl", "sv", "tr", "uk", "zh-Hans", "zh-Hant"
    ]
    for code in supported {
      precondition(LiveDictationNotice.supports(code), "Missing localized language \(code)")
      let text = LiveDictationNotice.label(interfaceCode: code)
      precondition(!text.isEmpty && text.hasSuffix("…"))
    }
    precondition(LiveDictationNotice.label(interfaceCode: "yue-HK") == "聆聽中…")
    precondition(LiveDictationNotice.label(interfaceCode: "de-DE") == "Höre zu…")
    precondition(LiveDictationNotice.label(interfaceCode: "xyz") == "Listening…")
    print("Listening notice localization passed for \(supported.count) languages")
  }
}
