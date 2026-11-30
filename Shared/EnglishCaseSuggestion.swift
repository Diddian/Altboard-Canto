import Foundation

enum EnglishCaseSuggestion {
  static func replacement(for typed: String) -> String? {
    guard typed.lowercased() == "ok", typed != "OK" else { return nil }
    return "OK"
  }
}
