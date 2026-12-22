import Foundation

struct EmojiCatalogEntry: Identifiable, Sendable {
  let group: String
  let name: String
  let emoji: String
  var keywords = ""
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
      guard (3...4).contains(fields.count), !fields[2].isEmpty else { return nil }
      return EmojiCatalogEntry(
        group: String(fields[0]),
        name: String(fields[1]),
        emoji: String(fields[2]),
        keywords: fields.count == 4 ? String(fields[3]) : ""
      )
    }
    FeatureDiagnostics.record(.keyboardEmoji, values.isEmpty ? .fallback : .ready)
    return values.isEmpty ? fallback : values
  }()

  private static let skinToneScalars = Set(0x1F3FB...0x1F3FF)

  private static func normalizedBase(_ emoji: String) -> String {
    String(String.UnicodeScalarView(
      emoji.unicodeScalars.filter { !skinToneScalars.contains(Int($0.value)) }
    ))
  }

  static let baseEntries: [EmojiCatalogEntry] = {
    var visited = Set<String>()
    return entries.compactMap { entry in
      let base = normalizedBase(entry.emoji)
      guard visited.insert(base).inserted else { return nil }
      return variantsByBase[base]?.first(where: { $0.emoji == base }) ?? entry
    }
  }()

  private static let variantsByBase: [String: [EmojiCatalogEntry]] = {
    Dictionary(grouping: entries) { normalizedBase($0.emoji) }
  }()

  static func skinVariants(for emoji: String) -> [EmojiCatalogEntry] {
    let variants = variantsByBase[normalizedBase(emoji)] ?? []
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

  static func emoji(_ base: String, withTone tone: Int) -> String {
    let normalized = normalizedBase(base)
    let fallback = variantsByBase[normalized]?.first(where: { $0.emoji == normalized })?.emoji ?? base
    guard tone > 0, tone <= 5 else { return fallback }
    let modifier = UInt32(0x1F3FA + tone)
    return skinVariants(for: base).first {
      $0.emoji.unicodeScalars.contains { $0.value == modifier }
    }?.emoji ?? fallback
  }

  static func selectedTone(for emoji: String) -> Int {
    for scalar in emoji.unicodeScalars {
      if (0x1F3FB...0x1F3FF).contains(Int(scalar.value)) {
        return Int(scalar.value) - 0x1F3FA
      }
    }
    return 0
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
    )
  ]

  static func search(_ text: String, group: String?, limit: Int = 700)
    -> [EmojiCatalogEntry] {
    let query = searchable(text).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty || group != nil else {
      return Array(baseEntries.prefix(limit))
    }
    let forms = [query] + (searchAliases[query] ?? [])
    let terms = forms.map { $0.split(whereSeparator: \.isWhitespace) }
    return Array(searchIndex.lazy.filter { row in
      guard group == nil || row.entry.group == group else { return false }
      return query.isEmpty || row.entry.emoji.contains(query)
        || terms.contains { $0.allSatisfy { row.text.contains($0) } }
    }.prefix(limit).map { $0.entry })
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

  static let recentPageSize = 24
  private static let recentKey = "canto.emoji.recent.v1"

  static func boundedRecent(_ values: [String]) -> [String] {
    Array(values.prefix(recentPageSize))
  }

  static func recent() -> [String] {
    let defaults = UserDefaults(suiteName: AppGroup.identifier)
    let saved = defaults?.stringArray(forKey: recentKey) ?? []
    let bounded = boundedRecent(saved)
    if saved.count > recentPageSize {
      defaults?.set(bounded, forKey: recentKey)
    }
    return saved.isEmpty ? boundedRecent(common) : bounded
  }

  static func remember(_ emoji: String) -> [String] {
    var values = recent().filter { $0 != emoji }
    values.insert(emoji, at: 0)
    let bounded = boundedRecent(values)
    UserDefaults(suiteName: AppGroup.identifier)?
      .set(bounded, forKey: recentKey)
    return bounded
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
