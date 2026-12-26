import Foundation
import CoreGraphics

/// Explicit, local Yue phonetic aliases. Observed selections are evidence for
/// an editor, not dictionary entries; only a confirmed alias can rank.
enum CantonesePersonalSpelling {
  static let storageKey = "canto.ime.personalSpelling.v1"
  static let scope = "yue.phonetic"
  static let maximum = 256
  static let evidenceMaximum = 128

  struct Entry: Codable, Equatable, Hashable, Identifiable, Sendable {
    let scope: String
    let spelling: String
    let text: String
    let canonical: String
    var id: String { scope + "|" + spelling + "|" + text }
  }

  struct Snapshot: Codable, Equatable, Sendable {
    let schemaVersion: Int
    var aliases: [Entry]
    var observed: [Entry]
    static let empty = Self(schemaVersion: 1, aliases: [], observed: [])

    func matches(_ raw: String, scope: String = CantonesePersonalSpelling.scope) -> [Entry] {
      guard let spelling = CantonesePersonalSpelling.normalized(raw) else { return [] }
      let scoped = aliases.filter { $0.scope == scope }
      let exact = scoped.filter { $0.spelling == spelling }
      return exact + scoped.filter { $0.spelling != spelling && CantonesePersonalSpelling.compatible(spelling, with: $0) }
    }

    func priorSpellings(text: String, canonical: String) -> [String] {
      var seen = Set<String>()
      return (aliases + observed).filter { $0.scope == CantonesePersonalSpelling.scope
        && $0.text == text && $0.canonical == canonical }.compactMap {
          seen.insert($0.spelling).inserted ? $0.spelling : nil
        }
    }
  }

  /// Match the composition's compact spelling, but reject punctuation and
  /// malformed tone markers rather than silently deleting them. Keep tones.
  static func normalized(_ raw: String) -> String? {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard (1...48).contains(value.count), value.utf8.count == value.count else { return nil }
    let compact = value.replacingOccurrences(of: " ", with: "")
    // FF/GG are explicitly retained as English short forms by the user.
    guard !["ff", "gg"].contains(compact), !compact.isEmpty,
          compact.first?.isLetter == true else { return nil }
    var lastWasLetter = false
    for character in compact {
      if character.isASCII && character.isLetter { lastWasLetter = true }
      else if "123456".contains(character), lastWasLetter { lastWasLetter = false }
      else { return nil }
    }
    return compact
  }

  /// An omitted tone is not a conflicting tone. Explicitly typed tone digits
  /// must agree with the stored code. A toneless saved alias does not invent
  /// a new explicitly toned spelling.
  static func compatible(_ spelling: String, with entry: Entry) -> Bool {
    if spelling == entry.spelling { return true }
    let typed = Array(spelling), saved = Array(entry.spelling)
    var a = 0, b = 0
    while a < typed.count || b < saved.count {
      if b < saved.count, saved[b].isNumber {
        if a < typed.count, typed[a].isNumber {
          guard typed[a] == saved[b] else { return false }
          a += 1
        }
        b += 1; continue
      }
      if a < typed.count, typed[a].isNumber { return false }
      guard a < typed.count, b < saved.count, typed[a] == saved[b] else { return false }
      a += 1; b += 1
    }
    return true
  }

  /// Cached when the confirmed store changes. Only matching code fragments
  /// can trigger indexed phrase probes. Never scan dictionary words or generate
  /// an arbitrary joined phrase from unrelated homophones.
  struct PhraseIndex {
    private let byCode: [String: [Entry]]
    private let maximumLength: Int
    private static let rewriteLimit = 12
    init(_ aliases: [Entry]) {
      let valid = aliases.filter { $0.scope == CantonesePersonalSpelling.scope }
      byCode = Dictionary(grouping: valid, by: { $0.spelling.filter(\.isLetter) })
      maximumLength = byCode.keys.map(\.count).max() ?? 0
    }

