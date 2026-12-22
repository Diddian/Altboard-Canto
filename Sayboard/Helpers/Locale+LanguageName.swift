import Foundation

extension Locale {
  func capitalizedLanguageName(forLanguageCode code: String) -> String {
    SpeechLanguageNames.name(for: code)
  }
}
