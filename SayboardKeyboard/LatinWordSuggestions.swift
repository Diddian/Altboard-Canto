import Foundation
import UIKit

struct LatinWordSuggestion: Identifiable, Equatable {
  let text: String
  let language: String
  var id: String { language + "|" + text.lowercased() }
}

@MainActor
final class LatinWordSuggestions {
  static let shared = LatinWordSuggestions()

  private let checker = UITextChecker()
  private let defaults = AppGroup.sharedDefaults
  private let storageKey = "canto.latin.selectedSuggestions"
  private typealias Policy = LatinWordSuggestionPolicy

  private struct CorrectionSnapshot {
    let typed: String
    let preferred: [String]
    let contextHash: Int?
    let arrangement: LetterKeyArrangement
    let ranked: [Policy.RankedCorrection]
  }
  private var correctionSnapshot: CorrectionSnapshot?
  private var lastSlowCorrectionAt = -Double.infinity

  private init() {}

  func fastChoices(for typed: String, preferred: [String], limit: Int = 6,
                   spellCheckEnabled: Bool = false)
    -> [LatinWordSuggestion] {
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred)
    let languageBoosts = LanguagePriority.boosts(preferred)
    guard limit > 0, (2...32).contains(typed.count) else { return [] }
    var result = [LatinWordSuggestion]()
    var seen = Set<String>()
    let selected = defaults?.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    let supported = Set(codes.filter { $0 == "en" || $0 == "de" })
    let learned = selected.compactMap { key, count -> (LatinWordSuggestion, Int)? in
      let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
      guard count > 0, parts.count == 2,
            supported.contains(parts[0]) || (parts[0] == "und" && !supported.isEmpty),
            parts[1].hasPrefix(typed.lowercased()),
            parts[1] != typed.lowercased(),
            (2...32).contains(parts[1].count) else { return nil }
      return (LatinWordSuggestion(text: parts[1], language: parts[0]), count)
    }.sorted {
      if $0.1 != $1.1 { return $0.1 > $1.1 }
      let left = languageBoosts[$0.0.language] ?? 0
      let right = languageBoosts[$1.0.language] ?? 0
      return left == right ? $0.0.text < $1.0.text : left > right
    }
    for item in learned.prefix(min(3, limit)) {
      let suggestion = item.0
      if seen.insert(suggestion.text.lowercased()).inserted {
        result.append(LatinWordSuggestion(
          text: LatinWordSuggestionPolicy.matchCapitalization(suggestion.text, typed: typed),
          language: suggestion.language
        ))
      }
    }
    for choice in InformalNgramStore.shared.completions(
      for: typed, preferred: preferred, limit: min(3, limit)
    ) where choice.text.lowercased() != typed.lowercased() {
      if result.count == limit { return result }
      if seen.insert(choice.text.lowercased()).inserted { result.append(choice) }
    }
    if result.count == limit { return result }
    for code in codes where code == "en" || code == "de" {
      let words = Self.commonWords[code] ?? []
      // Spelling and segmentation run only in the deferred/full lookup.
      let lexicon = code == "en"
        ? SwipeWordLexicon.shared.prefixMatches(typed, limit: 10) : []
      let prefixes = words.filter {
        $0.lowercased().hasPrefix(typed.lowercased())
          && $0.lowercased() != typed.lowercased()
      }
      for raw in lexicon + prefixes {
        let text = LatinWordSuggestionPolicy.matchCapitalization(raw, typed: typed)
        if seen.insert(text.lowercased()).inserted {
          result.append(LatinWordSuggestion(text: text, language: code))
        }
        if result.count >= limit { return result }
      }
    }
    return result
  }

  func choices(for typed: String, preferred: [String], context: String? = nil,
               limit: Int = 9, spellCheckEnabled: Bool = false) -> [LatinWordSuggestion] {
    guard limit > 0, (2...32).contains(typed.count) else { return [] }
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred)
    let languageBoosts = LanguagePriority.boosts(preferred)

    let available = UITextChecker.availableLanguages
    let installed = LatinWordSuggestionPolicy.checkerLocales(
      preferred: preferred, available: available
    )
    let range = NSRange(location: 0, length: typed.utf16.count)
    var collected = fastChoices(for: typed, preferred: preferred, limit: limit,
                                spellCheckEnabled: spellCheckEnabled)
    var seen = Set(collected.map { $0.text.lowercased() })

    func collect(_ words: [String], code: String) {
      for raw in words.prefix(12) {
        guard (2...36).contains(raw.count),
              !raw.contains("\n") else { continue }
        let text = LatinWordSuggestionPolicy.matchCapitalization(raw, typed: typed)
        let normalized = text.lowercased()
        guard normalized != typed.lowercased(),
              seen.insert(normalized).inserted else { continue }
        collected.append(LatinWordSuggestion(text: text, language: code))
      }
    }

    for code in codes {
      if let locale = installed.first(where: { $0.preference == code })?.identifier {
        let completions = checker.completions(
          forPartialWordRange: range, in: typed, language: locale
        ) ?? []
        collect(completions, code: code)
      }

      if code == "en" || code == "de" {
        collect(Self.commonWords[code]?.filter {
          $0.lowercased().hasPrefix(typed.lowercased())
        } ?? [], code: code)
      }
    }

    let weights = InformalNgramStore.shared.contextWeights(
      context: context, current: typed, preferred: preferred
    )
    let counts = defaults?.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    func score(_ candidate: LatinWordSuggestion) -> Int {
      let token = candidate.text.lowercased()
        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
      let saved = (counts[candidate.id] ?? 0)
        + (candidate.language == "und" ? 0 : (counts["und|" + token] ?? 0))
      return saved * 32 + (weights[candidate.language + "|" + token] ?? 0)
        + (languageBoosts[candidate.language] ?? 0)
    }
    let ordinary = collected.enumerated().sorted { lhs, rhs in
      let a = score(lhs.element), b = score(rhs.element)
      return a == b ? lhs.offset < rhs.offset : a > b
    }.map(\.element)
    var corrections = [LatinWordSuggestion]()
    if spellCheckEnabled && typed.count >= 3 {
      corrections = self.rankedCorrections(for: typed, preferred: preferred, context: context)
        .prefix(min(6, limit)).map {
          LatinWordSuggestion(text: Policy.matchCapitalization($0.candidate.text, typed: typed),
                              language: $0.candidate.language)
        }
    }
    var unique = Set<String>()
    return Array((corrections + ordinary).filter {
      unique.insert($0.text.lowercased()).inserted
    }.prefix(max(1, limit)))
  }

  private static let commonCorrectionWords = commonWords.mapValues {
    Dictionary($0.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
  }

  private func rankedCorrections(for typed: String, preferred: [String], context: String?)
    -> [Policy.RankedCorrection] {
    guard (3...32).contains(typed.count),
          !self.recognizesWholeWord(typed, preferred: preferred) else { return [] }
    let codes = Policy.preferredCodes(preferred)
    guard !codes.isEmpty else { return [] }
    let arrangement = SharedSettings().keyboardLetterArrangement
    let contextHash = context.map { String($0.suffix(160)).hashValue }
    if let cached = self.correctionSnapshot, cached.typed == typed,
       cached.preferred == codes, cached.contextHash == contextHash, cached.arrangement == arrangement {
      return cached.ranked
    }
    let startedAt = ProcessInfo.processInfo.systemUptime
    let geometry = Policy.TypingGeometry(rows: arrangement.rows)
    let locales = Policy.checkerLocales(preferred: codes, available: UITextChecker.availableLanguages)
    for locale in locales where locale.preference != "en" && locale.preference != "de" {
      let range = NSRange(location: 0, length: typed.utf16.count)
      if self.checker.rangeOfMisspelledWord(in: typed, range: range,
          startingAt: 0, wrap: false, language: locale.identifier).location == NSNotFound {
        return []
      }
    }
    let weights = InformalNgramStore.shared.contextWeights(context: context, current: typed, preferred: codes)
    let boosts = LanguagePriority.boosts(codes)
    func baseEvidence(_ word: String, code: String) -> Int {
      if code == "en" && ["i", "a"].contains(word.lowercased()) { return 55 }
      let common = Self.commonCorrectionWords[code]?[word.lowercased()] == nil ? 0 : 35
      let corpus = code == "en" ? SwipeWordLexicon.shared.frequency(of: word).map(Policy.corpusEvidence) ?? 0 : 0
      return max(common, corpus)
    }
    func known(_ word: String, code: String) -> String? {
      if let known = Self.commonCorrectionWords[code]?[word] { return known }
      guard code == "en", let count = SwipeWordLexicon.shared.frequency(of: word) else { return nil }
      // Ignore obscure fragments when searching for a lost word boundary.
      let topFrequency = SwipeWordLexicon.shared.frequency(of: "the") ?? 1
      return Policy.reliableBoundaryWord(frequency: count, topFrequency: topFrequency) ? word : nil
    }
    func pool(_ input: String, code: String, includeChecker: Bool) -> [Policy.CorrectionCandidate] {
      var words = [String: Policy.CorrectionCandidate]()
      func offer(_ word: String, evidence: Int) {
        let key = word.lowercased()
        guard key != input.lowercased(), abs(word.count - input.count) <= 5,
              (2...37).contains(word.count) else { return }
        let value = Policy.CorrectionCandidate(text: word, language: code, evidence: evidence)
        if let prior = words[key], prior.evidence >= evidence { return }
        words[key] = value
      }
      for word in Self.commonWords[code] ?? [] where abs(word.count - input.count) <= 3 {
        offer(word, evidence: 35)
      }
      if code == "en" {
        for match in SwipeWordLexicon.shared.correctionPool(for: input, geometry: geometry) {
          offer(match.word, evidence: Policy.corpusEvidence(match.frequency))
        }
      }
      if includeChecker, let locale = locales.first(where: { $0.preference == code }) {
        let range = NSRange(location: 0, length: input.utf16.count)
        let guesses = self.checker.guesses(forWordRange: range, in: input, language: locale.identifier) ?? []
        for (index, word) in guesses.prefix(12).enumerated() {
          offer(word, evidence: max(24, 50 - 3 * index, baseEvidence(word, code: code)))
        }
      }
      return Array(words.values)
    }
    var candidates = [Policy.CorrectionCandidate]()
    for code in codes {
      let singles = pool(typed, code: code, includeChecker: true)
      candidates.append(contentsOf: singles)
      let joined = Policy.joinedWordCorrections(for: typed,
        known: { known($0, code: code) },
        nearby: { part in
          Policy.rankCorrections(for: part,
            candidates: pool(part, code: code, includeChecker: false), geometry: geometry, limit: 3)
            .filter { $0.cost <= 190 && known($0.candidate.text.lowercased(), code: code) != nil }
            .map(\.candidate.text)
        })
      for phrase in joined {
        let parts = phrase.split(separator: " ").map(String.init)
        let weakest = parts.map { baseEvidence($0, code: code) }.min() ?? 0
        candidates.append(.init(text: phrase, language: code, evidence: weakest + 10))
      }
    }
    candidates = candidates.map { candidate in
      let first = candidate.text.lowercased().split(separator: " ").first.map(String.init) ?? ""
      let contextBoost = 2 * min(18, max(0, weights[candidate.language + "|" + first] ?? 0))
      return .init(text: candidate.text, language: candidate.language,
                   evidence: candidate.evidence + contextBoost + (boosts[candidate.language] ?? 0) / 3)
    }
    var ranked = Policy.rankCorrections(for: typed, candidates: candidates, geometry: geometry)
    // Only broaden unresolved lookups; preserve established confident choices.
    if typed.count >= 5, Policy.confidentCorrection(ranked, typed: typed) == nil {
      let phrases = InformalNgramStore.shared.joinedRecoveryPhrases(for: typed, preferred: codes)
      var recovery = [Policy.CorrectionCandidate]()
      func offerRecovery(_ word: String, code: String, evidence: Int, phraseWeight: Int = 0) {
        let parts = word.lowercased().split(separator: " ")
        guard let first = parts.first, (1...3).contains(parts.count),
              abs(parts.joined().count - typed.count) <= 3 else { return }
        let history = weights[code + "|" + String(first)] ?? 0
        let strength = Policy.recoveryContextEvidence(weight: history, phraseWeight: phraseWeight)
        let display = word.split(separator: " ").map { $0 == "i" && code == "en" ? "I" : String($0) }.joined(separator: " ")
        recovery.append(.init(text: display, language: code, evidence: evidence,
                              contextEvidence: strength))
      }
      for candidate in candidates {
        offerRecovery(candidate.text, code: candidate.language, evidence: candidate.evidence)
      }
      for (key, weight) in weights.sorted(by: { $0.key < $1.key }) where weight > 0 {
        let pieces = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard pieces.count == 2, codes.contains(pieces[0]) else { continue }
        offerRecovery(pieces[1], code: pieces[0], evidence: max(35, baseEvidence(pieces[1], code: pieces[0])))
      }
      if codes.contains("en") {
        for entry in SwipeWordLexicon.shared.frequentRecoveryWords(for: typed) {
          offerRecovery(entry.word, code: "en", evidence: Policy.corpusEvidence(entry.frequency))
        }
        for phrase in phrases {
          let evidence = phrase.text.split(separator: " ").map {
            baseEvidence(String($0), code: "en")
          }.min() ?? 0
          guard evidence >= 30 else { continue }
          offerRecovery(phrase.text, code: "en", evidence: evidence + 10, phraseWeight: phrase.weight)
        }
      }
      let expanded = Policy.rankCorrections(for: typed, candidates: recovery,
                                            geometry: geometry, allowRecovery: true)
      if !expanded.isEmpty {
        ranked = expanded
        if Policy.confidentCorrection(ranked, typed: typed) != nil {
          FeatureDiagnostics.record(.latinCorrection, .ready)
        }
      }
    }
    self.correctionSnapshot = .init(typed: typed, preferred: codes, contextHash: contextHash,
                                    arrangement: arrangement, ranked: ranked)
    let now = ProcessInfo.processInfo.systemUptime
    if now - startedAt >= 0.016, now - self.lastSlowCorrectionAt >= 2 {
      self.lastSlowCorrectionAt = now
      FeatureDiagnostics.record(.latinCorrection, .slow, durationMs: Int((now - startedAt) * 1_000))
    }
    return ranked
  }

  func automaticCorrection(for typed: String, preferred: [String], context: String? = nil) -> String? {
    let ranked = self.rankedCorrections(for: typed, preferred: preferred, context: context)
    let correction = Policy.confidentCorrection(ranked, typed: typed)
    if correction == nil && !ranked.isEmpty {
      FeatureDiagnostics.record(.latinCorrection, .fallback)
    }
    return correction
  }

  func recognizesWholeWord(_ typed: String, preferred: [String]) -> Bool {
    guard (1...32).contains(typed.count) else { return false }
    let lower = typed.lowercased()
    if InformalNgramStore.shared.hasTerm(typed, preferred: preferred) { return true }
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred)
      .filter { $0 == "en" || $0 == "de" }
    guard !codes.isEmpty else { return false }
    let selected = defaults?.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    if (selected["und|" + lower] ?? 0) > 0 ||
       codes.contains(where: { (selected[$0 + "|" + lower] ?? 0) > 0 }) {
      return true
    }
    if codes.contains("en") && (lower == "i" || lower == "a") { return true }
    if codes.contains("en") && SwipeWordLexicon.shared.contains(lower) { return true }
    for code in codes {
      if Self.commonWords[code]?.contains(where: { $0.lowercased() == lower }) == true {
        return true
      }
    }
    let range = NSRange(location: 0, length: typed.utf16.count)
    for locale in LatinWordSuggestionPolicy.checkerLocales(
      preferred: preferred, available: UITextChecker.availableLanguages
    ) where codes.contains(locale.preference) {
      let error = self.checker.rangeOfMisspelledWord(
        in: typed, range: range, startingAt: 0, wrap: false,
        language: locale.identifier
      )
      if error.location == NSNotFound { return true }
    }
    return false
  }

  func nextWords(after context: String?, preferred: [String], limit: Int = 6)
    -> [LatinWordSuggestion] {
    let words = InformalNgramStore.shared.nextWords(
      after: context, preferred: preferred, limit: limit
    )
    let counts = defaults?.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    return words.enumerated().sorted { a, b in
      let aCount = (counts[a.element.id] ?? 0)
        + (counts["und|" + a.element.text.lowercased()] ?? 0)
      let bCount = (counts[b.element.id] ?? 0)
        + (counts["und|" + b.element.text.lowercased()] ?? 0)
      let aBoost = min(3, max(0, aCount / 2))
      let bBoost = min(3, max(0, bCount / 2))
      let left = a.offset - aBoost, right = b.offset - bBoost
      return left == right ? a.offset < b.offset : left < right
    }.map(\.element)
  }

  func remember(_ suggestion: LatinWordSuggestion) {
    guard ["en", "de", "yue", "und"].contains(suggestion.language) else { return }
    self.correctionSnapshot = nil
    let counts = defaults?.dictionary(forKey: storageKey) as? [String: Int] ?? [:]
    defaults?.set(
      ConfirmedChoiceLearning.increment(
        suggestion.id, in: counts, trimAt: 900, retain: 500
      ),
      forKey: storageKey
    )
  }

  func rememberSwipeAlternative(_ word: String, preferred: [String]) {
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred)
      .filter { $0 == "en" || $0 == "de" }
    guard (2...32).contains(word.count), !codes.isEmpty,
          word.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { return }
    guard self.defaults != nil else {
      FeatureDiagnostics.record(.swipe, .unavailable)
      return
    }
    let matching = codes.filter { code in
      if code == "en" && (SwipeWordLexicon.shared.contains(word.lowercased())
          || LatinSwipeDecoder.englishContractions.contains(where: {
            LatinSwipeDecoder.surfaceKey($0) == LatinSwipeDecoder.surfaceKey(word)
          })) {
        return true
      }
      return Self.commonWords[code]?.contains(where: {
        $0.caseInsensitiveCompare(word) == .orderedSame
      }) == true
    }
    let selectedLanguage: String?
    if matching.count == 1 { selectedLanguage = matching[0] }
    else if codes.count == 1 { selectedLanguage = codes[0] }
    else { selectedLanguage = "und" }
    guard let selectedLanguage else { return }
    remember(LatinWordSuggestion(text: LatinSwipeDecoder.surfaceKey(word), language: selectedLanguage))
    FeatureDiagnostics.record(.swipe, .selected)
  }

  @discardableResult
  func rememberCustom(_ word: String, preferred: [String]) -> Bool {
    let cleaned = word.lowercased()
    guard (3...32).contains(cleaned.count),
          let first = cleaned.first, let last = cleaned.last,
          first.isLetter, last.isLetter,
          cleaned.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }),
          defaults != nil
    else { return false }
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred)
      .filter { $0 == "en" || $0 == "de" }
    guard !codes.isEmpty else { return false }
    let matching = codes.filter { code in
      Self.commonWords[code]?.contains(where: {
        $0.caseInsensitiveCompare(cleaned) == .orderedSame
      }) == true
    }
    let language = matching.count == 1 ? matching[0] :
      (codes.count == 1 ? codes[0] : "und")
    self.remember(LatinWordSuggestion(text: cleaned, language: language))
    return true
  }

  func swipeVocabulary(path: [LatinSwipePoint], arrangement: LetterKeyArrangement,
                       width: Double, preferred: [String], context: String?)
    -> (words: [String], bonuses: [String: Double]) {
    typealias D = LatinSwipeDecoder
    let codes = LatinWordSuggestionPolicy.preferredCodes(preferred).filter { $0 == "en" || $0 == "de" }
    let languages = codes.isEmpty ? ["en", "de"] : codes
    let preceding = InformalNgramPolicy.preceding(in: context)
    let weights = InformalNgramStore.shared.contextWeights(context: context, current: nil, preferred: languages)
    let learned = self.learnedSwipeCounts(preferred: languages)
    var words = [String]()
    var bonuses = [String: Double]()
    func offer(_ word: String, code: String, frequency: Int64? = nil, common: Bool = false) {
      let key = D.surfaceKey(word)
      let rank = languages.firstIndex(of: code) ?? 0
      let languageBonus = Double(max(0, languages.count - 1 - rank)) * 0.9
      let evidence = D.lexicalBonus(word: word, language: code, frequency: frequency,
                                   preceding: preceding, contextWeight: weights[code + "|" + key] ?? 0,
                                   selectionCount: learned[key] ?? 0)
      let bonus = min(24, max(common ? 3.5 : 0, evidence) + languageBonus)
      if bonuses[key] == nil { words.append(word) }
      bonuses[key] = max(bonuses[key] ?? 0, bonus)
    }
    for code in languages {
      if code == "en" {
        for word in D.englishContractions { offer(word, code: code, common: true) }
        for word in D.englishFunctionWords.sorted() {
          offer(word, code: code, frequency: SwipeWordLexicon.shared.frequency(of: word), common: true)
        }
      }
      for word in Self.commonWords[code] ?? [] {
        offer(word, code: code,
              frequency: code == "en" ? SwipeWordLexicon.shared.frequency(of: word) : nil, common: true)
      }
      if code == "en" {
        let corpus = SwipeWordLexicon.shared.nearbyWords(path: path, arrangement: arrangement, fullWidth: width)
        for entry in corpus { offer(entry.word, code: code, frequency: entry.frequency) }
      }
    }
    // Context suggestions already belong to the same offline word engine.
    // Include them even if the endpoint-filtered corpus omitted the word.
    for entry in weights.sorted(by: { $0.key < $1.key }) {
      let pieces = entry.key.split(separator: "|", maxSplits: 1).map(String.init)
      guard pieces.count == 2, languages.contains(pieces[0]),
            (2...32).contains(pieces[1].count),
            pieces[1].allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { continue }
      offer(pieces[1], code: pieces[0])
    }
    for word in learned.sorted(by: {
      $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
    }).prefix(120).map(\.key) where bonuses[word] == nil {
      offer(word, code: languages[0])
    }
    return (words, bonuses)
  }

  func learnedSwipeCounts(preferred: [String]) -> [String: Int] {
    var permitted = Set(LatinWordSuggestionPolicy.preferredCodes(preferred))
    if !permitted.isDisjoint(with: ["en", "de"]) { permitted.insert("und") }
    let counts = self.defaults?.dictionary(forKey: self.storageKey) as? [String: Int] ?? [:]
    var words = [String: Int]()
    for (entry, count) in counts where count > 0 {
      let pieces = entry.split(separator: "|", maxSplits: 1).map(String.init)
      guard pieces.count == 2, permitted.contains(pieces[0]),
            (2...32).contains(pieces[1].count),
            pieces[1].allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { continue }
      let key = LatinSwipeDecoder.surfaceKey(pieces[1])
      words[key] = max(words[key] ?? 0, count)
    }
    return words
  }

  static let commonWords: [String: [String]] = [
    "en": [
      "aite", "wanna", "gonna", "gotta", "kinda", "sorta", "lemme", "gimme",
      "dunno", "ain't", "y'all", "nope", "yup", "nah", "bruh", "sus",
      "lowkey", "highkey", "tho", "cuz", "tbh", "idk", "thinner",
      "chillin", "vibing", "awesome", "legit", "yikes", "yolo", "btw",
      "about", "above", "after", "again", "also", "always", "another", "answer",
      "anything", "apple", "around", "because", "before", "Berlin", "better",
      "book", "business", "can", "change", "check", "city", "come", "company", "become", "becoming",
      "could", "day", "different", "doing", "done", "each", "email", "English",
      "enough", "even", "ever", "evermore", "every", "example", "feel", "find", "first", "food",
      "friend", "from", "German", "Germany", "give", "good", "great", "have",
      "hello", "help", "here", "history", "home", "hope", "how", "idea",
      "important", "information", "into", "just", "keyboard", "know", "language",
      "last", "later", "learn", "left", "like", "little", "long", "look",
      "make", "many", "maybe", "message", "might", "more", "morning", "much",
      "music", "need", "never", "next", "night", "nothing", "now", "number",
      "often", "okay", "only", "other", "people", "place", "please", "possible",
      "question", "really", "right", "same", "school", "sentence", "should",
      "penetrate", "penetration", "strange", "stranger", "strangely", "tight",
      "tightly", "triangle", "translate", "translation", "transcribe",
      "transcription", "technology", "technical", "testing", "testimony",
      "temperature", "temporary", "important", "interesting", "interested",
      "international", "information", "influence", "influential",
      "difference", "different", "difficult", "difficulty", "development",
      "developing", "developer", "deliver", "delivering", "delivery",
      "direction", "discussion", "discover", "discovery", "description",
      "communication", "community", "communicate", "connection",
      "conversation", "conversational", "consider", "consideration",
      "conclusion", "consequence", "confidence", "confident", "continue",
      "continuation", "continuous", "correct", "correction", "correctly",
      "character", "characteristic", "challenge", "challenging", "changeable",
      "understanding", "understandable", "understood", "unnecessary",
      "necessary", "necessarily", "naturally", "natural", "nature",
      "experience", "experienced", "experiment", "experimental",
      "environment", "everything", "everywhere", "especially", "essential",
      "expression", "expressing", "explain", "explanation", "example",
      "forward", "following", "function", "functionality", "future",
      "generation", "generally", "government", "happening", "happiness",
      "hardship", "hardware", "hospital", "immediately", "improve",
      "improvement", "improving", "implementation", "implement",
      "individual", "independent", "investigate", "investigation",
      "language", "languages", "learning", "learned", "listening",
      "literally", "location", "managing", "management", "meaning",
      "meaningful", "measurement", "microphone", "movement",
      "paragraph", "parliament", "particular", "particularly",
      "performance", "performing", "permission", "personal", "personally",
      "physical", "position", "possible", "possibly", "powerful",
      "practical", "practice", "problem", "problems", "processing",
      "production", "professional", "progress", "project", "projects",
      "quality", "quantity", "questioning", "recognition", "recognize",
      "relationship", "relationships", "reliable", "reliability",
      "remember", "reminder", "repeated", "repeating", "replacement",
      "represent", "representation", "responsibility", "respond",
      "response", "satisfaction", "satisfied", "situation", "software",
      "something", "sometimes", "speaking", "specifically", "specific",
      "standard", "standing", "struggling", "structure", "successful",
      "sufficient", "sustainability", "system", "systematic", "systematically",
      "some", "someone", "something", "start", "still", "story", "such",
      "talk", "thank", "thanks", "that's", "that", "their", "there", "there's", "these", "thing", "think",
      "to", "of", "in", "on", "it", "it's", "is", "at", "as", "be", "by", "we", "we're", "he",
      "me", "my", "do", "don't", "can't", "I'm", "go", "so", "up", "us", "an", "am", "or", "if", "no", "hi",
      "this", "those", "through", "time", "today", "tomorrow", "under",
      "you", "yourself", "younger", "young", "not", "note",
      "actually", "actual", "perhaps", "people", "some", "someone",
      "understand", "until", "very", "want", "water", "week", "well",
      "what", "what's", "when", "where", "which", "while", "whole", "why",
      "will", "with", "without", "word", "work", "world", "would",
      "write", "writing", "year", "yesterday", "your"
    ],
    "de": [
      "naja", "joa", "jup", "nö", "krass", "Digga", "Diggi",
      "Alter", "boah", "Moin", "Jein", "Tschüss", "chillen",
      "chillig", "Bock", "ähm", "öhm", "läuft", "safe", "stabil",
      "mega", "geil", "voll", "echt", "quasi", "halt", "achso",
      "achja", "Brudi", "hammer", "nice", "lol", "nee",
      "aber", "Abend", "alle", "alles", "also", "andere", "Anfang", "Angst",
      "antworten", "Arbeit", "arbeiten", "auch", "auf", "aus", "Bahn",
      "Beispiel", "Berlin", "besser", "bestimmt", "bezahlen", "bitte",
      "bleiben", "brauchen", "danke", "danken", "dann", "darf", "dass",
      "deine", "denken", "Deutsch", "Deutschland", "dich", "diese",
      "direkt", "doch", "dort", "durch", "eigentlich", "einfach", "einige",
      "einmal", "entschuldigung", "erklären", "erste", "etwas", "Familie",
      "finden", "Frage", "fragen", "frei", "Freitag", "Freund", "früh",
      "fühlen", "geben", "gehen", "genau", "gerade", "gern", "gesagt",
      "Geschichte", "gestern", "gibt", "glaube", "gleich", "glücklich",
      "groß", "gut", "gute", "Guten", "habe", "haben", "Hallo",
      "heute", "hier", "Hilfe", "holen", "hören", "immer", "interessant",
      "ja", "jeden", "jetzt", "kann", "kaufen", "kein", "kennen",
      "Kinder", "klein", "kommen", "können", "kurz", "lang", "lange",
      "lassen", "leben", "leider", "lernen", "lesen", "Liebe", "lieb",
      "machen", "manchmal", "mehr", "Meinung", "Menschen", "mich",
      "Mittag", "morgen", "möglich", "müssen", "nach", "Nachricht",
      "nächste", "nicht", "noch", "oder", "ohne", "richtig", "sagen",
      "schauen", "schlecht", "schnell", "schön", "Schule", "schreiben",
      "sehen", "sein", "sehr", "selbst", "sicher", "soll", "später",
      "sprechen", "Stadt", "stehen", "Tag", "tatsächlich", "Telefon",
      "Termin", "trotzdem", "über", "Uhr", "und", "unser", "unter",
      "verstehen", "vielleicht", "viele", "von", "vor", "warum",
      "warten", "weiß", "welche", "wenn", "wer", "werden", "wichtig",
      "wieder", "wie", "wirklich", "wissen", "Woche", "wohnen",
      "wollen", "wurde", "Zeit", "zeigen", "zusammen", "zwischen",
      "zu", "im", "in", "an", "am", "es", "er", "du", "ob", "um", "da", "ab",
    ]
  ]
}

