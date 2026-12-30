import Foundation

enum SentenceCapitalization {
  enum HostMode {
    case none, words, sentences, allCharacters
  }

  /// nil context alone never proves an empty document. In a verified ordinary
  /// field, the independent UIKeyInput.hasText == false signal may establish an
  /// empty document if allowed remaining context does not contradict it.
  /// Both readers are lazy: restricted and context-free modes never read them.
  static func shouldUseHostUppercase(mode: HostMode, contextAllowed: Bool,
                                     hostHasText: Bool? = nil,
                                     otherContextHasText: () -> Bool = { true },
                                     context: () -> String?) -> Bool {
    guard contextAllowed else { return false }
    switch mode {
    case .none: return false
    case .allCharacters: return true
    case .words:
      guard let before = context() else {
        return hostHasText == false && !otherContextHasText()
      }
      return before.isEmpty || before.last?.isWhitespace == true
    case .sentences:
      guard let before = context() else {
        return hostHasText == false && !otherContextHasText()
      }
      return shouldUseUppercase(after: before)
    }
  }

  static func shouldUseUppercase(after context: String?) -> Bool {
    guard let context, !context.isEmpty else { return true }
    if let newline = context.lastIndex(where: { $0 == "\n" || $0 == "\r" }) {
      let remaining = context[context.index(after: newline)...]
      if remaining.allSatisfy(\.isWhitespace) { return true }
    }
    guard let last = context.last(where: { !$0.isWhitespace }) else { return true }
    return ".!?。！？".contains(last)
  }
}
