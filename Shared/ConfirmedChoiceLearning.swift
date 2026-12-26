import Foundation

enum ConfirmedChoiceLearning {
  static let chineseKey = "canto.ime.confirmedChineseChoices.v1"
  static let shapeWordKey = "canto.ime.shapeWordCounts.v1"
  static let shapeGenerationKey = "canto.ime.shapeGenerationCounts.v1"
  static let strokePrefixKey = "canto.ime.strokePrefixSelections.v1"
  static let latinKey = "canto.latin.selectedSuggestions"
  static let customLatinKey = "canto.latin.explicitCustomWords.v1"
  static let customLatinLimit = 256
  static let hiddenKey = "canto.keyboard.hiddenSuggestions.v1"

  // The counted evidence still ages and trims. Explicit saves must survive
  // that maintenance without making every one-off learned choice permanent.
  static func learnedLatinCounts(defaults: UserDefaults?) -> [String: Int] {
    defaults?.dictionary(forKey: latinKey) as? [String: Int] ?? [:]
  }

  private static func validCustomLatinID(_ id: String) -> Bool {
    let parts = id.split(separator: "|", maxSplits: 1)
    guard parts.count == 2, (2...3).contains(parts[0].count),
          parts[0].allSatisfy({ $0.isASCII && $0.isLowercase && $0.isLetter }) else { return false }
    let word = String(parts[1])
    return (3...32).contains(word.count) && word == spelling(word)
      && word.first?.isLetter == true && word.last?.isLetter == true
      && word.allSatisfy { $0.isLetter || $0 == "'" || $0 == "’" }
  }

  static func customLatinWords(defaults: UserDefaults?) -> Set<String> {
    Set((defaults?.stringArray(forKey: customLatinKey) ?? [])
      .filter(validCustomLatinID).prefix(customLatinLimit))
  }

  @discardableResult
  static func saveCustomLatinWord(_ id: String, defaults: UserDefaults?) -> Bool {
    guard let defaults, validCustomLatinID(id) else { return false }
    var saved = customLatinWords(defaults: defaults)
    guard saved.contains(id) || saved.count < customLatinLimit else { return false }
    saved.insert(id)
    defaults.set(saved.sorted(), forKey: customLatinKey)
    return customLatinWords(defaults: defaults) == saved
  }

  static func latinCounts(defaults: UserDefaults?) -> [String: Int] {
    var counts = learnedLatinCounts(defaults: defaults)
    for id in customLatinWords(defaults: defaults) { counts[id] = max(1, counts[id] ?? 0) }
    return counts
  }

  static func spelling(_ word: String) -> String {
    word.lowercased().replacingOccurrences(of: "’", with: "'")
  }

  struct Word: Identifiable {
    let id: String
    let text: String
    let language: String?
    let count: Int
  }

  static func words(defaults: UserDefaults?, cantoneseKey: String) -> [Word] {
    var words = latinCounts(defaults: defaults).compactMap { key, count -> Word? in
      let parts = key.split(separator: "|", maxSplits: 1)
      guard count > 0, parts.count == 2 else { return nil }
      return Word(id: key, text: String(parts[1]), language: String(parts[0]), count: count)
    }
    // The same choice can appear in both a method index and the shared counts.
    var chinese = chineseCounts(defaults: defaults)
    for key in [cantoneseKey, shapeWordKey, strokePrefixKey] {
      let counts = defaults?.dictionary(forKey: key) as? [String: Int] ?? [:]
      for (entry, count) in counts where count > 0 {
        let parts = entry.split(separator: "|", maxSplits: 1)
        guard parts.count == 2 else { continue }
        let word = String(parts[key == cantoneseKey ? 0 : 1])
        chinese[word] = max(chinese[word] ?? 0, count)
      }
    }
    for (word, count) in chinese where count > 0 {
      words.append(Word(id: word, text: word, language: nil, count: count))
    }
    return words.sorted {
      $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count
    }
  }

  struct Search {
    private let needle: String

    init(_ query: String) {
      needle = spelling(query).replacingOccurrences(of: "'", with: "")
    }

    func matches(_ word: String) -> Bool {
      needle.isEmpty || spelling(word).replacingOccurrences(of: "'", with: "").contains(needle)
    }
  }

