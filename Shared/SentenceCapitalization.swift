import Foundation

enum SentenceCapitalization {
  enum HostMode {
    case none, words, sentences, allCharacters
  }

  /// nil means unavailable, not an empty document. A host field may deliberately
  /// withhold context. Only an authorized, explicitly empty string starts a sentence.
  /// The context reader is lazy so restricted and context-free modes never read it.
  static func shouldUseHostUppercase(mode: HostMode, contextAllowed: Bool,
                                     context: () -> String?) -> Bool {
    guard contextAllowed else { return false }
    switch mode {
    case .none: return false
    case .allCharacters: return true
    case .words:
      guard let before = context() else { return false }
      return before.isEmpty || before.last?.isWhitespace == true
    case .sentences:
      guard let before = context() else { return false }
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
