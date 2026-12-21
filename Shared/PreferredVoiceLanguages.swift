import Foundation

enum PreferredVoiceLanguages {
  static let legacyChoices = ["yue", "en", "de"]

  static func normalized(_ values: [String]) -> [String] {
    LanguagePriority.ordered(values, available: SpeechLanguages.all)
  }

  struct Choice: Equatable {
    let target: VoiceOutputTarget
    let languageCode: String
    let label: String
  }

  static func shortLabel(for code: String) -> String {
    VoiceLanguageAbbreviation.shortLabel(for: code)
  }

  static func outputShortLabel(for code: String) -> String {
    let value = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if ["zh-hans", "zh-cn", "zh-sg"].contains(value) { return "简" }
    if ["zh", "zh-hant", "zh-hk", "zh-tw"].contains(value) { return "繁" }
    if ["yue", "yue-hk"].contains(value) { return "粵" }
    return shortLabel(for: code)
  }

  static func choice(for code: String) -> Choice {
    let code = code.lowercased()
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
      preferred: normalized(preferred), defaults: legacyChoices + ["zh", "zh-hans"], saved: custom
    )
    return [choice(for: "")] + codes.map { choice(for: $0) }
  }

  static func currentCode(target: VoiceOutputTarget, custom: String) -> String {
    switch target {
    case .original: ""
    case .cantonese: "yue"
    case .traditionalChinese: "zh"
    case .english: "en"
    case .german: "de"
    case .custom: custom.lowercased()
    }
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
    let codes = Set(normalized(allowed))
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