    func rewrites(_ raw: String) -> [String] {
      guard maximumLength > 0, let input = CantonesePersonalSpelling.normalized(raw), input.count > 2 else { return [] }
      let chars = Array(input)
      struct Route: Hashable { let code: String; let aliases: Int }
      var paths = Array(repeating: [Route](), count: chars.count + 1)
      paths[0] = [.init(code: "", aliases: 0)]
      func insert(_ route: Route, at end: Int) {
        if paths[end].contains(route) { return }
        paths[end].append(route)
        if paths[end].count > Self.rewriteLimit {
          paths[end].sort { $0.aliases == $1.aliases ? $0.code < $1.code : $0.aliases > $1.aliases }
          paths[end] = Array(paths[end].prefix(Self.rewriteLimit))
        }
      }
      for start in 0..<chars.count where !paths[start].isEmpty {
        for route in paths[start] {
          insert(.init(code: route.code + (chars[start].isLetter ? String(chars[start]) : ""), aliases: route.aliases), at: start + 1)
        }
        guard chars[start].isLetter else { continue }
        var letters = ""
        for end in (start + 1)...chars.count {
          if chars[end - 1].isLetter { letters.append(chars[end - 1]) }
          if letters.count > maximumLength { break }
          guard let aliases = byCode[letters] else { continue }
          // Do not match before an explicitly typed tone digit; otherwise a
          // wrong-tone spelling could be rewritten as though the tone was omitted.
          if end < chars.count && chars[end].isNumber { continue }
          let segment = String(chars[start..<end])
          for alias in aliases.prefix(8) where CantonesePersonalSpelling.compatible(segment, with: alias) {
            let readings = alias.canonical.split(separator: " ").map(String.init)
            let codes = [readings.map { $0.filter(\.isLetter) }.joined(),
                         readings.map(CantoneseSyllableEditing.yaleAlias).joined(),
                         readings.map(CantoneseSyllableEditing.sidneyLauAlias).joined()]
            for route in paths[start] where route.aliases < 10 {
              for code in Set(codes).sorted() {
                insert(.init(code: route.code + code, aliases: route.aliases + 1), at: end)
              }
            }
          }
        }
      }
      var seen = Set<String>()
      return paths.last!.filter { $0.aliases > 0 }.sorted {
        $0.aliases == $1.aliases ? $0.code < $1.code : $0.aliases > $1.aliases
      }.compactMap { seen.insert($0.code).inserted ? $0.code : nil }.prefix(Self.rewriteLimit).map { $0 }
    }

    /// Validate every source syllable against the exact Chinese word and its
    /// canonical reading. A matching alias must actually be used somewhere.
    func validates(_ raw: String, text: String, canonical: String) -> Bool {
      guard let input = CantonesePersonalSpelling.normalized(raw), (2...10).contains(text.count) else { return false }
      let chars = Array(text), syllables = canonical.split(separator: " ").map(String.init), code = Array(input)
      guard chars.count == syllables.count else { return false }
      struct State: Hashable { let offset: Int; let usedAlias: Bool }
      var states = Array(repeating: Set<State>(), count: chars.count + 1)
      states[0].insert(.init(offset: 0, usedAlias: false))
      func segment(_ offset: Int, _ spelling: String) -> Bool {
        let count = spelling.count
        return offset + count <= code.count && String(code[offset..<offset+count]) == spelling
          && (offset+count == code.count || !code[offset+count].isNumber)
      }
      for i in chars.indices where !states[i].isEmpty {
        let reading = syllables[i], plain = reading.filter(\.isLetter)
        let forms = [plain,CantoneseSyllableEditing.yaleAlias(reading),CantoneseSyllableEditing.sidneyLauAlias(reading)]
        var spellings = Set(forms + forms.map { $0 + String(reading.suffix(1)) })
        if reading == "m4" { spellings.insert("ng"); spellings.insert("ng4") }
        for state in states[i] {
          for spelling in spellings where segment(state.offset, spelling) {
            states[i+1].insert(.init(offset: state.offset+spelling.count, usedAlias: state.usedAlias))
          }
          guard state.offset < code.count else { continue }
          var letters = ""
          for finish in (state.offset+1)...code.count {
            if code[finish-1].isLetter { letters.append(code[finish-1]) }
            if letters.count > maximumLength { break }
            if finish < code.count && code[finish].isNumber { continue }
            guard let aliases = byCode[letters] else { continue }
            let part = String(code[state.offset..<finish])
            for alias in aliases {
              let end = i + alias.text.count
              guard end <= chars.count, String(chars[i..<end]) == alias.text,
                    syllables[i..<end].joined(separator: " ") == alias.canonical,
                    CantonesePersonalSpelling.compatible(part, with: alias) else { continue }
              states[end].insert(.init(offset: finish, usedAlias: true))
            }
          }
        }
      }
      return states[chars.count].contains(.init(offset: code.count, usedAlias: true))
    }
  }

