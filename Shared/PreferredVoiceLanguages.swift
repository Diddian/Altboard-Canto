import Foundation

enum PreferredVoiceLanguages {
  static let legacyChoices = ["yue", "en", "de"]

  static func normalized(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.map { SpeechLanguages.explicitMandarinScript($0) ?? LanguagePriority.code($0) }
      .filter { (SpeechLanguages.selectable.contains($0) || $0 == "zh") && seen.insert($0).inserted }
  }

  struct Choice: Equatable {
    let target: VoiceOutputTarget
    let languageCode: String
    let label: String
  }

  static func shortLabel(for code: String) -> String {
    let script = SpeechLanguages.explicitMandarinScript(code)
    if script == SpeechLanguages.traditionalMandarin { return "繁" }
    if script == SpeechLanguages.simplifiedMandarin { return "简" }
    return VoiceLanguageAbbreviation.shortLabel(for: code)
  }

  static func outputShortLabel(for code: String) -> String {
    let value = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if ["zh-hans", "zh-cn", "zh-sg"].contains(value) { return "简" }
    if ["zh", "zh-hant", "zh-hk", "zh-tw"].contains(value) { return "繁" }
    if ["yue", "yue-hk"].contains(value) { return "粵" }
    return shortLabel(for: code)
  }

  static func choice(for code: String) -> Choice {
    let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-").lowercased()
    let target: VoiceOutputTarget
    switch code {
    case "": target = .original
    case "yue", "yue-hk": target = .cantonese
    case "zh", "zh-hant", "zh-tw", "zh-hk": target = .traditionalChinese
    case "en": target = .english
    case "de": target = .german
    default: target = .custom
    }
    return Choice(target: target, languageCode: currentCode(target: target, custom: code),
                  label: target.abbreviatedLabel(customLanguage: code))
  }

  static func choices(from preferred: [String], saved: String = "") -> [Choice] {
    let custom = VoiceOutputTarget.customLanguageName(saved) == nil ? "" : choice(for: saved).languageCode
    let codes = VoiceOutputSelectionPolicy.outputCodes(
      preferred: normalized(preferred).map { choice(for: $0).languageCode },
      defaults: legacyChoices + ["zh-hant", "zh-hans"], saved: custom
    )
    return [choice(for: "")] + codes.map { choice(for: $0) }
  }

  static func currentCode(target: VoiceOutputTarget, custom: String) -> String {
    switch target {
    case .original: ""
    case .cantonese: "yue"
    case .traditionalChinese: "zh-hant"
    case .english: "en"
    case .german: "de"
    case .custom:
      switch custom.lowercased() {
      case "zh-cn", "zh-sg": "zh-hans"
      default: custom.lowercased()
      }
    }
  }

  /// Provenance belongs to this accepted output, not the next picker selection.
  static func acceptedTranslationCode(
    for options: VoiceOutputConfiguration, receivedModelOutput: Bool
  ) -> String? {
    guard receivedModelOutput, options.target != .original else { return nil }
    let code = currentCode(target: options.target, custom: options.customLanguage)
    return code.isEmpty ? nil : code
  }

  static func next(
    target: VoiceOutputTarget, custom: String, preferred: [String], saved: String = ""
  ) -> Choice {
    let options = choices(from: preferred, saved: saved.isEmpty ? custom : saved)
    let current = choice(for: currentCode(target: target, custom: custom)).languageCode
    guard let index = options.firstIndex(where: { $0.languageCode == current }) else {
      return options[0]
    }
    return options[(index + 1) % options.count]
  }

  static func unexpectedScript(in text: String, allowed: [String]) -> String? {
    let codes = Set(normalized(allowed).map(SpeechLanguages.recognitionCode(for:)))
    guard !codes.isEmpty else { return nil }
    let scalars = Array(text.unicodeScalars)
    let scripts: [(code: String, range: ClosedRange<UInt32>)] = [
      ("th", 0x0E00...0x0E7F),
      ("ar", 0x0600...0x06FF),
      ("ru", 0x0400...0x04FF),
      ("hi", 0x0900...0x097F),
      ("ko", 0xAC00...0xD7AF),
      ("ja", 0x3040...0x30FF)
    ]
    let acceptsHan = !codes.isDisjoint(with: ["yue", "zh", "ja"])
    let han = scalars.filter { (0x3400...0x9FFF).contains($0.value) }.count
    if !acceptsHan && han >= 3 && han * 6 > scalars.count { return "zh" }

    for script in scripts {
      if codes.contains(script.code) { continue }
      let count = scalars.filter { script.range.contains($0.value) }.count
      if count >= 3 && count * 6 > scalars.count { return script.code }
    }
    return nil
  }
}


/// Host translation has independent selectors for each conversation side and meeting.
/// Codes are the identity; localized names and compact labels are display only.
enum HostVoiceLanguageSelection {
  static let other = "other:"

  struct Restoration: Equatable {
    let selection: String
    let otherCode: String?
  }

  static func choices(allowsOriginal: Bool, preferredLanguages: [String] = [],
                      saved: String = "") -> [PreferredVoiceLanguages.Choice] {
    PreferredVoiceLanguages.choices(from: preferredLanguages, saved: saved)
      .filter { allowsOriginal || $0.target != .original }
  }

  static func choice(selection: String, otherCode: String) -> PreferredVoiceLanguages.Choice {
    guard selection == Self.other else { return PreferredVoiceLanguages.choice(for: selection) }
    let code = otherCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    // Invalid custom entry must remain invalid rather than silently selecting
    // Original Language or borrowing the other speaker's language.
    guard VoiceOutputTarget.customLanguageName(code) != nil else {
      return .init(target: .custom, languageCode: code, label: "→")
    }
    return PreferredVoiceLanguages.choice(for: code)
  }

  static func restore(savedCode: String, allowsOriginal: Bool,
                      preferredLanguages: [String] = []) -> Restoration? {
    let choice = PreferredVoiceLanguages.choice(for: savedCode)
    if Self.choices(allowsOriginal: allowsOriginal, preferredLanguages: preferredLanguages)
      .contains(where: { $0.languageCode == choice.languageCode }) {
      return .init(selection: choice.languageCode, otherCode: nil)
    }
    guard choice.target == .custom, VoiceOutputTarget.customLanguageName(choice.languageCode) != nil else {
      return nil
    }
    return .init(selection: Self.other, otherCode: choice.languageCode)
  }
}
