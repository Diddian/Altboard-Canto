import Foundation

@main
struct EmojiToneIdentityChecks {
  static func main() {
    let resolve = EmojiToneIdentity.resolvePreferredTone
    let preference = EmojiToneIdentity.uniformPreference
    let variants = ["🤝", "🤝🏻", "🫱🏻‍🫲🏿", "🤝🏿", "🤝🏽"]
    precondition(resolve("🤝", variants, 0) == "🤝")
    precondition(resolve("🤝", variants, 5) == "🤝🏿", "mixed tone before uniform must not win")
    precondition(resolve("🤝", variants, 3) == "🤝🏽")
    precondition(resolve("🤝", variants, 2) == "🤝", "no synthesized glyph")
    precondition(resolve("✌️", ["✌️", "✌🏻"], 0) == "✌️")
    precondition(resolve("✌️", ["✌️", "✌🏻"], 1) == "✌🏻")
    precondition(preference("🤝") == 0)
    precondition(preference("🫱🏻‍🫲🏿") == nil, "mixed choice must not change global preference")
    precondition(preference("👩🏿‍🤝‍👩🏿") == 5)
    precondition(preference("🤝🏽") == 3)
    print("Emoji tone identity: PASS")
  }
}
