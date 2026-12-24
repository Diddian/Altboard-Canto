import Foundation

struct EmojiCatalogEntry: Identifiable, Sendable {
  let group: String
  let name: String
  let emoji: String
  var keywords = ""
  var baseEmoji: String? = nil
  var id: String { self.emoji }
}

enum EmojiCatalog {
  static let entries: [EmojiCatalogEntry] = {
    guard let url = Bundle.main.url(forResource: "emoji_catalog", withExtension: "tsv"),
          let contents = try? String(contentsOf: url, encoding: .utf8) else {
      FeatureDiagnostics.record(.keyboardEmoji, .fallback)
      return fallback
    }
    let values = contents.split(separator: "\n").dropFirst().compactMap {
      line -> EmojiCatalogEntry? in
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
      guard (3...5).contains(fields.count), !fields[2].isEmpty else { return nil }
      return EmojiCatalogEntry(
        group: String(fields[0]),
        name: String(fields[1]),
        emoji: String(fields[2]),
        keywords: fields.count >= 4 ? String(fields[3]) : "",
        baseEmoji: fields.count == 5 && !fields[4].isEmpty ? String(fields[4]) : nil
      )
    }
    FeatureDiagnostics.record(.keyboardEmoji, values.isEmpty ? .fallback : .ready)
    return values.isEmpty ? fallback : values
  }()

  // Every new catalogue row carries the exact neutral RGI glyph. Keep a
  // compatibility path for older 3/4-column catalogues and fallback assets.
  private static let canonicalBaseByGlyph: [String: String] = {
    let glyphs = Set(entries.map(\.emoji))
    return entries.reduce(into: [:]) { index, entry in
      if let base = entry.baseEmoji, glyphs.contains(base),
         EmojiToneIdentity.uniformPreference(for: base) == 0 {
        index[entry.emoji] = base
      } else {
        index[entry.emoji] = EmojiToneIdentity.legacyBase(entry.emoji)
      }
    }
  }()

  private static func canonicalBase(_ emoji: String) -> String {
    canonicalBaseByGlyph[emoji] ?? EmojiToneIdentity.legacyBase(emoji)
  }

  static let baseEntries: [EmojiCatalogEntry] = {
    var visited = Set<String>()
    return entries.compactMap { entry in
      let base = canonicalBase(entry.emoji)
      guard visited.insert(base).inserted else { return nil }
      return variantsByBase[base]?.first(where: { $0.emoji == base }) ?? entry
    }
  }()

  private static let variantsByBase: [String: [EmojiCatalogEntry]] = {
    Dictionary(grouping: entries) { canonicalBase($0.emoji) }
  }()

  static func skinVariants(for emoji: String) -> [EmojiCatalogEntry] {
    let variants = variantsByBase[canonicalBase(emoji)] ?? []
    guard variants.count > 1 else { return [] }
    return variants
  }

  static var preferredTone: Int {
    get {
      UserDefaults(suiteName: AppGroup.identifier)?
        .integer(forKey: "canto.emoji.skinTone.v1") ?? 0
    }
    set {
      UserDefaults(suiteName: AppGroup.identifier)?
        .set(min(5, max(0, newValue)), forKey: "canto.emoji.skinTone.v1")
    }
  }

  // Catalogue data are immutable for this extension process. Cache at
  // most five exact uniform choices per tone family, not a per-cell scan.
  private static let preferredTonesByBase: [String: [Int: String]] = {
    variantsByBase.reduce(into: [String: [Int: String]]()) { index, family in
      guard family.value.count > 1 else { return }
      let choices = EmojiToneIdentity.preferredToneChoices(variants: family.value.map(\.emoji))
      if !choices.isEmpty { index[family.key] = choices }
    }
  }()

  static func emoji(_ base: String, withTone tone: Int) -> String {
    let canonical = canonicalBase(base)
    let fallback = canonical == base ? base : (baseEntryByGlyph[canonical]?.emoji ?? base)
    guard (1...5).contains(tone), (variantsByBase[canonical]?.count ?? 0) > 1 else {
      return fallback
    }
    return preferredTonesByBase[canonical]?[tone] ?? fallback
  }

