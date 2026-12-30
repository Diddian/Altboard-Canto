import Foundation

enum LiveCantoneseSafety {
  static func matches(buffer: String, hostContext: String?) -> Bool {
    guard !buffer.isEmpty, let hostContext, hostContext.count >= buffer.count else { return false }
    return hostContext.lowercased().hasSuffix(buffer.lowercased())
  }

  /// Legacy phonetic/tone candidate selection must own the complete captured
  /// caret, not merely a case-insensitive suffix. The controller checks that
  /// caret again immediately before this predicate and the one mutation.
  static func canReplaceComposition(typed: String, replacement: String,
                                    before: String?, selection: String?) -> Bool {
    guard (1...96).contains(typed.count), !replacement.isEmpty, replacement.count <= 192,
          replacement.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
          selection?.isEmpty != false, let before, before.hasSuffix(typed),
          typed.allSatisfy({ $0.isASCII && ($0.isLetter || "123456".contains($0)) }),
          typed.contains(where: { $0.isASCII && $0.isLetter }) else { return false }
    return true
  }

  static func canDeleteAsToken(
    buffer: String, candidateCount: Int, hostContext: String?
  ) -> Bool {
    candidateCount > 0 && matches(buffer: buffer, hostContext: hostContext)
  }
}


enum CantonesePhraseCommitPolicy {
  static func hidesLatinLiteral(firstCandidate: String?,
                                isCurrentComposition: Bool,
                                hasExactEntry: Bool,
                                recognizesLatinWord: Bool = false) -> Bool {
    isCurrentComposition && hasExactEntry && !recognizesLatinWord
      && (firstCandidate?.count ?? 0) >= 2
  }

  static func commitsFirstOnSpace(spelling: String, firstCandidate: String?,
                                  hasExactEntry: Bool, hostMatches: Bool,
                                  recognizesLatinWord: Bool = false) -> Bool {
    !spelling.isEmpty && hasExactEntry && hostMatches
      && hidesLatinLiteral(firstCandidate: firstCandidate,
                           isCurrentComposition: true,
                           hasExactEntry: hasExactEntry,
                           recognizesLatinWord: recognizesLatinWord)
  }
}
