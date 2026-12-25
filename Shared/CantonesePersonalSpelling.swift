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
      return aliases.filter { $0.scope == scope && $0.spelling == spelling }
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
  static let readingTime: TimeInterval = 0.5
  static let editTime: TimeInterval = 1.0
  static let maximumDistance = 12.0
  private(set) var phase = 0
  private(set) var active = true

  mutating func advance(elapsed: TimeInterval) -> [Event] {
    guard active, elapsed.isFinite, elapsed >= 0 else { return [] }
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
    let below = anchor.maxY + halfH + gap
    let y = above - halfH >= bounds.minY ? above : below
    return CGPoint(x: min(max(anchor.midX, bounds.minX + halfW), bounds.maxX - halfW),
                   y: min(max(y, bounds.minY + halfH), bounds.maxY - halfH))
  }
}