  static func selectedTone(for emoji: String) -> Int? {
    EmojiToneIdentity.uniformPreference(for: emoji)
  }

  static let categories = [
    "Smileys & Emotion", "People & Body", "Animals & Nature",
    "Food & Drink", "Travel & Places", "Activities", "Objects",
    "Symbols", "Flags"
  ]

  static let categorizedPages: [(group: String, emoji: [EmojiCatalogEntry])] = {
    var result = [(group: String, emoji: [EmojiCatalogEntry])]()
    for category in categories {
      let matches = baseEntries.filter { $0.group == category }
      for start in stride(from: 0, to: matches.count, by: 24) {
        result.append((group: category, emoji: Array(matches[start..<min(
          start + 24, matches.count
        )])))
      }
    }
    return result
  }()

  static let common = [
    "😂", "🫣", "😨", "😭", "😏", "🤤", "😊", "😜",
    "🫡", "😆", "💔", "🥺", "🤷", "😌", "🤪", "🥹",
    "😱", "😮‍💨", "😩", "😠", "👺", "👊", "🥸", "😴",
    "🥴", "🖤", "👀", "☺️", "😅", "✔️", "🤫", "😔"
  ]

  private static let fallback = common.map { emoji in
    if emoji == "🖤" {
      return EmojiCatalogEntry(
        group: "Smileys & Emotion", name: "black heart", emoji: emoji,
        keywords: "黑心 | schwarzes Herz"
      )
    }
    return EmojiCatalogEntry(group: "Smileys & Emotion", name: emoji, emoji: emoji)
  } + [
    EmojiCatalogEntry(
      group: "Objects", name: "guitar", emoji: "🎸", keywords: "結他 | 吉他 | Gitarre"
    ),
    EmojiCatalogEntry(
      group: "Flags", name: "flag: Hong Kong SAR China", emoji: "🇭🇰", keywords: "香港"
    )
  ]

  static func search(_ text: String, group: String?, limit: Int = 700)
    -> [EmojiCatalogEntry] {
    guard limit > 0 else { return [] }
    let rawQuery = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let query = searchable(rawQuery)
    guard !query.isEmpty || group != nil else {
      return Array(baseEntries.prefix(limit))
    }
    let preferred = preferredSearchEntry(rawQuery: rawQuery, group: group)
    let initial = preferred.map { [$0] } ?? []
    let forms = [query] + (searchAliases[query] ?? [])
    let terms = forms.map { $0.split(whereSeparator: \.isWhitespace) }
    return initial + Array(searchIndex.lazy.filter { row in
      guard (group == nil || row.entry.group == group),
            row.entry.emoji != preferred?.emoji else { return false }
      return query.isEmpty || row.entry.emoji.contains(query)
        || terms.contains { $0.allSatisfy { row.text.contains($0) } }
    }.prefix(limit - initial.count).map { $0.entry })
  }

  // Picker-only fallback. Keep direct emoji/region matches authoritative; the
  // optional Cantonese dictionary is consulted only when no direct match exists.
  // Search Space is a syllable separator (the IME itself accepts compact codes).
  private static let pickerLimit = 700

  static func pickerSearch(
    _ text: String, cantoneseEnabled: Bool, romanizedWords: (String, Int) -> [String]
  ) -> [EmojiCatalogEntry] {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    let direct = search(query, group: nil, limit: pickerLimit)
    guard direct.isEmpty, cantoneseEnabled,
          let normalized = normalizedRomanizedQuery(query) else { return direct }

    var seen = Set<String>()
    var matches = [EmojiCatalogEntry]()
    for word in romanizedWords(normalized, 6).prefix(6) where !word.isEmpty {
      // Keep the existing dictionary/candidate order and exact-glyph identity.
      // Bound the *combined* result, not each candidate independently.
      for entry in search(word, group: nil, limit: pickerLimit) {
        guard seen.insert(entry.emoji).inserted else { continue }
        matches.append(entry)
        if matches.count == pickerLimit { return matches }
      }
    }
    return matches
  }

