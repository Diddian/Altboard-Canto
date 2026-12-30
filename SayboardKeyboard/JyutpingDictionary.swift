import Foundation
import SQLite3

struct JyutpingCandidate: Identifiable, Equatable, Sendable, ConfirmedChoiceLearning.RankedWord {
  let text: String
  let romanization: String
  let pronunciationMask: Int
  var requiresSelection = false
  var isLiteralPreservation = false
  var isExpressive = false
  var isLongPhrase = false
  var isPartialLongPhrase = false

  init(text: String, romanization: String, pronunciationMask: Int = 0) {
    self.text = text
    self.romanization = romanization
    self.pronunciationMask = pronunciationMask
  }

  var id: String { self.text + "|" + self.romanization }
  var isPronunciationMatch: Bool { self.pronunciationMask != 0 }

  var pronunciationHints: [Int: String] {
    guard self.isPronunciationMatch else { return [:] }
    let syllables = self.romanization.split(separator: " ")
    guard syllables.count == self.text.count else { return [:] }
    var hints = [Int: String]()
    for (index, syllable) in syllables.enumerated() {
      if self.pronunciationMask & (1 << index) != 0 {
        hints[index] = String(syllable.dropLast())
      }
    }
    return hints
  }
}

// Non-Sendable reader; exactly one instance per isolation owner. UI access
// remains main-actor isolated; background work never touches this instance.
final class JyutpingDictionary {
  @MainActor static let shared = JyutpingDictionary()