  static func make(spelling: String, text: String, canonical: String,
                   scope requestedScope: String = scope) -> Entry? {
    guard requestedScope == scope, let spelling = normalized(spelling),
          (1...10).contains(text.count), text.unicodeScalars.allSatisfy({
            (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
          }), canonical.count <= 96 else { return nil }
    let syllables = canonical.split(separator: " ")
    guard syllables.count == text.count, syllables.joined(separator: " ") == canonical,
          syllables.allSatisfy({ syllable in
            guard let tone = syllable.last, "123456".contains(tone), syllable.count > 1 else { return false }
            return syllable.dropLast().allSatisfy { $0.isASCII && $0.isLowercase && $0.isLetter }
          }) else { return nil }
    return Entry(scope: requestedScope, spelling: spelling, text: text, canonical: canonical)
  }

  /// An explicit vocabulary draft assembled from independently selected
  /// dictionary words. No host context, insertion or store side effects.
  struct VocabularyDraft: Equatable {
    var spelling: String
    private(set) var components: [Entry] = []

    var text: String { components.map(\.text).joined() }
    var canonical: String { components.map(\.canonical).joined(separator: " ") }
    var entry: Entry? { CantonesePersonalSpelling.make(spelling: spelling, text: text, canonical: canonical) }

    @discardableResult
    mutating func append(text: String, canonical: String) -> Bool {
      guard self.text.count + text.count <= 10,
            let component = CantonesePersonalSpelling.make(spelling: "a", text: text, canonical: canonical) else { return false }
      components.append(component)
      return true
    }

    mutating func removeLast() {
      if !components.isEmpty { components.removeLast() }
    }
  }

  static func decode(_ data: Data?) -> Snapshot {
    guard let data, data.count <= 128_000,
          let payload = try? JSONDecoder().decode(Snapshot.self, from: data),
          payload.schemaVersion == 1 else { return .empty }
    func valid(_ records: [Entry], limit: Int) -> [Entry] {
      var seen = Set<String>()
      return Array(records.compactMap { record in
        guard let entry = make(spelling: record.spelling, text: record.text,
          canonical: record.canonical, scope: record.scope), seen.insert(entry.id).inserted else { return nil }
        return entry
      }.prefix(limit))
    }
    return .init(schemaVersion: 1, aliases: valid(payload.aliases, limit: maximum),
                 observed: valid(payload.observed, limit: evidenceMaximum))
  }

  static func read(defaults: UserDefaults?) -> Snapshot { decode(defaults?.data(forKey: storageKey)) }

  /// Reject unknown future schema without overwriting it, and reject a full
  /// bounded alias list instead of silently evicting user-confirmed mappings.
  @discardableResult
  static func save(_ entry: Entry, replacing previous: Entry? = nil, defaults: UserDefaults?) -> Bool {
    mutate(defaults: defaults) { current in
      guard make(spelling: entry.spelling, text: entry.text, canonical: entry.canonical, scope: entry.scope) == entry else { return false }
      if let previous, !current.aliases.contains(previous) { return false }
      var list = current.aliases.filter { $0 != previous && $0.id != entry.id }
      guard list.count < maximum else { return false }
      list.insert(entry, at: 0)
      current.aliases = list
      return true
    }
  }

  @discardableResult
  static func remove(_ entry: Entry, defaults: UserDefaults?) -> Bool {
    mutate(defaults: defaults) { current in
      guard current.aliases.contains(entry) else { return false }
      current.aliases.removeAll { $0 == entry }
      return true
    }
  }

  static func observe(_ entry: Entry, defaults: UserDefaults?) {
    _ = mutate(defaults: defaults) { current in
      guard make(spelling: entry.spelling, text: entry.text, canonical: entry.canonical, scope: entry.scope) == entry,
            !current.aliases.contains(entry), current.observed.first != entry else { return false }
      current.observed.removeAll { $0.id == entry.id }
      current.observed.insert(entry, at: 0)
      current.observed = Array(current.observed.prefix(evidenceMaximum))
      return true
    }
  }

  static func clearObserved(defaults: UserDefaults?) {
    _ = mutate(defaults: defaults) { current in current.observed.removeAll(); return true }
  }

  private static func mutate(defaults: UserDefaults?, body: (inout Snapshot) -> Bool) -> Bool {
    guard let defaults else { return false }
    let data = defaults.data(forKey: storageKey)
    if let data {
      guard data.count <= 128_000,
            (try? JSONDecoder().decode(Snapshot.self, from: data).schemaVersion) == 1 else { return false }
    }
    var current = decode(data)
    guard body(&current), let encoded = try? JSONEncoder().encode(current), encoded.count <= 128_000 else { return false }
    defaults.set(encoded, forKey: storageKey)
    return read(defaults: defaults) == current
  }
}

/// One continuous touch owns all three outcomes; timing milestones are absolute
/// from touch-down, not independent/competing long-press recognizers.
struct CantoneseSpellingTouch {
  enum Event: Equatable { case select, reading, edit, hideReading }
  enum Mode: Equatable { case spelling, tapOnly }
  let mode: Mode
  init(mode: Mode = .spelling) { self.mode = mode }
  static let readingTime: TimeInterval = 0.5
  static let editTime: TimeInterval = 1.0
  static let maximumDistance = 12.0
  private(set) var phase = 0
  private(set) var active = true

