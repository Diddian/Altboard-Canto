import Foundation

// This standalone fixture links the actual picker, SQLite dictionary and
// generated data; it uses an isolated domain instead of the real App Group.
enum AppGroup { static let identifier = "altcanto-picker-fixture." + UUID().uuidString }
enum SharedKey { static let keyboardRomanizationScheme = "keyboardRomanizationScheme" }
enum FeatureDiagnostics {
  enum Feature { case keyboardEmoji, cantonesePronunciation }
  enum State { case ready, fallback, unavailable, slow, selected }
  static func record(_ feature: Feature, _ state: State, durationMs: Int? = nil) {}
}
enum DiagnosticLog { static func write(_ value: String) {} }

@main struct VerifyEmojiPickerSearch {
  @MainActor static func main() {
    defer { UserDefaults(suiteName: AppGroup.identifier)?.removePersistentDomain(forName: AppGroup.identifier) }
    guard JyutpingDictionary.shared.isAvailable, EmojiCatalog.entries.count == 3944 else {
      fail("pinned runtime resources missing")
    }
    var queries = [String]()
    func search(_ text: String, enabled: Bool = true) -> [EmojiCatalogEntry] {
      EmojiCatalog.pickerSearch(text, cantoneseEnabled: enabled) { query, limit in
        check(limit == 6, "dictionary work bound")
        queries.append(query)
        return JyutpingDictionary.shared.candidates(for: query, limit: limit).map(\.text)
      }
    }
    for (input, normalized, expected) in [
      ("hoenggong", "hoenggong", "🇭🇰"),
      ("hoeng gong", "hoenggong", "🇭🇰"),
      ("HOENG   GONG", "hoenggong", "🇭🇰"),
      ("hoeng1 gong2", "hoeng1gong2", "🇭🇰"),
      ("gittaa", "gittaa", "🎸"),
      ("git taa", "gittaa", "🎸"),
      ("git3 taa1", "git3taa1", "🎸"),
    ] {
      queries.removeAll()
      let result = search(input)
      check(result.contains { $0.emoji == expected }, "missing \(expected) for \(input)")
      check(queries == [normalized], "wrong dictionary query for \(input)")
    }

    // Existing direct picker results must not consult romanization or change
    // order, including English words and legitimate region/keyword collisions.
    for query in ["HK", "hk", "Hong kong", "香港", "guitar", "Gitarre", "德國", "日本", "Turkey"] {
      queries.removeAll()
      check(search(query).map(\.emoji) == EmojiCatalog.search(query, group: nil).map(\.emoji),
            "direct result order changed for \(query)")
      check(queries.isEmpty, "unexpected phonetic fallback for \(query)")
    }
    for query in ["hoeng gong", "git taa", "git3 taa1"] {
      queries.removeAll()
      check(search(query, enabled: false).isEmpty && queries.isEmpty, "used disabled Cantonese")
    }
    for query in ["", " zz ", "xzzzzzz9", "xzz-zzzz", "xzzzzzz.abc", "xzzzzzz11", "xzzzzzz 1", "Kzzzzzzz", String(repeating: "x", count: 25)] {
      queries.removeAll()
      _ = search(query)
      check(queries.isEmpty, "accepted invalid phonetic query \(query)")
    }

    let words = ["a", "e", "i", "flag", "person", "heart", "ignored"]
    var requests = 0
    let combined = EmojiCatalog.pickerSearch("xzzzzzzz", cantoneseEnabled: true) { _, limit in
      requests += 1
      check(limit == 6, "wrong fallback limit")
      return words
    }
    let old = words.prefix(6).flatMap { EmojiCatalog.search($0, group: nil) }
    var seen = Set<String>()
    let unique = old.filter { seen.insert($0.emoji).inserted }
    check(unique.count > 700, "saturation fixture must exceed the result bound")
    check(combined.map(\.emoji) == unique.prefix(700).map(\.emoji), "fallback order or bound changed")
    check(requests == 1, "dictionary invoked repeatedly")
    print("Picker search: real spaced/toned Jyutping, direct priority, disabled language, input bounds, unique saturation \(unique.count)→\(combined.count) PASS")
  }

  static func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
    exit(1)
  }

  static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fail(message) }
  }
}
