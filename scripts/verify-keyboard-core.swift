import Foundation

@main
enum VerifyKeyboardCore {
  static func main() {
    precondition(SentenceCapitalization.shouldUseUppercase(after: nil))
    // Host proxy nil is different from the local emoji search's known empty buffer.
    typealias Mode = SentenceCapitalization.HostMode
    var reads = 0
    var otherReads = 0
    func host(_ mode: Mode, _ allowed: Bool, _ before: String?,
              hasText: Bool? = nil, otherHasText: Bool = false) -> Bool {
      SentenceCapitalization.shouldUseHostUppercase(
        mode: mode, contextAllowed: allowed, hostHasText: hasText,
        otherContextHasText: {
          otherReads += 1
          return otherHasText
        }
      ) {
        reads += 1
        return before
      }
    }
    let modes: [Mode] = [.none, .words, .sentences, .allCharacters]
    for mode in modes {
      precondition(!host(mode, false, "Confidential"))
    }
    precondition(reads == 0)
    precondition(!host(.none, true, ""))
    precondition(host(.allCharacters, true, nil))
    precondition(reads == 0)
    for _ in 0..<8 {
      precondition(!host(.sentences, true, nil))
      precondition(!host(.words, true, nil))
    }
    precondition(host(.sentences, true, ""))
    precondition(host(.sentences, true, "A sentence. "))
    precondition(host(.sentences, true, "A line\n  "))
    precondition(!host(.sentences, true, "A word "))
    precondition(!host(.sentences, true, "A wor"))
    precondition(host(.words, true, ""))
    precondition(host(.words, true, "A word "))
    precondition(host(.words, true, "A word\n"))
    precondition(!host(.words, true, "A wor"))
    precondition(!host(.words, true, "A word."))
    // Ordinary verified missing before-context cannot act as an empty document
    // unless the independent host signal is false and no remaining context contradicts it.
    for mode in [Mode.sentences, Mode.words] {
      precondition(host(mode, true, nil, hasText: false))
      precondition(!host(mode, true, nil, hasText: true))
      precondition(!host(mode, true, nil, hasText: nil))
      precondition(!host(mode, true, nil, hasText: false, otherHasText: true))
      precondition(host(mode, true, "", hasText: true, otherHasText: true))
      precondition(!host(mode, true, "Inside", hasText: false))
    }
    let beforeRestricted = reads
    let otherBeforeRestricted = otherReads
    for mode in modes {
      for hasText in [Optional(false), Optional(true), nil] {
        for otherHasText in [false, true] {
          precondition(!host(mode, false, nil, hasText: hasText, otherHasText: otherHasText))
          precondition(!host(mode, false, "", hasText: hasText, otherHasText: otherHasText))
        }
      }
    }
    precondition(reads == beforeRestricted && otherReads == otherBeforeRestricted)
    precondition(!host(.none, true, nil, hasText: false))
    precondition(host(.allCharacters, true, nil, hasText: true))
    precondition(reads == beforeRestricted && otherReads == otherBeforeRestricted)


    precondition(EnglishCaseSuggestion.replacement(for: "ok") == "OK")
    precondition(EnglishCaseSuggestion.replacement(for: "Ok") == "OK")
    precondition(EnglishCaseSuggestion.replacement(for: "OK") == nil)
    precondition(EnglishCaseSuggestion.replacement(for: "okay") == nil)
    precondition(SentenceCapitalization.shouldUseUppercase(after: "Hello. "))
    precondition(SentenceCapitalization.shouldUseUppercase(after: "Hello\n  "))
    precondition(!SentenceCapitalization.shouldUseUppercase(after: "Hello there"))
    var buffer = JyutpingComposition()
    for char in ["n", "e", "i", "5", "h", "o", "u", "2"] {
      precondition(buffer.append(char))
    }
    precondition(buffer.buffer == "nei5hou2")
    precondition(buffer.backspace())
    precondition(buffer.buffer == "nei5hou")
    precondition(CantoneseSyllableEditing.lastSyllableLength(typed: "gamyat", canonical: "gam1 jat6") == 3)
    precondition(CantoneseSyllableEditing.lastSyllableLength(typed: "gamjat", canonical: "gam1 jat6") == 3)
    precondition(CantoneseSyllableEditing.lastSyllableLength(typed: "gam1jat6", canonical: "gam1 jat6") == 4)
    precondition(CantoneseSyllableEditing.lastSyllableLength(typed: "gamyzt", canonical: "gam1 jat6") == nil)
    precondition(CantoneseSyllableEditing.lastSyllableLength(typed: "hello", canonical: "gam1 jat6") == nil)
    precondition(!buffer.append("."))
    buffer.clear()
    for _ in 0..<256 { precondition(buffer.append("a")) }
    precondition(buffer.buffer.count == 256)
    precondition(!buffer.append("a"))
    buffer.clear()
    precondition(!buffer.backspace() && buffer.isEmpty)
    precondition(LiveCantoneseSafety.matches(buffer: "gamyat", hostContext: "Hello Gamyat"))
    precondition(!LiveCantoneseSafety.matches(buffer: "gamyat", hostContext: "Hello gamya"))
    precondition(CantonesePhraseCommitPolicy.commitsFirstOnSpace(
      spelling: "geifaai", firstCandidate: "幾快", hasExactEntry: true, hostMatches: true))
    precondition(!CantonesePhraseCommitPolicy.commitsFirstOnSpace(
      spelling: "geifaai", firstCandidate: "幾快", hasExactEntry: false, hostMatches: true))
    precondition(!CantonesePhraseCommitPolicy.commitsFirstOnSpace(
      spelling: "geifaai", firstCandidate: "幾快", hasExactEntry: true, hostMatches: false))
    precondition(!CantonesePhraseCommitPolicy.commitsFirstOnSpace(
      spelling: "home", firstCandidate: "好咩", hasExactEntry: true,
      hostMatches: true, recognizesLatinWord: true))
    precondition(!LiveCantoneseSafety.canDeleteAsToken(buffer: "hello", candidateCount: 0, hostContext: "hello"))
    precondition(LiveCantoneseSafety.canDeleteAsToken(buffer: "gamyat", candidateCount: 1, hostContext: "gamyat"))
    print("Keyboard core smoke test passed")
  }
}
