import Foundation

enum SpeechLanguages {
  static let whisper: Set = [
    "af",
    "am",
    "ar",
    "as",
    "az",
    "ba",
    "be",
    "bg",
    "bn",
    "bo",
    "br",
    "bs",
    "ca",
    "cs",
    "cy",
    "da",
    "de",
    "el",
    "en",
    "es",
    "et",
    "eu",
    "fa",
    "fi",
    "fo",
    "fr",
    "gl",
    "gu",
    "ha",
    "haw",
    "he",
    "hi",
    "hr",
    "ht",
    "hu",
    "hy",
    "id",
    "is",
    "it",
    "ja",
    "jw",
    "ka",
    "kk",
    "km",
    "kn",
    "ko",
    "la",
    "lb",
    "ln",
    "lo",
    "lt",
    "lv",
    "mg",
    "mi",
    "mk",
    "ml",
    "mn",
    "mr",
    "ms",
    "mt",
    "my",
    "ne",
    "nl",
    "nn",
    "no",
    "oc",
    "pa",
    "pl",
    "ps",
    "pt",
    "ro",
    "ru",
    "sa",
    "sd",
    "si",
    "sk",
    "sl",
    "sn",
    "so",
    "sq",
    "sr",
    "su",
    "sv",
    "sw",
    "ta",
    "te",
    "tg",
    "th",
    "tk",
    "tl",
    "tr",
    "tt",
    "uk",
    "ur",
    "uz",
    "vi",
    "yi",
    "yo",
    "yue",
    "zh",
  ]

  static let parakeetV3: Set = [
    "bg",
    "cs",
    "da",
    "de",
    "el",
    "en",
    "es",
    "et",
    "fi",
    "fr",
    "hr",
    "hu",
    "it",
    "lt",
    "lv",
    "mt",
    "nl",
    "pl",
    "pt",
    "ro",
    "ru",
    "sk",
    "sl",
    "sv",
    "uk",
  ]

  static let englishOnly: Set = ["en"]

  static let all: Set<String> = whisper

  // Script variants are a user preference, never model capability identifiers.
  static let traditionalMandarin = "zh-hant"
  static let simplifiedMandarin = "zh-hans"
  static let selectable = selectableCodes(for: all)

  static func selectableCodes(for supported: Set<String>) -> Set<String> {
    guard supported.contains("zh") else { return supported }
    return supported.subtracting(["zh"]).union([traditionalMandarin, simplifiedMandarin])
  }

  static func explicitMandarinScript(_ value: String) -> String? {
    let code = value.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-").lowercased()
    if code == traditionalMandarin { return traditionalMandarin }
    if code == simplifiedMandarin { return simplifiedMandarin }
    return nil
  }

  static func recognitionCode(for code: String) -> String {
    explicitMandarinScript(code) == nil ? code : "zh"
  }

  /// Changing the written script keeps Mandarin at its existing spoken priority.
  static func addingPreferredLanguage(_ code: String, to previous: [String]) -> [String] {
    guard explicitMandarinScript(code) != nil else {
      return previous.contains(code) ? previous : previous + [code]
    }
    var result = [String]()
    var addedMandarin = false
    for existing in previous {
      if recognitionCode(for: existing) == "zh" {
        if !addedMandarin { result.append(code); addedMandarin = true }
      } else {
        result.append(existing)
      }
    }
    if !addedMandarin { result.append(code) }
    return result
  }
}

/// Endonyms do not follow the app's display locale. The display locale remains a search alias.
enum SpeechLanguageNames {
  static func name(for code: String) -> String {
    let canonical = code.replacingOccurrences(of: "_", with: "-").lowercased()
    let base = String(canonical.split(separator: "-").first ?? "")
    if let name = names[canonical] ?? names[base] { return name }
    return Locale(identifier: canonical).localizedString(forLanguageCode: base) ?? code
  }

