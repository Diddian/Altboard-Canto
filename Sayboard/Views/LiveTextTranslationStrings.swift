import Foundation

/// The host can choose its own locale independently of iOS. `locale:` alone
/// formats values; it does not select a different localization bundle.
enum LiveTextTranslationStrings {
  static func text(_ key: String.LocalizationValue, locale: Locale,
                   bundle: Bundle = .main) -> String {
    let normalized = locale.identifier.lowercased().replacingOccurrences(of: "_", with: "-")
    let language: String
    if normalized == "de" || normalized.hasPrefix("de-") { language = "de" }
    else if normalized.hasPrefix("yue") || normalized.hasPrefix("zh-hant")
      || normalized == "zh-hk" || normalized == "zh-tw" || normalized == "zh-mo" { language = "zh-Hant" }
    else if normalized == "zh" || normalized.hasPrefix("zh-") { language = "zh-Hans" }
    else { language = "en" }
    let localizedBundle = bundle.path(forResource: language, ofType: "lproj")
      .flatMap(Bundle.init(path:)) ?? bundle
    return String(localized: key, table: "LiveTextTranslation", bundle: localizedBundle, locale: locale)
  }
}