  private var database: OpaquePointer?
  private let statementCache = DictionaryStatementCache()
  private var pronunciationLookupAvailable = false
  private var mixedAliasAvailable = false
  private lazy var mixedAliasKeys: Set<String> = {
    guard self.mixedAliasAvailable, let db = self.database else { return [] }
    return self.statementCache.withStatement(db, sql: "SELECT DISTINCT alias FROM phonetic_aliases") { stmt in
      var keys = Set<String>()
      while sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) {
        keys.insert(String(cString: text))
      }
      return keys
    } ?? []
  }()
  private var personalSpellingData: Data?
  private var personalSpellingSnapshot = CantonesePersonalSpelling.Snapshot.empty
  private var personalPhraseIndex = CantonesePersonalSpelling.PhraseIndex([])
  private var personalPhraseCache: (spelling: String, columns: [String], candidates: [JyutpingCandidate])?

  func personalSpellings() -> CantonesePersonalSpelling.Snapshot {
    let data = self.defaults?.data(forKey: CantonesePersonalSpelling.storageKey)
    if self.personalSpellingData != data {
      self.personalSpellingData = data
      self.personalSpellingSnapshot = CantonesePersonalSpelling.decode(data)
      self.personalPhraseIndex = CantonesePersonalSpelling.PhraseIndex(self.personalSpellingSnapshot.aliases)
      self.personalPhraseCache = nil
    }
    return self.personalSpellingSnapshot
  }

  /// Exact indexed reverse lookup, invoked on a deliberate hold, not every key.
  func canonicalReadings(for text: String) -> [String] {
    guard (1...10).contains(text.count) else { return [] }
    var seen = Set<String>()
    return self.query("SELECT word,romanization FROM entries WHERE word=? ORDER BY priority LIMIT ?",
      argument: text, limit: 12).map(\.romanization).filter { seen.insert($0).inserted }
  }
  private struct ShortPrefixKey: Hashable {
    let columnID: Int
    let prefix: String
  }
  private static let shortPrefixLimit = 72
  private var shortPrefixCoverage = Set<ShortPrefixKey>()
  private static let pronunciationLookup = """
    SELECT e.word,e.romanization,a.hint_mask FROM pronunciation_aliases a
    JOIN entries e ON e.priority=a.priority WHERE a.alias=? ORDER BY a.priority LIMIT ?
    """
  private var corpusAvailable = false
  private var curatedWordWeights = [String: Int]()
  private var curatedGramWeights = [String: Int]()
  private var japaneseExplicitOnly = Set<String>()
  private let defaults = UserDefaults(suiteName: AppGroup.identifier)
  private let memoryKey = CantoneseSchemePreference.candidateStorageKey
  private let schemeKey = CantoneseSchemePreference.preferenceStorageKey

  fileprivate init(reportsReadiness: Bool = true) {
    if reportsReadiness { self.defaults?.set(false, forKey: "canto.ime.offlineDictionaryReady") }
    guard let url = Bundle.main.url(forResource: "jyutping", withExtension: "sqlite3") else {
      DiagnosticLog.write("jyutping: offline dictionary resource missing")
      FeatureDiagnostics.record(.cantonesePronunciation, .unavailable)
      return
    }
    var handle: OpaquePointer?
    if sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
      self.database = handle
      self.shortPrefixCoverage = self.loadShortPrefixCoverage()
      var corpusProbe: OpaquePointer?
      if sqlite3_prepare_v2(handle, "SELECT 1 FROM corpus_ngrams LIMIT 1",
                            -1, &corpusProbe, nil) == SQLITE_OK {
        self.corpusAvailable = sqlite3_step(corpusProbe) == SQLITE_ROW
      }
      _ = sqlite3_finalize(corpusProbe)
      self.curatedWordWeights = self.loadCuratedCounts(table: "curated_cantonese_words")
      self.curatedGramWeights = self.loadCuratedCounts(table: "curated_cantonese_ngrams")
      self.japaneseExplicitOnly = self.loadJapaneseExplicitOnly()
      var pronunciationProbe: OpaquePointer?
      self.pronunciationLookupAvailable = sqlite3_prepare_v2(
        handle, Self.pronunciationLookup, -1, &pronunciationProbe, nil
      ) == SQLITE_OK
      _ = sqlite3_finalize(pronunciationProbe)
      var aliasProbe: OpaquePointer?
      self.mixedAliasAvailable = sqlite3_prepare_v2(handle, "SELECT 1 FROM phonetic_aliases LIMIT 1", -1, &aliasProbe, nil) == SQLITE_OK
      _ = sqlite3_finalize(aliasProbe)
      FeatureDiagnostics.record(
        .cantonesePronunciation, self.pronunciationLookupAvailable ? .ready : .unavailable
      )
      if reportsReadiness { self.defaults?.set(true, forKey: "canto.ime.offlineDictionaryReady") }
    } else {
      sqlite3_close_v2(handle)
      DiagnosticLog.write("jyutping: failed to open offline dictionary")
      FeatureDiagnostics.record(.cantonesePronunciation, .unavailable)
    }
  }

  var isAvailable: Bool { self.database != nil }

  private var storedRomanizationScheme: CantoneseRomanizationScheme {
    CantoneseRomanizationScheme.stored(self.defaults?.string(forKey: SharedKey.keyboardRomanizationScheme))
  }

  func candidates(
    for rawInput: String,
    scheme: CantoneseRomanizationScheme? = nil,
    limit: Int = 12,
    recognizesLatin: (String) -> Bool = { _ in false }, includeMixed: Bool = true
  ) -> [JyutpingCandidate] {
    let selectedScheme = scheme ?? self.storedRomanizationScheme
    if includeMixed, rawInput.count > 96 {
      return self.longSentenceCandidates(for: rawInput, limit: limit,
        scheme: selectedScheme, recognizesLatin: recognizesLatin)
    }
    if includeMixed, let expressive = self.expressiveCandidates(for: rawInput, limit: limit,
      scheme: selectedScheme, recognizesLatin: recognizesLatin) { return expressive }
    if includeMixed, rawInput.contains(" "), self.mixedAliasAvailable {
      return self.mixedSentenceCandidates(for: rawInput, limit: limit, scheme: selectedScheme, recognizesLatin: recognizesLatin)
    }
    let input = rawInput.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    guard self.database != nil, !input.isEmpty, input.count <= 96 else { return [] }
    let hasTone = input.contains(where: \.isNumber)
    let plain = input.filter(\.isLetter)
    guard !plain.isEmpty else { return [] }

    let boundedLimit = min(200, max(1, limit))
    let queryLimit = 72
    var results: [JyutpingCandidate] = []
    var usedWords = Set<String>()
    var originRank = [String: Int]()
    func gatherCandidates(_ candidates: [JyutpingCandidate], rank: Int) {
      for candidate in candidates {
        if usedWords.insert(candidate.text).inserted {
          results.append(candidate)
          originRank[candidate.id] = rank
        }
      }
    }
    func gather(_ sql: String, _ argument: String, rank: Int) {
      gatherCandidates(self.query(sql, argument: argument, limit: queryLimit), rank: rank)
    }

    if hasTone {
      gather("SELECT word,romanization FROM entries WHERE compact=? ORDER BY priority LIMIT ?", input, rank: 0)
      gatherCandidates(self.prefixCandidates(for: input, column: "compact", limit: queryLimit), rank: 2)
    } else {
      let preferenceCounts = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
      let columns = CantoneseSchemePreference.lookupOrder(preferenceCounts)
      for column in columns {
        gather("SELECT word,romanization FROM entries WHERE \(column)=? ORDER BY priority LIMIT ?", plain, rank: 0)
      }
      gather(
        "SELECT word,romanization FROM mixed_aliases WHERE alias=? ORDER BY priority LIMIT ?",
        plain, rank: 1
      )
      for alias in CantoneseRomanizationVariants.variants(for: plain).dropFirst().prefix(3) {
        for column in columns {
          gather("SELECT word,romanization FROM entries WHERE \(column)=? ORDER BY priority LIMIT ?", alias, rank: 1)
        }
        gather(
          "SELECT word,romanization FROM mixed_aliases WHERE alias=? ORDER BY priority LIMIT ?",
          alias, rank: 1
        )
      }
      for column in columns {
        gatherCandidates(self.prefixCandidates(for: plain, column: column, limit: queryLimit), rank: 2)
      }
      if plain.count >= 2 {
        gather("SELECT word,romanization FROM entries WHERE initials=? ORDER BY priority LIMIT ?", plain, rank: 3)
      }
    }
    if !hasTone, (6...48).contains(plain.count),
       !results.contains(where: {
         (originRank[$0.id] ?? 3) <= 1 && $0.text.count >= 2
       }) {
      for candidate in self.ngramCandidates(for: plain, limit: 12) {
        if usedWords.insert(candidate.text).inserted {
          results.append(candidate)
          originRank[candidate.id] = -1
        }
      }
    }

    if !hasTone, !results.contains(where: { (originRank[$0.id] ?? 3) <= 1 }) {
      let suffixes = self.suffixCombinations(for: plain, limit: 12)
      if !suffixes.isEmpty {
        for candidate in suffixes where usedWords.insert(candidate.text).inserted {
          results.append(candidate)
          originRank[candidate.id] = -1
        }
      } else if let repeated = self.repeatedNegationCandidate(for: plain),
                usedWords.insert(repeated.text).inserted {
        results.insert(repeated, at: 0)
        originRank[repeated.id] = 1
      } else if let combined = self.composedCandidate(for: plain),
                usedWords.insert(combined.text).inserted {
        results.insert(combined, at: 0)
        originRank[combined.id] = -1
      }
    }

    let exactSyllables = results.filter { (originRank[$0.id] ?? 3) <= 1 }
      .map { $0.romanization.split(separator: " ").count }.max() ?? 0
    let maximum: Int
    if exactSyllables > 0 {
      maximum = exactSyllables < 3 ? exactSyllables : exactSyllables + 1
    } else {
      maximum = plain.count <= 4 ? 1 : min(6, max(2, plain.count / 3 + 1))
    }
    results.removeAll {
      (originRank[$0.id] ?? 3) >= 2 && $0.text.count > maximum
    }

    if !hasTone, (2...4).contains(plain.count), maximum >= 1,
       results.count < 24 {
      let preferences = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
      for column in CantoneseSchemePreference.lookupOrder(preferences) {
        gather(
          "SELECT word,romanization FROM entries WHERE \(column)>=? AND \(column)<? AND length(word)=1 ORDER BY priority LIMIT ?",
          plain, rank: 2
        )
      }
    }

    if ["zi", "zi1", "ji"].contains(input) {
      gather(
        "SELECT word,romanization FROM entries WHERE word='之' AND compact=? ORDER BY priority LIMIT ?",
        "zi1", rank: 0
      )
    }

    let pronunciationMatches = self.pronunciationMatches(for: input, limit: queryLimit)
    if !pronunciationMatches.isEmpty {
      var indexes = Dictionary(uniqueKeysWithValues: results.enumerated().map { ($0.element.text, $0.offset) })
      for candidate in pronunciationMatches {
        if let index = indexes[candidate.text] {
          let previous = results[index]
          guard !previous.isPronunciationMatch, (originRank[previous.id] ?? 3) >= 2 else { continue }
          results[index] = candidate
        } else {
          indexes[candidate.text] = results.count
          results.append(candidate)
        }
      }
    }

    let counts = self.defaults?.dictionary(forKey: self.memoryKey) as? [String: Int] ?? [:]
    let sharedChoices = ConfirmedChoiceLearning.chineseCounts(defaults: self.defaults)
    var ordered = results.enumerated().sorted { lhs, rhs in
      func group(_ c: JyutpingCandidate) -> Int {
        let rank = c.isPronunciationMatch ? 6 : (originRank[c.id] ?? 3) * 4
        return rank + (c.text.count == 1 ? 0 : 1)
      }
      let aGroup = group(lhs.element), bGroup = group(rhs.element)
      if aGroup != bGroup { return aGroup < bGroup }
      let a = (counts[lhs.element.id] ?? 0) * 9
        + ConfirmedChoiceLearning.chinesePreference(lhs.element.text, counts: sharedChoices)
      let b = (counts[rhs.element.id] ?? 0) * 9
        + ConfirmedChoiceLearning.chinesePreference(rhs.element.text, counts: sharedChoices)
      if a != b { return a > b }
      return lhs.offset < rhs.offset
    }.map(\.element)

    if ["zi", "zi1", "ji"].contains(input),
       let special = ordered.first(where: { $0.text == "の" }) {
      ordered.removeAll { $0.text == "の" }
      if let index = ordered.firstIndex(where: { $0.text == "之" }) {
        let canonical = ordered.remove(at: index)
        ordered.insert(canonical, at: 0)
      }
      ordered.insert(special, at: min(1, ordered.count))
    }

    if !hasTone, plain == "ng",
       let negative = self.query(
         "SELECT word,romanization FROM entries WHERE plain=? AND word='唔' ORDER BY priority LIMIT ?",
         argument: "m", limit: 1
       ).first {
      ordered.removeAll { $0.text == negative.text }
      let preferences = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
      let promote = CantoneseSchemePreference.prefersColloquialNg(preferences)
      ordered.insert(negative, at: min(promote ? 0 : 1, ordered.count))
    }
    if includeMixed, !hasTone, self.mixedAliasAvailable, rawInput.allSatisfy({ $0.isASCII && $0.isLetter }),
       !["ff", "gg"].contains(input), (2...60).contains(input.count),
       ordered.count < boundedLimit || selectedScheme.prefersNewYaleAliases {
      let preferNewYale = selectedScheme.prefersNewYaleAliases
      let pieces = self.mixedChoices(input, preferNewYale: preferNewYale, confirmed: counts)
      var imported = pieces.filter {
        ($0.imported || (preferNewYale && $0.formalTier != nil)) && !$0.contextOnly
      }.map { piece -> JyutpingCandidate in
        var candidate = JyutpingCandidate(text: piece.text, romanization: piece.romanization)
        candidate.requiresSelection = true
        return candidate
      }
      let legacyExact = exactSyllables > 0
      if !legacyExact, input.count >= 6 {
        imported += self.mixedSentenceCandidates(for: input, limit: 12, scheme: selectedScheme)
      }
      var seen = Set(ordered.map(\.text))
      imported = imported.filter { seen.insert($0.text).inserted }
      // Hybrid preserves established candidates. Only the explicit preference
      // can use the formal source prior; no other imported alias is promoted.
      let insertion = min(12, ordered.count)
      ordered.insert(contentsOf: imported.prefix(12), at: insertion)
      if preferNewYale {
        var tiers = [String: Int]()
        var sourceOrder = [String: Int]()
        for (index, piece) in pieces.enumerated() where !piece.contextOnly {
          guard let tier = piece.formalTier else { continue }
          let id = piece.text + "|" + piece.romanization
          tiers[id] = min(tier, tiers[id] ?? tier)
          if sourceOrder[id] == nil { sourceOrder[id] = index }
        }
        // Reorder only exact source-evidenced slots, not prefix/shape/
        // pronunciation results. Keep explicit Japanese/negative compatibility.
        let slots = ordered.indices.filter { index in
          let candidate = ordered[index]
          return !candidate.isPronunciationMatch && tiers[candidate.id] != nil
            && !(["ji", "zi"].contains(input) && ["之", "の"].contains(candidate.text))
            && !(input == "ng" && candidate.text == "唔")
        }
        let values = slots.map { ordered[$0] }.sorted {
          (sourceOrder[$0.id] ?? Int.max) < (sourceOrder[$1.id] ?? Int.max)
        }
        let resorted = NewYalePreferencePolicy.preferredIndices(active: true, typed: input,
          evidence: values.map { candidate in
            (tier: tiers[candidate.id], confirmed: (counts[candidate.id] ?? 0) * 9
              + ConfirmedChoiceLearning.chinesePreference(candidate.text, counts: sharedChoices))
          })
        for (slot, value) in zip(slots, resorted) { ordered[slot] = values[value] }
      }
    }
    // Explicit aliases are always tappable only; a matching standard result is
    // retained as the same word rather than introducing a duplicate.
    let personal = self.personalSpellings().matches(rawInput)
    var personalWords = Set<String>()
    var choices = personal.compactMap { entry -> JyutpingCandidate? in
      guard personalWords.insert(entry.text).inserted else { return nil }
      var candidate = JyutpingCandidate(text: entry.text, romanization: entry.canonical)
      candidate.requiresSelection = true
      return candidate
    }
    choices += self.personalPhraseCandidates(for: rawInput).filter { personalWords.insert($0.text).inserted }
    ordered.removeAll { personalWords.contains($0.text) }
    ordered.insert(contentsOf: choices, at: 0)
    ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults).filter(&ordered)
    // Keep two pronunciation matches reachable in the compact strip while preserving its first ten positions.
    for (offset, candidate) in ordered.filter(\.isPronunciationMatch).prefix(2).enumerated() {
      let slot = 10 + offset
      if let index = ordered.firstIndex(of: candidate), index > slot {
        ordered.remove(at: index)
        ordered.insert(candidate, at: slot)
      }
    }
    return Array(ordered.prefix(boundedLimit))
  }

  /// Use existing indexed spelling columns for plausible alias rewrites, then
  /// verify the original input against the actual word and canonical syllables.
  /// All results are explicitly selectable, never an automatic space commit.
  private func personalPhraseCandidates(for rawInput: String) -> [JyutpingCandidate] {
    _ = self.personalSpellings()
    guard let input = CantonesePersonalSpelling.normalized(rawInput), self.database != nil else { return [] }
    let columns = CantoneseSchemePreference.lookupOrder(self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:])
    if let cache = self.personalPhraseCache, cache.spelling == input, cache.columns == columns { return cache.candidates }
    let rewrites = self.personalPhraseIndex.rewrites(input)
    var result = [JyutpingCandidate]()
    var seen = Set<String>()
    for key in rewrites {
      let sqls = columns.map { "SELECT word,romanization FROM entries WHERE \($0)=? AND length(word)>=2 ORDER BY priority LIMIT ?" }
        + ["SELECT word,romanization FROM mixed_aliases WHERE alias=? AND length(word)>=2 ORDER BY priority LIMIT ?"]
      for sql in sqls {
        for var candidate in self.query(sql, argument: key, limit: 24) {
          guard !seen.contains(candidate.text), self.personalPhraseIndex.validates(input, text: candidate.text, canonical: candidate.romanization) else { continue }
          seen.insert(candidate.text)
          candidate.requiresSelection = true
          result.append(candidate)
          if result.count >= 12 { break }
        }
        if result.count >= 12 { break }
      }
      if result.count >= 12 { break }
    }
    self.personalPhraseCache = (input, columns, result)
    return result
  }

  private func pronunciationMatches(for input: String, limit: Int) -> [JyutpingCandidate] {
    guard self.pronunciationLookupAvailable else { return [] }
    let startedAt = ProcessInfo.processInfo.systemUptime
    let matches = self.query(Self.pronunciationLookup, argument: input, limit: limit)
    let durationMs = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000)
    if durationMs >= 24 {
      FeatureDiagnostics.record(.cantonesePronunciation, .slow, durationMs: durationMs)
    }
    return matches
  }

  func exactRomanization(for rawInput: String) -> String? {
    let input = rawInput.lowercased()
    guard !input.isEmpty, input.count <= 96,
          input.allSatisfy({ $0.isASCII && ($0.isLetter || "123456".contains($0)) })
    else { return nil }

    let expressions: [String] = input.contains(where: \.isNumber)
      ? ["SELECT word,romanization FROM entries WHERE compact=? ORDER BY priority LIMIT ?"]
      : [
          "SELECT word,romanization FROM entries WHERE plain=? ORDER BY priority LIMIT ?",
          "SELECT word,romanization FROM entries WHERE yale=? ORDER BY priority LIMIT ?",
          "SELECT word,romanization FROM entries WHERE sidney=? ORDER BY priority LIMIT ?",
          "SELECT word,romanization FROM mixed_aliases WHERE alias=? ORDER BY priority LIMIT ?"
        ]
    let spellings = input.contains(where: \.isNumber)
      ? [input] : CantoneseRomanizationVariants.variants(for: input)
    let exact = spellings.flatMap { key in
      expressions.flatMap { self.query($0, argument: key, limit: 24) }
    }
    let found = exact.max { a, b in
      a.romanization.split(separator: " ").count < b.romanization.split(separator: " ").count
    }?.romanization
    return found ?? (input.contains(where: \.isNumber) ? nil
      : (self.repeatedNegationCandidate(for: input)
         ?? self.composedCandidate(for: input))?.romanization)
  }

  func hasExactEntry(for rawInput: String) -> Bool {
    if !self.personalSpellings().matches(rawInput).isEmpty || !self.personalPhraseCandidates(for: rawInput).isEmpty { return true }
    let input = rawInput.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    guard !input.isEmpty, input.count <= 96 else { return false }
    let sqls: [String] = input.contains(where: \.isNumber)
      ? ["SELECT word,romanization FROM entries WHERE compact=? LIMIT ?"]
      : [
          "SELECT word,romanization FROM entries WHERE plain=? LIMIT ?",
          "SELECT word,romanization FROM entries WHERE yale=? LIMIT ?",
          "SELECT word,romanization FROM entries WHERE sidney=? LIMIT ?",
          "SELECT word,romanization FROM mixed_aliases WHERE alias=? LIMIT ?"
        ]
    let spellings = input.contains(where: \.isNumber)
      ? [input] : CantoneseRomanizationVariants.variants(for: input)
    if spellings.contains(where: { key in
      sqls.contains { !self.query($0, argument: key, limit: 1).isEmpty }
    }) { return true }
    return !input.contains(where: \.isNumber)
      && (self.repeatedNegationCandidate(for: input) != nil
          || self.composedCandidate(for: input, maxChunks: 3) != nil)
  }

  private func repeatedNegationCandidate(for spelling: String) -> JyutpingCandidate? {
    guard let base = CantoneseRomanizationVariants.repeatedNegationBase(for: spelling),
          (2...12).contains(base.count) else { return nil }
    let predicates: Set<String> = [
      "會", "食", "做", "去", "係", "有", "好", "得", "要", "知", "識",
      "飲", "買", "睇", "聽", "講", "走", "嚟", "行", "返", "坐",
      "瞓", "搵", "愛", "憎", "怕", "慣", "開", "閂", "試", "用",
      "打", "答", "等", "記", "信", "覺", "教", "學", "玩", "跳",
      "笑", "寫", "讀", "唱", "飛", "跟", "忍", "放", "醒",
      "肯", "明", "見", "似", "諗"
    ]
    let preferences = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
    let columns = CantoneseSchemePreference.lookupOrder(preferences)
    for alias in CantoneseRomanizationVariants.variants(for: base) {
      for column in columns {
        let matches = self.query(
          "SELECT word,romanization FROM entries WHERE \(column)=? ORDER BY priority LIMIT ?",
          argument: alias, limit: 24
        )
        if let verb = matches.first(where: { $0.text.count == 1 && predicates.contains($0.text) }) {
          return JyutpingCandidate(
            text: verb.text + "唔" + verb.text,
            romanization: verb.romanization + " m4 " + verb.romanization
          )
        }
      }
    }
    return nil
  }

  private func suffixCombinations(
    for spelling: String, limit: Int
  ) -> [JyutpingCandidate] {
    guard (7...24).contains(spelling.count), limit > 0,
          spelling.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }

    let letters = Array(spelling)
    let preferences = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
    let columns = CantoneseSchemePreference.lookupOrder(preferences)

    func exactMatches(
      _ code: String, minCharacters: Int, maxCharacters: Int
    ) -> [JyutpingCandidate] {
      var found: [JyutpingCandidate] = []
      var seen = Set<String>()
      func collect(_ entries: [JyutpingCandidate]) {
        for candidate in entries
          where (minCharacters...maxCharacters).contains(candidate.text.count)
            && seen.insert(candidate.text).inserted {
          found.append(candidate)
        }
      }
      for spelling in CantoneseRomanizationVariants.variants(for: code).prefix(3) {
        for column in columns {
          collect(self.query(
            "SELECT word,romanization FROM entries WHERE " + column
              + "=? ORDER BY priority LIMIT ?",
            argument: spelling, limit: 24
          ))
          if found.count >= 12 { return Array(found.prefix(12)) }
        }
        collect(self.query(
          "SELECT word,romanization FROM mixed_aliases "
            + "WHERE alias=? ORDER BY priority LIMIT ?",
          argument: spelling, limit: 24
        ))
        if found.count >= 12 { return Array(found.prefix(12)) }
      }
      return found
    }

    for suffixLength in 2...min(6, letters.count - 4) {
      let split = letters.count - suffixLength
      let headSpelling = String(letters[..<split])
      let tailSpelling = String(letters[split...])
      let heads = exactMatches(headSpelling, minCharacters: 2, maxCharacters: 4)
        .filter { $0.romanization.split(separator: " ").count >= 2 }
      guard !heads.isEmpty else { continue }
      let tails = exactMatches(tailSpelling, minCharacters: 1, maxCharacters: 1)
      guard !tails.isEmpty else { continue }

      var results: [JyutpingCandidate] = []
      for head in heads.prefix(2) {
        for tail in tails {
          results.append(JyutpingCandidate(
            text: head.text + tail.text,
            romanization: head.romanization + " " + tail.romanization
          ))
          if results.count >= limit { return results }
        }
      }
      if !results.isEmpty { return results }
    }
    return []
  }

  private func composedCandidate(
    for spelling: String, maxChunks: Int = 8
  ) -> JyutpingCandidate? {
    guard (7...52).contains(spelling.count),
          spelling.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    let letters = Array(spelling)
    let preferences = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
    let columns = CantoneseSchemePreference.lookupOrder(preferences)
    var hits = [String: JyutpingCandidate]()
    var misses = Set<String>()
    func exact(_ range: Range<Int>) -> JyutpingCandidate? {
      let code = String(letters[range])
      if let value = hits[code] { return value }
      if misses.contains(code) { return nil }
      for variant in CantoneseRomanizationVariants.variants(for: code) {
        for column in columns {
          if let value = self.query(
            "SELECT word,romanization FROM entries WHERE \(column)=? ORDER BY priority LIMIT ?",
            argument: variant, limit: 1
          ).first {
            hits[code] = value
            return value
          }
        }
        if let value = self.query(
          "SELECT word,romanization FROM mixed_aliases WHERE alias=? ORDER BY priority LIMIT ?",
          argument: variant, limit: 1
        ).first {
          hits[code] = value
          return value
        }
      }
      misses.insert(code)
      return nil
    }
    func join(_ parts: [JyutpingCandidate]) -> JyutpingCandidate {
      JyutpingCandidate(
        text: parts.map(\.text).joined(),
        romanization: parts.map(\.romanization).joined(separator: " ")
      )
    }
    let final = letters.count
    for split in 2...min(14, final - 2) {
      guard let first = exact(0..<split), first.text.count <= 4,
            let second = exact(split..<final), second.text.count <= 5
      else { continue }
      return join([first, second])
    }
    if final <= 28 {
      for a in 2...min(12, final - 4) {
        guard let first = exact(0..<a), first.text.count <= 4 else { continue }
        for b in (a + 2)...min(a + 12, final - 2) {
          guard let middle = exact(a..<b), middle.text.count <= 4,
                let last = exact(b..<final), last.text.count <= 4
          else { continue }
          return join([first, middle, last])
        }
      }
    }
    guard maxChunks > 3, final <= 52 else { return nil }

    var paths = Array<[JyutpingCandidate]?>(repeating: nil, count: final + 1)
    paths[0] = []
    var probes = 0
    for start in 0..<final {
      guard let prefix = paths[start], prefix.count < maxChunks else { continue }
      let upper = min(14, final - start)
      guard upper >= 2 else { continue }
      for length in stride(from: upper, through: 2, by: -1) {
        if probes >= 84 { break }
        probes += 1
        let finish = start + length
        guard let next = exact(start..<finish),
              next.text.count <= 5 else { continue }
        let proposed = prefix + [next]
        if paths[finish] == nil || proposed.count < paths[finish]!.count {
          paths[finish] = proposed
        }
      }
    }
    guard let chunks = paths[final], (4...maxChunks).contains(chunks.count)
    else { return nil }
    return join(chunks)
  }

  func continuations(after text: String, limit: Int = 9) -> [String] {
    guard !text.isEmpty else { return [] }
    let bounded = max(1, min(limit, 24))
    let hidden = ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults)
    var words: [String] = []
    var seen = Set<String>()
    func collect(_ value: String) {
      guard !value.isEmpty, value.count <= 10, hidden.allows(value),
            seen.insert(value).inserted else { return }
      words.append(value)
    }

    if self.corpusAvailable {
      for prefix in [String(text.suffix(2)), String(text.suffix(1))] {
        guard !prefix.isEmpty, words.count < bounded else { break }
        for value in self.curatedNextWords(after: prefix, limit: 2) {
          collect(value)
        }
        for value in self.corpusContinuations(after: prefix, limit: 2, curated: true) {
          collect(value)
        }
        for value in self.corpusContinuations(after: prefix, limit: bounded * 3) {
          collect(value)
        }
      }
    }

    for prefix in [text, String(text.suffix(2)), String(text.suffix(1))] {
      guard !prefix.isEmpty, words.count < bounded else { break }
      for candidate in self.query(
        "SELECT word,romanization FROM entries WHERE word>=? AND word<? ORDER BY priority LIMIT ?",
        argument: prefix, limit: 48, upperBound: prefix + "\u{10FFFF}"
      ) {
        guard candidate.text.hasPrefix(prefix), candidate.text != prefix else { continue }
        collect(String(candidate.text.dropFirst(prefix.count)))
      }
    }
    if words.count < 3 {
      for fallback in ["嘅", "都", "啦", "喎"] { collect(fallback) }
    }
    let personal = ConfirmedChoiceLearning.chineseCounts(defaults: self.defaults)
    let ranked = words.enumerated().sorted { a, b in
      func position(_ entry: (offset: Int, element: String)) -> Int {
        let confirmed = ConfirmedChoiceLearning.chinesePreference(
          entry.element, counts: personal
        )
        return entry.offset - min(3, confirmed / 2)
      }
      let left = position(a), right = position(b)
      return left == right ? a.offset < b.offset : left < right
    }.map(\.element)
    return Array(ranked.prefix(bounded))
  }

  private func curatedNextWords(after prefix: String, limit: Int) -> [String] {
    guard let database = self.database, (1...2).contains(prefix.count) else { return [] }
    let sql = "SELECT word FROM curated_cantonese_next WHERE prefix=? "
      + "ORDER BY seed_weight DESC,word LIMIT ?"
    return self.statementCache.withStatement(database, sql: sql) { statement in
      let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      _ = prefix.withCString { sqlite3_bind_text(statement, 1, $0, -1, destructor) }
      sqlite3_bind_int(statement, 2, Int32(limit))
      var next = [String]()
      while sqlite3_step(statement) == SQLITE_ROW,
            let text = sqlite3_column_text(statement, 0) {
        next.append(String(cString: text))
      }
      return next
    } ?? []
  }

  private func corpusContinuations(
    after prefix: String, limit: Int, curated: Bool = false
  ) -> [String] {
    guard let database = self.database, (1...2).contains(prefix.count) else { return [] }
    let table = curated ? "curated_cantonese_ngrams" : "corpus_ngrams"
    let weight = curated ? "seed_weight" : "frequency"
    let sql = "SELECT gram FROM \(table) WHERE gram>=? AND gram<? "
      + "AND length(gram)>\(prefix.count) ORDER BY \(weight) DESC LIMIT ?"
    return self.statementCache.withStatement(database, sql: sql) { statement in
      let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      _ = prefix.withCString { sqlite3_bind_text(statement, 1, $0, -1, destructor) }
      _ = (prefix + "\u{10FFFF}").withCString {
        sqlite3_bind_text(statement, 2, $0, -1, destructor)
      }
      sqlite3_bind_int(statement, 3, Int32(limit))
      var suggestions = [String]()
      while sqlite3_step(statement) == SQLITE_ROW,
            let value = sqlite3_column_text(statement, 0) {
        let gram = String(cString: value)
        if gram.hasPrefix(prefix), gram.count > prefix.count {
          suggestions.append(String(gram.dropFirst(prefix.count)))
        }
      }
      return suggestions
    } ?? []
  }

  private func ngramCandidates(for spelling: String, limit: Int) -> [JyutpingCandidate] {
    guard self.corpusAvailable else { return [] }
    let counts = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
    let columns = CantoneseSchemePreference.lookupOrder(counts)

    let decoded = CantoneseNgramDecoder.decode(
      spelling, limit: limit,
      choices: { code in
        var variants = CantoneseRomanizationVariants.variants(for: code)
        if code == "lang" { variants.insert("nang", at: 0) }
        if code == "ng" { variants.insert("m", at: 0) }
        var found = [CantoneseNgramPiece]()
        var seen = Set<String>()
        for variant in variants.prefix(4) {
          for column in columns {
            let matches = self.query(
              "SELECT word,romanization FROM entries WHERE \(column)=? "
                + "AND length(word)<=3 ORDER BY priority LIMIT ?",
              argument: variant, limit: 14
            )
            for candidate in matches where candidate.text.count <= 3 {
              guard candidate.text.count == candidate.romanization.split(separator: " ").count,
                    seen.insert(candidate.text).inserted else { continue }
              found.append(CantoneseNgramPiece(
                text: candidate.text, romanization: candidate.romanization
              ))
            }
          }
          for candidate in self.query(
            "SELECT word,romanization FROM mixed_aliases WHERE alias=? "
              + "AND length(word)<=3 ORDER BY priority LIMIT ?",
            argument: variant, limit: 10
          ) where candidate.text.count <= 3 {
            guard candidate.text.count == candidate.romanization.split(separator: " ").count,
                  seen.insert(candidate.text).inserted else { continue }
            found.append(CantoneseNgramPiece(
              text: candidate.text, romanization: candidate.romanization
            ))
          }
        }
        return Array(found.prefix(5))
      },
      frequency: { self.corpusFrequency($0, table: "corpus_ngrams") },
      wordFrequency: { self.corpusFrequency($0, table: "corpus_words") }
    )
    return decoded.map { JyutpingCandidate(text: $0.text, romanization: $0.romanization) }
  }

  /// Exact alias lookups go through the existing read-only SQLite connection.
  /// The compiler stores canonical readings and source penalties, not products
  /// of every possible spelling combination.
  private func mixedChoices(_ code: String, preferNewYale: Bool = false,
                            confirmed: [String: Int] = [:], longContext: Bool = false) -> [CantoneseNgramDecoder.MixedPiece] {
    guard self.mixedAliasAvailable, let database = self.database,
          (1...14).contains(code.count), self.mixedAliasKeys.contains(code) else { return [] }
    let sql = "SELECT word,romanization,penalty,source FROM phonetic_aliases WHERE alias=? ORDER BY priority,penalty,word,romanization LIMIT ?"
    let rows: [CantoneseNgramDecoder.MixedPiece] = self.statementCache.withStatement(database, sql: sql) { statement in
      let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      _ = code.withCString { sqlite3_bind_text(statement, 1, $0, -1, destructor) }
      sqlite3_bind_int(statement, 2, 24)
      var values = [CantoneseNgramDecoder.MixedPiece]()
      while sqlite3_step(statement) == SQLITE_ROW {
        guard let word = sqlite3_column_text(statement, 0), let reading = sqlite3_column_text(statement, 1),
              let source = sqlite3_column_text(statement, 3) else { continue }
        let canonical = String(cString: reading)
        let syllables = canonical.split(separator: " ").map(String.init)
        let standard = [syllables.map { $0.filter(\.isLetter) }.joined(),
                        syllables.map(CantoneseSyllableEditing.yaleAlias).joined(),
                        syllables.map(CantoneseSyllableEditing.sidneyLauAlias).joined()]
        let tag = String(cString: source)
        let formalTier = preferNewYale
          ? NewYalePreferencePolicy.sourceTier(source: tag, typed: code, canonical: canonical,
            penalty: Int(sqlite3_column_int(statement, 2))) : nil
        values.append(.init(text: String(cString: word), romanization: canonical,
          penalty: Double(max(0, sqlite3_column_int(statement, 2))) * 0.035,
          imported: !standard.contains(code) || tag.contains("shorthand") || tag.contains("context"),
          contextOnly: tag == "kongish-context", shorthand: tag.contains("shorthand"),
          reviewedPhrase: (tag == "kongish-owner" || (longContext && tag == "kongish-reviewed")) && String(cString: word).count >= 2, formalTier: formalTier))
      }
      return values
    } ?? []
    guard preferNewYale else { return rows }
    // Preserve all rows and stable order within the same rank; imported
    // Kongish reviewed phrase/context edges keep their existing priority slots.
    let slots = rows.indices.filter { rows[$0].formalTier != nil }
    let values = slots.map { rows[$0] }
    let order = NewYalePreferencePolicy.preferredIndices(active: true, typed: code,
      evidence: values.map { (tier: $0.formalTier, confirmed: confirmed[$0.text + "|" + $0.romanization] ?? 0) })
    var ranked = rows
    for (slot, value) in zip(slots, order) { ranked[slot] = values[value] }
    return ranked
  }

  /// Expressive recognition is optional, bounded and never changes the
  /// original Latin text unless a user explicitly chooses a Han candidate.
  private func expressiveCandidates(for raw: String, limit: Int,
    scheme: CantoneseRomanizationScheme, recognizesLatin: (String) -> Bool) -> [JyutpingCandidate]? {
    guard self.mixedAliasAvailable, CantoneseExpressiveTyping.hasExpressiveShape(raw),
          (4...96).contains(raw.count) else { return nil }
    let punctuation = String(raw.reversed().prefix { "!?.,;:".contains($0) }.reversed())
    let body = String(raw.dropLast(punctuation.count))
    guard body.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == " ") }) else { return nil }
    if CantoneseExpressiveTyping.isProtectedLatin(body, recognizesLatin: recognizesLatin) {
      var literal = JyutpingCandidate(text: raw, romanization: "")
      literal.requiresSelection = true; literal.isExpressive = true; literal.isLiteralPreservation = true
      return [literal]
    }
    let prefer = scheme.prefersNewYaleAliases
    let counts = prefer ? (self.defaults?.dictionary(forKey: self.memoryKey) as? [String: Int] ?? [:]) : [:]
    let hidden = ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults)
    func lookup(_ code: String) -> [CantoneseNgramDecoder.MixedPiece] {
      self.mixedChoices(code, preferNewYale: prefer, confirmed: counts)
    }
    let pure = !body.contains(" ") ? CantoneseExpressiveTyping.expansions(
      for: body, isAttested: { !lookup($0).isEmpty }, recognizesLatin: recognizesLatin) : []
    if !pure.isEmpty {
      var singles = [JyutpingCandidate]()
      var alternatives = [JyutpingCandidate]()
      var seen = Set<String>()
      let preferred = ["diu":"屌","ha":"哈","hei":"嘻","wor":"喎","dak":"得","duck":"得","ma":"嘛","maa":"嘛",
                       "wa":"嘩","waa":"嘩","gum":"咁","ho":"呵","hor":"呵"]
      func make(_ value: String, _ reading: String) -> JyutpingCandidate? {
        guard seen.insert(value).inserted, hidden.allows(value) else { return nil }
        var c = JyutpingCandidate(text: value + punctuation, romanization: punctuation.isEmpty ? reading : "")
        c.requiresSelection = true; c.isExpressive = true
        return c
      }
      for expansion in pure {
        let options = lookup(expansion.code).filter { $0.text.count == 1 }
        let primary = preferred[expansion.code].flatMap { x in options.first { $0.text == x } }
        for piece in ([primary].compactMap { $0 } + options.filter { $0.text != primary?.text }).prefix(5) {
          let count = expansion.laughter || expansion.wholeUnit ? expansion.repetitions : 1
          if let c = make(String(repeating: piece.text, count: count), Array(repeating: piece.romanization, count: count).joined(separator: " ")) { singles.append(c) }
          if !expansion.laughter && !expansion.wholeUnit && !expansion.leftover.isEmpty {
            let suffix = String(body.suffix(expansion.leftover.count))
            if suffix.lowercased() == expansion.leftover,
               let c = make(piece.text + suffix, "") { alternatives.append(c) }
          }
          if !expansion.laughter, expansion.repetitions > 1,
             let c = make(String(repeating: piece.text,count: expansion.wholeUnit ? 1 : expansion.repetitions),
                            Array(repeating: piece.romanization,count: expansion.wholeUnit ? 1 : expansion.repetitions).joined(separator: " ")) { alternatives.append(c) }
        }
      }
      if let first = singles.first {
        var literal = JyutpingCandidate(text: raw, romanization: "")
        literal.requiresSelection = true; literal.isExpressive = true; literal.isLiteralPreservation = true
        let preferredAlternatives = Array(alternatives.prefix(2))
        return Array(([first] + preferredAlternatives + [literal] + singles.dropFirst() + alternatives.dropFirst(preferredAlternatives.count)).prefix(max(1, min(200,limit))))
      }
    }
    func decode(repeated: Bool) -> [CantoneseNgramDecoder.MixedResult] {
      CantoneseNgramDecoder.decodeMixed(body, limit: min(limit, 16),
        choices: lookup,
        frequency: { self.corpusFrequency($0, table: "corpus_ngrams") },
        wordFrequency: { self.corpusFrequency($0, table: "corpus_words") },
        isLexical: { word, canonical in
          self.query("SELECT word,romanization FROM entries WHERE word=? ORDER BY priority LIMIT ?", argument: word, limit: 8)
            .contains { $0.romanization == canonical }
        }, recognizesLatin: recognizesLatin, expressive: true, repeatExpressive: repeated)
    }
    let singular = decode(repeated: false)
    let repeated = decode(repeated: true)
    var seen = Set<String>()
    let results = (Array(singular.prefix(1)) + Array(repeated.prefix(1)) + singular.dropFirst() + repeated.dropFirst()).filter { seen.insert($0.text).inserted }
    var candidates = results.compactMap { result -> JyutpingCandidate? in
      guard hidden.allows(result.text) else { return nil }
      var candidate = JyutpingCandidate(text: result.text + punctuation,
        romanization: punctuation.isEmpty ? result.romanization : "")
      candidate.requiresSelection = true
      candidate.isExpressive = true
      return candidate
    }
    guard !candidates.isEmpty else { return nil }
    var literal = JyutpingCandidate(text: raw, romanization: "")
    literal.requiresSelection = true
    literal.isLiteralPreservation = true
    literal.isExpressive = true
    if let first = singular.first, first.leftoverText != first.text,
       hidden.allows(first.leftoverText) {
      var surplus = JyutpingCandidate(text: first.leftoverText + punctuation, romanization: "")
      surplus.requiresSelection = true; surplus.isExpressive = true
      candidates.insert(surplus, at: min(1,candidates.count))
    }
    candidates.insert(literal, at: min(3, candidates.count))
    return Array(candidates.prefix(max(1, min(200, limit))))
  }

  // Same offline resource used by the existing English swipe keyboard;
  // load only when the worker first encounters a long compact sentence.
  // No network, no UIKit spell checker, no user text is persisted here.
  private lazy var longLatinWords: Set<String> = {
    guard let url = Bundle.main.url(forResource: "english-frequency", withExtension: "txt"),
          let content = try? String(contentsOf: url, encoding: .utf8) else { return [] }
    var words = Set<String>()
    for line in content.split(whereSeparator: \.isNewline) {
      let fields = line.split(whereSeparator: \.isWhitespace)
      guard fields.count == 2, let count = Int64(fields[1]), count >= 1000,
            (3...12).contains(fields[0].count), fields[0].allSatisfy({ $0.isASCII && $0.isLetter }) else { continue }
      words.insert(fields[0].lowercased())
    }
    return words
  }()

  private func longSentenceCandidates(for raw: String, limit: Int,
    scheme: CantoneseRomanizationScheme, recognizesLatin: (String) -> Bool) -> [JyutpingCandidate] {
    guard self.mixedAliasAvailable, (97...256).contains(raw.count), !Task.isCancelled else { return [] }
    let punctuation = String(raw.reversed().prefix { "!?.,;:。！？、，；：".contains($0) }.reversed())
    let body = String(raw.dropLast(punctuation.count))
    guard body.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == " ") }) else { return [] }
    let prefer = scheme.prefersNewYaleAliases
    let counts = prefer ? (self.defaults?.dictionary(forKey: self.memoryKey) as? [String: Int] ?? [:]) : [:]
    let hidden = ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults)
    func decode(allowUnknown: Bool) -> [CantoneseNgramDecoder.MixedResult] {
      CantoneseNgramDecoder.decodeMixed(body, limit: min(limit, 5),
      choices: { self.mixedChoices($0, preferNewYale: prefer, confirmed: counts, longContext: true) },
      frequency: { self.corpusFrequency($0, table: "corpus_ngrams") },
      wordFrequency: { self.corpusFrequency($0, table: "corpus_words") },
      isLexical: { word, canonical in
        self.query("SELECT word,romanization FROM entries WHERE word=? ORDER BY priority LIMIT ?", argument: word, limit: 8)
          .contains { $0.romanization == canonical }
      }, recognizesLatin: { recognizesLatin($0) || self.longLatinWords.contains($0.lowercased()) }, mayHaveChoice: { self.mixedAliasKeys.contains($0) }, allowUnknown: allowUnknown)
    }
    let strict = decode(allowUnknown: false)
    let decoded = strict.isEmpty && !Task.isCancelled ? decode(allowUnknown: true) : strict
    guard !Task.isCancelled else { return [] }
    var candidates = decoded.compactMap { result -> JyutpingCandidate? in
      guard hidden.allows(result.text) else { return nil }
      var c = JyutpingCandidate(text: result.text + punctuation,
        romanization: punctuation.isEmpty ? result.romanization : "")
      c.requiresSelection = true; c.isLongPhrase = true; c.isPartialLongPhrase = result.unrecognizedCount > 0
      return c
    }
    var literal = JyutpingCandidate(text: raw, romanization: "")
    literal.requiresSelection = true; literal.isLiteralPreservation = true; literal.isLongPhrase = true
    if candidates.first?.isPartialLongPhrase == true { candidates.insert(literal, at: 0) }
    else { candidates.append(literal) }
    return Array(candidates.prefix(max(1, min(6, limit))))
  }

  func mixedSentenceCandidates(for text: String, limit: Int = 12,
                               scheme: CantoneseRomanizationScheme? = nil,
                               recognizesLatin: (String) -> Bool = { _ in false }) -> [JyutpingCandidate] {
    guard self.mixedAliasAvailable else { return [] }
    if text.count > 96 {
      return self.longSentenceCandidates(for: text, limit: limit, scheme: scheme ?? self.storedRomanizationScheme, recognizesLatin: recognizesLatin)
    }
    if let expressive = self.expressiveCandidates(for: text, limit: limit,
      scheme: scheme ?? self.storedRomanizationScheme, recognizesLatin: recognizesLatin) { return expressive }
    let hidden = ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults)
    let preferNewYale = (scheme ?? self.storedRomanizationScheme).prefersNewYaleAliases
    let confirmed = preferNewYale ? (self.defaults?.dictionary(forKey: self.memoryKey) as? [String: Int] ?? [:]) : [:]
    return CantoneseNgramDecoder.decodeMixed(text, limit: min(limit, 16),
      choices: { self.mixedChoices($0, preferNewYale: preferNewYale, confirmed: confirmed) },
      frequency: { self.corpusFrequency($0, table: "corpus_ngrams") },
      wordFrequency: { self.corpusFrequency($0, table: "corpus_words") },
      isLexical: { word, canonical in
        self.query("SELECT word,romanization FROM entries WHERE word=? ORDER BY priority LIMIT ?", argument: word, limit: 8)
          .contains { $0.romanization == canonical }
      }, recognizesLatin: recognizesLatin).compactMap { result in
        guard hidden.allows(result.text) else { return nil }
        var candidate = JyutpingCandidate(text: result.text, romanization: result.romanization)
        candidate.requiresSelection = true
        return candidate
      }
  }

  func requiresExplicitSelection(for word: String) -> Bool {
    self.japaneseExplicitOnly.contains(word)
  }

  private func loadJapaneseExplicitOnly() -> Set<String> {
    guard let database = self.database else { return [] }
    var statement: OpaquePointer?
    let sql = "SELECT word FROM hk_japanese_lexicon WHERE usage!='common'"
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
      sqlite3_finalize(statement)
      return []
    }
    defer { sqlite3_finalize(statement) }
    var words = Set<String>()
    while sqlite3_step(statement) == SQLITE_ROW,
          let text = sqlite3_column_text(statement, 0) {
      words.insert(String(cString: text))
    }
    return words
  }

  private func loadCuratedCounts(table: String) -> [String: Int] {
    guard let database = self.database else { return [:] }
    let sql = table == "curated_cantonese_words"
      ? "SELECT word,seed_weight FROM curated_cantonese_words"
      : "SELECT gram,seed_weight FROM curated_cantonese_ngrams"
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
      sqlite3_finalize(statement)
      return [:]
    }
    defer { sqlite3_finalize(statement) }
    var weights = [String: Int]()
    while sqlite3_step(statement) == SQLITE_ROW,
          let pointer = sqlite3_column_text(statement, 0) {
      weights[String(cString: pointer)] = Int(sqlite3_column_int(statement, 1))
    }
    return weights
  }

  private func corpusFrequency(_ key: String, table: String) -> Int {
    guard let database = self.database, !key.isEmpty else { return 0 }
    let sql = table == "corpus_words"
      ? "SELECT frequency FROM corpus_words WHERE word=? LIMIT 1"
      : "SELECT frequency FROM corpus_ngrams WHERE gram=? LIMIT 1"
    guard let observed = self.statementCache.withStatement(database, sql: sql, { statement in
      let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      _ = key.withCString { pointer in
        sqlite3_bind_text(statement, 1, pointer, -1, destructor)
      }
      return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int(statement, 0)) : 0
    }) else { return 0 }
    if observed > 0 { return observed }
    let seedWeight = table == "corpus_words"
      ? self.curatedWordWeights[key] ?? 0 : self.curatedGramWeights[key] ?? 0
    return min(24, seedWeight * 4)
  }

  func remember(_ candidate: JyutpingCandidate, typed: String? = nil, explicitSelection: Bool = true) {
    if explicitSelection, let typed, let entry = CantonesePersonalSpelling.make(
      spelling: typed, text: candidate.text, canonical: candidate.romanization
    ) {
      CantonesePersonalSpelling.observe(entry, defaults: self.defaults)
    }
    if candidate.isPronunciationMatch {
      FeatureDiagnostics.record(.cantonesePronunciation, .selected)
    } else if explicitSelection, let typed {
      let counts = self.defaults?.dictionary(forKey: self.schemeKey) as? [String: Int] ?? [:]
      let updated = CantoneseSchemePreference.recordingSelection(
        in: counts, typed: typed, canonical: candidate.romanization
      )
      if updated != counts {
        self.defaults?.set(updated, forKey: self.schemeKey)
      }
    }
    let counts = self.defaults?.dictionary(forKey: self.memoryKey) as? [String: Int] ?? [:]
    self.defaults?.set(
      ConfirmedChoiceLearning.increment(
        candidate.id, in: counts, trimAt: 1000, retain: 600
      ),
      forKey: self.memoryKey
    )
    _ = ConfirmedChoiceLearning.rememberConfirmedChinese(
      candidate.text, defaults: self.defaults
    )
  }

  // Static coverage from the generated resource, not a cache of user inputs.
  // Legacy bundles have no table; the original range query remains available.
  private func loadShortPrefixCoverage() -> Set<ShortPrefixKey> {
    guard let database = self.database else { return [] }
    let sql = "SELECT column_id,prefix FROM short_prefix_coverage"
    return self.statementCache.withStatement(database, sql: sql) { statement in
      var keys = Set<ShortPrefixKey>()
      while sqlite3_step(statement) == SQLITE_ROW, let prefix = sqlite3_column_text(statement, 1) {
        keys.insert(.init(columnID: Int(sqlite3_column_int(statement, 0)), prefix: String(cString: prefix)))
      }
      return keys
    } ?? []
  }

  private func prefixCandidates(for input: String, column: String, limit: Int) -> [JyutpingCandidate] {
    // IDs match SHORT_PREFIX_COLUMNS in the resource compiler. Keep SQL
    // interpolation restricted to this existing set of dictionary columns.
    let columnID: Int
    switch column {
    case "plain": columnID = 0
    case "compact": columnID = 1
    case "yale": columnID = 2
    case "sidney": columnID = 3
    default: return []
    }
    if (1...Self.shortPrefixLimit).contains(limit),
       (1...2).contains(input.count),
       self.shortPrefixCoverage.contains(.init(columnID: columnID, prefix: input)) {
      let matches = self.query(
        "SELECT e.word,e.romanization FROM short_prefix_entries p JOIN entries e ON e.priority=p.priority WHERE p.column_id=\(columnID) AND p.prefix=? ORDER BY p.priority LIMIT ?",
        argument: input, limit: limit
      )
      // A prepared resource always has 72 rows for each covered prefix.
      // Preserve the legacy result if a future/older bundle is incomplete.
      if matches.count == limit { return matches }
    }
    return self.query(
      "SELECT word,romanization FROM entries WHERE \(column)>=? AND \(column)<? ORDER BY priority LIMIT ?",
      argument: input, limit: limit
    )
  }

  private func query(
    _ sql: String, argument: String, limit: Int, upperBound: String? = nil
  ) -> [JyutpingCandidate] {
    guard let database = self.database else { return [] }
    return self.statementCache.withStatement(database, sql: sql) { statement in
      let destructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
      let paramCount = sqlite3_bind_parameter_count(statement)
      _ = argument.withCString { pointer in
        sqlite3_bind_text(statement, 1, pointer, -1, destructor)
      }
      if paramCount == 3 {
        _ = (upperBound ?? (argument + "{")).withCString { pointer in
          sqlite3_bind_text(statement, 2, pointer, -1, destructor)
        }
      }
      sqlite3_bind_int(statement, paramCount, Int32(limit))
      var found = [JyutpingCandidate]()
      while sqlite3_step(statement) == SQLITE_ROW {
        guard let word = sqlite3_column_text(statement, 0),
              let romanization = sqlite3_column_text(statement, 1) else { continue }
        let mask = sqlite3_column_count(statement) > 2 ? Int(sqlite3_column_int(statement, 2)) : 0
        found.append(JyutpingCandidate(
          text: String(cString: word), romanization: String(cString: romanization), pronunciationMask: mask
        ))
      }
      return found
    } ?? []
  }
}


