import Foundation

/// One stable page of exact emoji sequences, using the existing app-group storage key.
struct EmojiRecentsStore {
  static let pageSize = 24
  private static let key = "canto.emoji.recent.v1"

  let defaults: UserDefaults?
  let initial: [String]

  private static func bounded(_ values: [String]) -> [String] {
    Array(values.prefix(Self.pageSize))
  }

  func recent() -> [String] {
    // Missing storage seeds the defaults. An intentionally emptied page stays empty.
    guard let saved = self.defaults?.stringArray(forKey: Self.key) else {
      return Self.bounded(self.initial)
    }
    let bounded = Self.bounded(saved)
    if saved.count > Self.pageSize {
      self.defaults?.set(bounded, forKey: Self.key)
    }
    return bounded
  }

  func remember(_ emoji: String) -> [String] {
    var values = self.recent().filter { $0 != emoji }
    values.insert(emoji, at: 0)
    let bounded = Self.bounded(values)
    self.defaults?.set(bounded, forKey: Self.key)
    return bounded
  }

  func remove(_ emoji: String) {
    let before = self.recent()
    let after = before.filter { $0 != emoji }
    guard after != before else { return }
    self.defaults?.set(after, forKey: Self.key)
  }
}
