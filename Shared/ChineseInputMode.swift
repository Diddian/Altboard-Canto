import Foundation

enum ChineseInputMode: String, CaseIterable, Sendable {
  case phonetic
  case quick
  case cangjie
  case stroke

  var title: String {
    switch self {
    case .phonetic: "粵語拼音（Jyutping）"
    case .quick: "速成"
    case .cangjie: "倉頡"
    case .stroke: "筆劃"
    }
  }

  var shortTitle: String {
    switch self {
    case .phonetic: "拼"
    case .quick: "速"
    case .cangjie: "倉"
    case .stroke: "筆"
    }
  }

  var usesShapeTable: Bool { self != .phonetic }
  var isAlphabetic: Bool { self != .stroke }

  var next: Self { Self.nextInCycle(after: self, enabled: Self.allCases, locked: false) }

  static let defaultCycleRaw = allCases.map(\.rawValue).joined(separator: ",")

  static func cycleModes(_ raw: String) -> [Self] {
    let ids = Set(raw.split(separator: ",").compactMap { Self(rawValue: String($0)) })
    let modes = allCases.filter(ids.contains)
    return modes.isEmpty ? allCases : modes
  }

  static func cycleAfterChanging(_ mode: Self, enabled: Bool, raw: String) -> String {
    var modes = Set(cycleModes(raw))
    if enabled { modes.insert(mode) }
    else if modes.count > 1 { modes.remove(mode) }
    return allCases.filter(modes.contains).map(\.rawValue).joined(separator: ",")
  }

  static func effectiveMode(stored: String, enabled: [Self]) -> Self {
    if let mode = Self(rawValue: stored), enabled.contains(mode) { return mode }
    return enabled.first ?? .phonetic
  }

  static func nextInCycle(after current: Self, enabled: [Self], locked: Bool) -> Self {
    let effective = effectiveMode(stored: current.rawValue, enabled: enabled)
    guard !locked, let index = enabled.firstIndex(of: effective) else { return effective }
    return enabled[(index + 1) % enabled.count]
  }
}

struct InputMethodDescriptor: Hashable, Sendable {
  let languageTag: String
  let identifier: String
  let title: String
  let shortTitle: String
}

enum InputMethodCatalog {
  private static let cantoneseLanguageTag = "yue"

  static let methods: [InputMethodDescriptor] = ChineseInputMode.allCases.map {
    InputMethodDescriptor(
      languageTag: cantoneseLanguageTag, identifier: cantoneseLanguageTag + "." + $0.rawValue,
      title: $0.title, shortTitle: $0.shortTitle
    )
  }

  static func isAvailable(for preferredLanguages: [String], asciiOnly: Bool) -> Bool {
    !asciiOnly && preferredLanguages.contains(cantoneseLanguageTag)
  }

  static func shouldResetComposition(
    from previous: [String], to current: [String], asciiOnly: Bool
  ) -> Bool {
    isAvailable(for: previous, asciiOnly: asciiOnly)
      != isAvailable(for: current, asciiOnly: asciiOnly)
  }

  static func showsAlongsideIdleSuggestions(
    cantoneseAvailable: Bool, hasActiveTypingInteraction: Bool, showsVoiceStatus: Bool
  ) -> Bool {
    cantoneseAvailable && !hasActiveTypingInteraction && !showsVoiceStatus
  }

  static func available(for preferredLanguages: [String]) -> [InputMethodDescriptor] {
    methods.filter { preferredLanguages.contains($0.languageTag) }
  }
}

enum ChineseShapeBoundaryPolicy {
  struct Caret: Equatable {
    let document: UUID
    let epoch: UUID
    let before: String?
    let after: String?
  }

  static func unmatchedLiteral(
    mode: ChineseInputMode, typed: String, hasShapeCandidate: Bool
  ) -> String? {
    guard mode == .quick || mode == .cangjie, !hasShapeCandidate,
          !typed.isEmpty, typed.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    return typed
  }