  static func matches(_ code: String, query: String, locale: Locale) -> Bool {
    let aliases: [String]
    switch code.lowercased() {
    case "zh-hant": aliases = ["Mandarin", "Traditional Chinese", "繁體中文", "普通話", "國語"]
    case "zh-hans": aliases = ["Mandarin", "Simplified Chinese", "简体中文", "普通话"]
    case "yue": aliases = ["Cantonese", "廣東話", "广东话", "粤语"]
    default: aliases = []
    }
    let base = code.split(separator: "-").first.map(String.init) ?? code
    return ([name(for: code), code,
             locale.localizedString(forLanguageCode: code) ?? "",
             locale.localizedString(forLanguageCode: base) ?? ""] + aliases).contains {
      $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
  }

  private static let names: [String: String] = [
    "af": "Afrikaans", "am": "አማርኛ", "ar": "العربية", "as": "অসমীয়া", "az": "Azərbaycanca",
    "ba": "Башҡортса", "be": "Беларуская", "bg": "Български", "bn": "বাংলা", "bo": "བོད་སྐད་",
    "br": "Brezhoneg", "bs": "Bosanski", "ca": "Català", "cs": "Čeština", "cy": "Cymraeg",
    "da": "Dansk", "de": "Deutsch", "el": "Ελληνικά", "en": "English", "es": "Español",
    "et": "Eesti", "eu": "Euskara", "fa": "فارسی", "fi": "Suomi", "fo": "Føroyskt",
    "fr": "Français", "gl": "Galego", "gu": "ગુજરાતી", "ha": "Hausa", "haw": "ʻŌlelo Hawaiʻi",
    "he": "עברית", "hi": "हिन्दी", "hr": "Hrvatski", "ht": "Kreyòl ayisyen", "hu": "Magyar",
    "hy": "Հայերեն", "id": "Bahasa Indonesia", "is": "Íslenska", "it": "Italiano", "ja": "日本語",
    "jw": "Basa Jawa", "jv": "Basa Jawa", "ka": "ქართული", "kk": "Қазақ тілі", "km": "ភាសាខ្មែរ",
    "kn": "ಕನ್ನಡ", "ko": "한국어", "la": "Latina", "lb": "Lëtzebuergesch", "ln": "Lingála",
    "lo": "ລາວ", "lt": "Lietuvių", "lv": "Latviešu", "mg": "Malagasy", "mi": "Te Reo Māori",
    "mk": "Македонски", "ml": "മലയാളം", "mn": "Монгол", "mr": "मराठी", "ms": "Bahasa Melayu",
    "mt": "Malti", "my": "မြန်မာ", "nb": "Norsk bokmål", "ne": "नेपाली", "nl": "Nederlands",
    "nn": "Norsk nynorsk", "no": "Norsk", "oc": "Occitan", "pa": "ਪੰਜਾਬੀ", "pl": "Polski",
    "ps": "پښتو", "pt": "Português", "ro": "Română", "ru": "Русский", "sa": "संस्कृतम्",
    "sd": "سنڌي", "si": "සිංහල", "sk": "Slovenčina", "sl": "Slovenščina", "sn": "ChiShona",
    "so": "Soomaali", "sq": "Shqip", "sr": "Српски", "su": "Basa Sunda", "sv": "Svenska",
    "sw": "Kiswahili", "ta": "தமிழ்", "te": "తెలుగు", "tg": "Тоҷикӣ", "th": "ไทย",
    "tk": "Türkmençe", "tl": "Tagalog", "fil": "Filipino", "tr": "Türkçe", "tt": "Татарча",
    "uk": "Українська", "ur": "اردو", "uz": "Oʻzbekcha", "vi": "Tiếng Việt", "yi": "ייִדיש",
    "yo": "Yorùbá", "yue": "粵語（香港繁體）", "zh": "普通話", "cmn": "普通話",
    "zh-hant": "中文（繁體）", "zh-hans": "中文（簡體）",
  ]
}