  mutating func advance(elapsed: TimeInterval) -> [Event] {
    guard mode == .spelling, active, elapsed.isFinite, elapsed >= 0 else { return [] }
    var result = [Event]()
    if elapsed >= Self.readingTime, phase == 0 { phase = 1; result.append(.reading) }
    if elapsed >= Self.editTime, phase == 1 { phase = 2; result.append(.edit) }
    return result
  }

  mutating func finish(elapsed: TimeInterval, distance: Double) -> [Event] {
    guard active else { return [] }
    guard distance.isFinite, distance <= Self.maximumDistance, elapsed.isFinite, elapsed >= 0 else { return cancel() }
    var result = advance(elapsed: elapsed)
    active = false
    if phase == 0 { result.append(.select) }
    if phase == 1 { result.append(.hideReading) }
    return result
  }

  mutating func move(distance: Double) -> [Event] {
    guard !distance.isFinite || distance > Self.maximumDistance else { return [] }
    return cancel()
  }

  mutating func cancel() -> [Event] {
    guard active else { return [] }
    active = false
    return phase == 1 ? [.hideReading] : []
  }
}

/// Placement receives the measured tooltip, not a guessed full-width frame.
enum CantoneseSpellingTooltipPlacement {
  static func center(anchor: CGRect, size: CGSize, bounds: CGRect, gap: CGFloat) -> CGPoint {
    let halfW = min(size.width / 2, bounds.width / 2)
    let halfH = min(size.height / 2, bounds.height / 2)
    let above = anchor.minY - halfH - gap
    if above - halfH >= bounds.minY {
      return CGPoint(x: min(max(anchor.midX, bounds.minX + halfW), bounds.maxX - halfW), y: above)
    }
    let left = anchor.minX - gap - bounds.minX
    let right = bounds.maxX - anchor.maxX - gap
    let sideX = right >= left ? anchor.maxX + gap + halfW : anchor.minX - gap - halfW
    return CGPoint(x: min(max(sideX, bounds.minX + halfW), bounds.maxX - halfW),
                   y: min(max(anchor.midY, bounds.minY + halfH), bounds.maxY - halfH))
  }
}