// The actor owns its own SQLite connection, statement cache, and read-only
// resource. Cancellation is checked before work and between lookup stages;
// no UIKit, host proxy, raw telemetry, or mutable main reader crosses here.
actor BackgroundCantoneseLookup {
  static let shared = BackgroundCantoneseLookup()
  private lazy var reader = JyutpingDictionary(reportsReadiness: false)

  struct Result: Sendable {
    let ranked: [JyutpingCandidate]
    let sentence: [JyutpingCandidate]
    let hasExactEntry: Bool
  }

  func sentenceCandidates(for text: String, recognizedLatin: Set<String>) -> [JyutpingCandidate]? {
    guard !Task.isCancelled else { return nil }
    let candidates = reader.mixedSentenceCandidates(for: text, limit: 12,
      recognizesLatin: { recognizedLatin.contains($0.lowercased()) })
    return Task.isCancelled ? nil : candidates
  }

  func lookup(prefix: String, sentence: String?, limit: Int,
              recognizedLatin: Set<String>) -> Result? {
    guard !Task.isCancelled else { return nil }
    let known: (String) -> Bool = { recognizedLatin.contains($0.lowercased()) }
    let ranked = self.reader.candidates(for: prefix, limit: limit, recognizesLatin: known)
    guard !Task.isCancelled else { return nil }
    let exact = self.reader.hasExactEntry(for: prefix)
    let sentences = sentence.map {
      self.reader.mixedSentenceCandidates(for: $0, limit: 12, recognizesLatin: known)
    } ?? []
    guard !Task.isCancelled else { return nil }
    return Result(ranked: ranked, sentence: sentences, hasExactEntry: exact)
  }
}