  static func forget(_ word: Word, defaults: UserDefaults?, cantoneseKey: String) -> Bool {
    guard let defaults else { return false }
    func remove(from key: String, matching matches: (String) -> Bool) {
      guard let counts = defaults.dictionary(forKey: key) else { return }
      let kept = counts.filter { !matches($0.key) }
      if kept.count != counts.count { defaults.set(kept, forKey: key) }
    }
    if word.language != nil {
      remove(from: latinKey) { $0 == word.id }
      var custom = customLatinWords(defaults: defaults)
      if custom.remove(word.id) != nil { defaults.set(custom.sorted(), forKey: customLatinKey) }
      return latinCounts(defaults: defaults)[word.id] == nil
    }
    remove(from: chineseKey) { $0 == word.text }
    remove(from: cantoneseKey) { $0.hasPrefix(word.text + "|") }
    for key in [shapeWordKey, strokePrefixKey] {
      remove(from: key) { $0.hasSuffix("|" + word.text) }
    }
    return chineseCounts(defaults: defaults)[word.text] == nil
  }

  protocol RankedWord {
    var text: String { get }
    var requiresSelection: Bool { get set }
  }

  struct HiddenWords {
    static let limit = 512
    let words: Set<String>

    init(defaults: UserDefaults?) {
      words = Set(defaults?.stringArray(forKey: hiddenKey) ?? [])
    }

    static func canHide(_ word: String) -> Bool {
      guard word.utf8.count <= 384, (1...96).contains(word.count),
            let first = word.unicodeScalars.first, CharacterSet.letters.contains(first)
      else { return false }
      let parts = word.split(separator: " ")
      return parts.count <= 3 && parts.joined(separator: " ") == word
        && word.unicodeScalars.allSatisfy {
          CharacterSet.alphanumerics.contains($0) || CharacterSet.nonBaseCharacters.contains($0)
            || " '’.-\u{200C}\u{200D}".unicodeScalars.contains($0)
        }
    }

    func allows(_ word: String) -> Bool {
      guard !words.isEmpty else { return true }
      let key = spelling(word)
      if words.contains(key) { return false }
      return !key.contains(" ") || !key.split(separator: " ").contains { words.contains(String($0)) }
    }

    func filter<C: RankedWord>(_ candidates: inout [C]) {
      guard !words.isEmpty, let first = candidates.first else { return }
      candidates.removeAll { !allows($0.text) }
      // Hiding the original winner must not silently commit a different word.
      if !candidates.isEmpty, candidates[0].text != first.text {
        candidates[0].requiresSelection = true
      }
    }

    static func setHidden(_ hidden: Bool, word: String, defaults: UserDefaults?) -> Bool {
      guard let defaults else { return false }
      var current = Self(defaults: defaults).words
      let key = spelling(word)
      if hidden {
        guard canHide(key), current.count < limit || current.contains(key) else { return false }
        current.insert(key)
      } else {
        current.remove(key)
      }
      defaults.set(current.sorted(), forKey: hiddenKey)
      return Self(defaults: defaults).words.contains(key) == hidden
    }
  }

  static func increment(
    _ key: String, in previous: [String: Int],
    maximum: Int = 10_000, trimAt: Int = 1_200,
    retain: Int = 600, ageAtTotal: Int = 4_096
  ) -> [String: Int] {
    guard !key.isEmpty, key.count <= 160 else { return previous }
    var counts = previous.filter { $0.value > 0 && !$0.key.isEmpty }
    if counts.values.reduce(0, +) >= ageAtTotal {
      counts = counts.compactMapValues { value in
        let aged = value / 2
        return aged > 0 ? aged : nil
      }
    }
    counts[key] = min(maximum, (counts[key] ?? 0) + 1)
    if counts.count > trimAt {
      counts = Dictionary(uniqueKeysWithValues: counts.sorted {
        $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
      }.prefix(retain).map { ($0.key, $0.value) })
    }
    return counts
  }

  static func chineseCounts(defaults: UserDefaults?) -> [String: Int] {
    defaults?.dictionary(forKey: chineseKey) as? [String: Int] ?? [:]
  }

  @discardableResult
  static func rememberConfirmedChinese(_ text: String, defaults: UserDefaults?) -> Bool {
    guard let defaults, (1...10).contains(text.count),
          text == "の" || text.allSatisfy({ character in
            character.unicodeScalars.allSatisfy { scalar in
              (0x3400...0x9FFF).contains(scalar.value)
                || (0x20000...0x323AF).contains(scalar.value)
            }
          }) else { return false }
    let updated = increment(
      text, in: chineseCounts(defaults: defaults),
      maximum: 96, trimAt: 512, retain: 256, ageAtTotal: 640
    )
    defaults.set(updated, forKey: chineseKey)
    return true
  }

  static func chinesePreference(_ text: String, counts: [String: Int]) -> Int {
    min(8, max(0, counts[text] ?? 0))
  }
}