  /// A buffered shape belongs only to its original verified caret.
  static func canBufferInput(current: Caret?, existing: Caret?, hasBuffer: Bool) -> Bool {
    guard let current else { return false }
    if !hasBuffer { return true }
    return canCommitUnmatchedLiteral(at: existing, current: current)
  }

  static func canCommitUnmatchedLiteral(at original: Caret?, current: Caret?) -> Bool {
    guard let original, let current else { return false }
    return original == current
  }

  static func rebaseAfterOwnInsertion(
    original: Caret?, beforeInsertion: Caret?, afterInsertion: Caret?, inserted: String
  ) -> Caret? {
    guard !inserted.isEmpty, let beforeInsertion, let afterInsertion,
          Self.canCommitUnmatchedLiteral(at: original, current: beforeInsertion),
          afterInsertion.document == beforeInsertion.document,
          afterInsertion.epoch == beforeInsertion.epoch,
          afterInsertion.after == beforeInsertion.after,
          afterInsertion.before == (beforeInsertion.before ?? "") + inserted else { return nil }
    return afterInsertion
  }

  /// Post-mutation receipt. A host may refuse delete/insert despite accepting
  /// calls. Require the exact new owned suffix plus unchanged caret identity.
  static func confirmsTrailingReplacement(original: Caret, current: Caret?,
      typed: String, replacement: String) -> Bool {
    guard !typed.isEmpty, !replacement.isEmpty, typed != replacement,
          let before = original.before, before.hasSuffix(typed), let current,
          current.document == original.document, current.epoch == original.epoch,
          current.after == original.after, let observed = current.before else { return false }
    let expected = String(before.dropLast(typed.count)) + replacement
    // If iOS reveals additional earlier characters after a shorter replacement,
    // the complete expected suffix still proves our original owned region.
    return observed != before && observed.hasSuffix(expected)
  }

  static func literalPayload(_ text: String, addSpace: Bool) -> String {
    text + (addSpace ? " " : "")
  }
}

enum ChineseShapeKeys {
  private static let radicals = Array("日月金木水火土竹戈十大中一弓人心手口尸廿山女田難卜重")
  private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
  private static let hints: [String: String] = {
    Dictionary(uniqueKeysWithValues: zip(alphabet, radicals).map {
      (String($0.0), String($0.1))
    })
  }()

  static func hint(for key: String, mode: ChineseInputMode) -> String? {
    guard mode == .quick || mode == .cangjie else { return nil }
    return hints[key.lowercased()]
  }
}

enum ChineseStrokeKeys {
  struct Key: Sendable {
    let glyph: String
    let code: String
    let accessibilityName: String
  }

  static let keys: [Key] = [
    Key(glyph: "一", code: "m", accessibilityName: "橫"),
    Key(glyph: "丨", code: "/", accessibilityName: "豎"),
    Key(glyph: "丿", code: ",", accessibilityName: "撇"),
    Key(glyph: "丶", code: ".", accessibilityName: "點"),
    Key(glyph: "乛", code: "n", accessibilityName: "折")
  ]
  static let alternates: [[String]] = [
    ["1", "2", "3", "4", "-", "/", ":", ";"],
    ["4", "5", "6", "7", ";", "(", ")", "$"],
    ["7", "8", "9", "0", "$", "&", "@", "\""],
    ["。", "，", "？"],
    ["？", "！", "「", "」"]
  ]
  static func popupStartIndex(keyIndex: Int, optionCount: Int) -> Int {
    guard optionCount > 0 else { return 0 }
    if keyIndex == 0 { return 0 }
    if keyIndex == 2 { return optionCount - 1 }
    return optionCount / 2
  }

  static func popupIndex(horizontalDelta: Double, optionCount: Int,
                         columnWidth: Double, startIndex: Int? = nil) -> Int {
    guard optionCount > 0 else { return 0 }
    let steps = Int((horizontalDelta / max(1, columnWidth)).rounded())
    let initial = startIndex ?? optionCount / 2
    return min(optionCount - 1, max(0, initial + steps))
  }

