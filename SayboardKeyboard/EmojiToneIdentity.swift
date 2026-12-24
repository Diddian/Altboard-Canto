import Foundation

/// Tone choices must keep the actual RGI glyph identity. Mixed-person choices
/// remain individually selectable, but cannot change a single-tone preference.
enum EmojiToneIdentity {
  private static let tones: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF

  static func uniformPreference(for glyph: String) -> Int? {
    let modifiers = Set(glyph.unicodeScalars.compactMap { scalar in
      tones.contains(scalar.value) ? Int(scalar.value - 0x1F3FA) : nil
    })
    if modifiers.isEmpty { return 0 }
    guard modifiers.count == 1 else { return nil }
    return modifiers.first
  }

  /// Build once for a tone family. Preserve the first exact uniform RGI
  /// choice (same as the scan), and never store a mixed-tone choice.
  static func preferredToneChoices(variants: [String]) -> [Int: String] {
    var choices: [Int: String] = [:]
    for glyph in variants {
      guard let tone = uniformPreference(for: glyph), tone > 0,
            choices[tone] == nil else { continue }
      choices[tone] = glyph
    }
    return choices
  }

  /// Legacy resource fallback only. New catalogues provide the exact neutral
  /// RGI glyph in metadata, including required variation selectors/short forms.
  static func legacyBase(_ glyph: String) -> String {
    String(String.UnicodeScalarView(glyph.unicodeScalars.filter { !tones.contains($0.value) }))
  }
}
