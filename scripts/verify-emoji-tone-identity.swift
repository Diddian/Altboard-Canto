import Foundation

@main
struct EmojiToneIdentityChecks {
  static func main() {
    let preference = EmojiToneIdentity.uniformPreference
    // Previous uncached scan as the regression reference, not a second
    // production route.
    let resolve: (String, [String], Int) -> String = { base, variants, tone in
      guard (1...5).contains(tone) else { return base }
      return variants.first { preference($0) == tone } ?? base
    }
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
    let cached = EmojiToneIdentity.preferredToneChoices(variants: variants)
    for tone in 0...6 {
      precondition((cached[tone] ?? "🤝") == resolve("🤝", variants, tone))
    }
    let ordered = EmojiToneIdentity.preferredToneChoices(variants: ["🫱🏻‍🫲🏿", "🤝🏿", "🫱🏿‍🫲🏿", "🤝🏻"])
    precondition(ordered[5] == "🤝🏿" && ordered[1] == "🤝🏻")
    precondition(ordered[0] == nil && ordered[3] == nil)
    precondition(EmojiToneIdentity.preferredToneChoices(variants: ["🫱🏻‍🫲🏿"]).isEmpty)
    print("Emoji tone identity: PASS")
  }
}