  private static func normalizedRomanizedQuery(_ query: String) -> String? {
    guard query.utf8.count <= 48, query.allSatisfy(\.isASCII) else { return nil }
    var normalized = ""
    var letterCount = 0
    var toneCanFollow = false
    for character in query.lowercased() {
      if character.isASCII && character.isLetter {
        normalized.append(character)
        letterCount += 1
        toneCanFollow = true
      } else if character == " " {
        // Spaces are allowed between syllables, without changing the displayed
        // text or inserting anything in the host document.
        toneCanFollow = false
      } else if "123456".contains(character), toneCanFollow {
        normalized.append(character)
        toneCanFollow = false
      } else {
        return nil
      }
    }
    guard (3...24).contains(letterCount), normalized.count <= 30 else { return nil }
    return normalized
  }

  private static let baseEntryByGlyph: [String: EmojiCatalogEntry] = {
    Dictionary(baseEntries.map { ($0.emoji, $0) }, uniquingKeysWith: { first, _ in first })
  }()

  private static func preferredSearchEntry(rawQuery: String, group: String?) -> EmojiCatalogEntry? {
    guard !rawQuery.isEmpty else { return nil }
    // Search is explicit, so lowercase of an approved region code may also
    // be used here. The typing index still requires the deliberate uppercase HK.
    guard let glyph = typingIndex.suggestion(for: rawQuery)
      ?? (rawQuery.count == 2 ? typingIndex.suggestion(for: rawQuery.uppercased()) : nil),
      let entry = baseEntryByGlyph[glyph], group == nil || entry.group == group
    else { return nil }
    return entry
  }

  private static func searchable(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                 locale: Locale(identifier: "en_US_POSIX"))
  }

  private static let searchIndex = baseEntries.map {
    (entry: $0, text: searchable($0.name + " " + $0.keywords))
  }

  private static let typingIndex = EmojiTypingIndex(entries: Self.baseEntries.map {
    (name: $0.name, emoji: $0.emoji, keywords: $0.keywords)
  })

  private static let typingIndexPreparation = Task.detached(priority: .utility) {
    _ = Self.typingIndex
    // Default tone 0 needs no tone-table construction. Warm an existing
    // preferred tone off the interaction path when this process starts.
    if Self.preferredTone > 0 { _ = Self.preferredTonesByBase }
  }

  static func prepareTypingSuggestions() async {
    await typingIndexPreparation.value
  }

  static func typingSuggestion(for word: String) -> String? {
    typingIndex.suggestion(for: word)
  }

  static func typingMatch(before: String?) -> EmojiTypingIndex.Match? {
    typingIndex.match(before: before)
  }

  static func canReplaceTypingMatch(
    _ match: EmojiTypingIndex.Match, before: String?, after: String?, selection: String?
  ) -> Bool {
    typingIndex.canReplace(match, before: before, after: after, selection: selection)
  }

  private static var recentsStore: EmojiRecentsStore {
    EmojiRecentsStore(defaults: UserDefaults(suiteName: AppGroup.identifier), initial: Self.common)
  }

  static func recent() -> [String] {
    Self.recentsStore.recent()
  }

  static func remember(_ emoji: String) -> [String] {
    Self.recentsStore.remember(emoji)
  }

  static func removeRecent(_ emoji: String) {
    Self.recentsStore.remove(emoji)
  }

  private static let searchAliases: [String: [String]] = [
    "smile": ["smil", "grin"], "smiling": ["smil", "grin"],
    "哈哈": ["laugh", "grin"], "haha": ["哈哈", "laugh", "grin"],
    "haahaa": ["哈哈", "laugh", "grin"], "笑": ["smil", "grin", "laugh"],
    "心": ["heart"], "愛": ["love"], "貓": ["cat"], "狗": ["dog"],
    "花": ["flower"], "食": ["food"], "旗": ["flag"], "手": ["hand"],
    "火": ["fire"], "香港": ["hong kong"]
  ]
}