  static func glyphs(for code: String) -> String {
    let values = Dictionary(uniqueKeysWithValues: keys.map { ($0.code, $0.glyph) })
    return code.map { values[String($0)] ?? String($0) }.joined()
  }
}

enum ChineseShapeRanking {
  static func score(priority: Int, variant: Int, preferred: Int,
                    count: Int, exact: Bool, sharedCount: Int = 0) -> Int {
    let versionPenalty = variant == preferred || variant == 0 ? 0 : 90_000
    let remembered = min(80, max(0, count)) * 2_000
    let crossMethod = min(8, max(0, sharedCount)) * 750
    return (exact ? 0 : 2_000_000_000) + priority / 10
      + versionPenalty - remembered - crossMethod
  }

  static func strokeChoiceBonus(_ count: Int) -> Int {
    min(60, max(0, count)) * 8_000
  }

  static func preferredVariant(_ counts: [String: Int], mode: ChineseInputMode) -> Int {
    let prefix = mode.rawValue + "."
    let three = counts[prefix + "3"] ?? 0
    let five = counts[prefix + "5"] ?? 0
    return five > three + 2 ? 5 : 3
  }
}

// Ephemeral owner-bound Cantonese literal sequence, deliberately not persistent.
struct SpacedCantonesePrefix {
  let literal: String
  let caret: ChineseShapeBoundaryPolicy.Caret

  func fullInput(_ current: String, at now: ChineseShapeBoundaryPolicy.Caret?) -> String? {
    guard !current.isEmpty, let now, now.document == caret.document, now.epoch == caret.epoch,
          now.after == caret.after, let before = now.before,
          let originalBefore = caret.before, before.hasPrefix(originalBefore),
          before.count == originalBefore.count + current.count,
          String(before.suffix(current.count)).caseInsensitiveCompare(current) == .orderedSame,
          (3...256).contains((literal + current).count),
          current.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    return literal + String(before.suffix(current.count))
  }
}

// Shared policy for explicit phonetic phrase candidates; the controller owns
// the only host replacement and rechecks the full caret immediately before it.
enum CantonesePhraseReplacementPolicy {
  static func canReplace(_ typed: String, with replacement: String,
                         before: String?, after: String?, selection: String?) -> Bool {
    let punctuation = "!?.,;:。！？、，；："
    guard (2...256).contains(typed.count), (1...192).contains(replacement.count),
          selection?.isEmpty != false, let before, before.hasSuffix(typed),
          typed.allSatisfy({ ($0.isASCII && ($0.isLetter || $0 == " ")) || punctuation.contains($0) }),
          typed.contains(where: { $0.isASCII && $0.isLetter }),
          typed.filter({ punctuation.contains($0) }) == replacement.filter({ punctuation.contains($0) })
    else { return false }
    if let previous = before.dropLast(typed.count).last, previous.isASCII && (previous.isLetter || previous.isNumber) {
      return false
    }
    if let next = after?.first, next.isASCII && (next.isLetter || next.isNumber) { return false }
    func han(_ character: Character) -> Bool {
      character.unicodeScalars.allSatisfy { scalar in
        (0x3400...0x9fff).contains(scalar.value) || (0x20000...0x323af).contains(scalar.value)
      }
    }
    guard replacement.contains(where: han), replacement.allSatisfy({
      han($0) || ($0.isASCII && ($0.isLetter || $0 == " ")) || punctuation.contains($0)
    }) else { return false }
    // Literal remnants and genuine English words may survive, never be
    // fabricated. Every contiguous Latin run must occur in the owned input.
    var latin = ""
    var nextSource = typed.startIndex
    for character in replacement + " " {
      if character.isASCII && character.isLetter { latin.append(character) }
      else if !latin.isEmpty {
        // Exact case, order and multiplicity: a single source occurrence
        // cannot be reused or moved to invent a different English sequence.
        guard let occurrence = typed.range(of: latin, range: nextSource..<typed.endIndex) else { return false }
        nextSource = occurrence.upperBound
        latin = ""
      }
    }
    return true
  }
}
