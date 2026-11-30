import Foundation

enum VoiceOutputScriptPolicy {
  static func simplify(_ text: String) -> String {
    text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
  }
}
