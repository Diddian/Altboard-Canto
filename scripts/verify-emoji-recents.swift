import Foundation

@main
struct VerifyEmojiRecents {
  static func main() {
    let name = "emoji-recents-test." + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let initial = ["👍", "👍🏽", "👍🏿", "❤️", "👩‍👩‍👧‍👦"]
    func reopen() -> EmojiRecentsStore {
      EmojiRecentsStore(defaults: UserDefaults(suiteName: name), initial: initial)
    }

    precondition(reopen().recent() == initial)
    reopen().remove("👍🏽")
    precondition(reopen().recent() == ["👍", "👍🏿", "❤️", "👩‍👩‍👧‍👦"])
    reopen().remove("🇭🇰")
    precondition(reopen().recent() == ["👍", "👍🏿", "❤️", "👩‍👩‍👧‍👦"])

    let existing = reopen().recent()
    for entry in existing { reopen().remove(entry) }
    precondition(reopen().recent().isEmpty)
    precondition(reopen().remember("👍🏽") == ["👍🏽"])
    precondition(reopen().recent() == ["👍🏽"])

    let legacy = (1...35).map { String($0) }
    defaults.set(legacy, forKey: "canto.emoji.recent.v1")
    precondition(reopen().recent() == Array(legacy.prefix(24)))
    reopen().remove("5")
    precondition(reopen().recent() == Array(legacy.prefix(24)).filter { $0 != "5" })
    print("Emoji Recents: exact removal, persisted empty/reopen, stable order, reinsertion and legacy cap passed")
  }
}
