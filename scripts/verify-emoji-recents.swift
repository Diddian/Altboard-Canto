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
    var toneCalls = 0
    func preferredTone(_ emoji: String) -> String {
      toneCalls += 1
      return "👍🏽"
    }
    let painted = initial.map {
      EmojiRecentsStore.presentationGlyph($0, isRecent: true, applyPreferredTone: preferredTone)
    }
    precondition(painted == initial)
    precondition(Set(painted.prefix(3)).count == 3 && toneCalls == 0)
    precondition(EmojiRecentsStore.presentationGlyph("👍", isRecent: false, applyPreferredTone: preferredTone) == "👍🏽")
    precondition(toneCalls == 1)
    precondition(reopen().remember("👍🏿") == ["👍🏿", "👍", "👍🏽", "❤️", "👩‍👩‍👧‍👦"])
    precondition(reopen().remember("👍") == ["👍", "👍🏿", "👍🏽", "❤️", "👩‍👩‍👧‍👦"])
    // Restore the starting history to isolate the exact-removal fixture below.
    defaults.removeObject(forKey: "canto.emoji.recent.v1")
    reopen().remove("👍🏽")
    precondition(reopen().recent() == ["👍", "👍🏿", "❤️", "👩‍👩‍👧‍👦"])
    reopen().remove("🇭🇰")
    precondition(reopen().recent() == ["👍", "👍🏿", "❤️", "👩‍👩‍👧‍👦"])

    let existing = reopen().recent()
    for entry in existing { reopen().remove(entry) }
    precondition(reopen().recent().isEmpty)
    precondition(reopen().remember("👍🏽") == ["👍🏽"])
    precondition(reopen().recent() == ["👍🏽"])

    // Actual presentation owner remains frozen during persistence mutations.
    defaults.removeObject(forKey: "canto.emoji.recent.v1")
    var mounted = EmojiRecentsStore.MountedPage(reopen().recent())
    for glyph in ["👍🏿", "❤️", "🎸", "🎸", "👍"] { _ = reopen().remember(glyph) }
    precondition(mounted.entries == initial)
    precondition(mounted.contains("👍🏽") && !mounted.contains("🎸"))
    reopen().remove("👍🏽")
    mounted.remove("👍🏽")
    precondition(mounted.entries == initial && !mounted.contains("👍🏽"))
    precondition(mounted.entries[3] == "❤️" && mounted.contains("❤️"))
    _ = reopen().remember("👍🏽") // later choose from another page
    precondition(!mounted.contains("👍🏽"))
    let reopened = EmojiRecentsStore.MountedPage(reopen().recent())
    precondition(reopened.entries.prefix(4) == ["👍🏽", "👍", "🎸", "❤️"])
    for glyph in initial { mounted.remove(glyph) }
    precondition(mounted.isEmpty && mounted.entries == initial)

    let legacy = (1...35).map { String($0) }
    defaults.set(legacy, forKey: "canto.emoji.recent.v1")
    precondition(reopen().recent() == Array(legacy.prefix(24)))
    reopen().remove("5")
    precondition(reopen().recent() == Array(legacy.prefix(24)).filter { $0 != "5" })
    print("Emoji Recents: exact removal, persisted empty/reopen, stable order, immediate snapshots, tone identity, and legacy cap passed")
  }
}
