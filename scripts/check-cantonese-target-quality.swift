import Foundation

@main
struct CantoneseTargetQualityChecks {
  static func main() {
    // Common public phrases only, never copy actual customer transcripts.
    let choice = "Hier essen oder zum Mitnehmen?"
    let inputs: [(String, String, Bool, Bool)] = [
      ("喺度食定係拎走呀？", choice, true, true),
      ("堂食定外賣呀？", choice, true, true),
      ("喺度食。", choice, true, false),
      ("決定堂食。", choice, true, false),
      ("Hier essen 定係 zum Mitnehmen？", choice, true, false),
      ("喺度食唔係拎走。", choice, true, false),
      ("喺度食。唔 唔 唔 唔 唔 唔", "Hier essen.", true, false),
      ("唔係呀，唔係呀，唔係呀，唔係呀", "Nein, so nicht.", true, false),
      ("唔唔唔，我未問呀。", "Nein, ich habe noch nicht gefragt.", true, true),
      ("聽日搭 Deutsche Bahn 去柏林。", "Morgen mit der Deutschen Bahn nach Berlin.", true, true),
      ("咁我哋三點喺 Central Station 等啦。", "Drei Uhr an Central Station.", true, true),
      ("19.50", "19.50", true, true),
      ("Morgen früh", "Morgen früh", true, false),
      ("唔唔唔唔唔唔", "Ich", false, true),
    ]
    for (i, row) in inputs.enumerated() {
      precondition(CantoneseTranslationQuality.usable(row.0, source: row.1, enabled: row.2) == row.3,
                   "Output case \(i) failed")
    }
    precondition(CantoneseTranslationQuality.hint(source: choice, retry: false).contains("定係"))
    precondition(CantoneseTranslationQuality.hint(source: "Guten Morgen", retry: true).contains("complete sentence"))
    precondition(!CantoneseTranslationQuality.hint(source: "Guten Morgen", retry: false).contains("拎走"))
    let spoken = VoiceOutputConfiguration(cleanupEnabled: false, target: .cantonese,
                                         register: .faithful, customLanguage: "")
    let raw = "扑街，痴撚线，做乜卵嘢？"
    let normalized = CantoneseOutput.normalizeForOutput(raw, options: spoken)
    for code in ["yue", "yue-HK", "yue-Hant"] {
      let alias = VoiceOutputConfiguration(cleanupEnabled: false, target: .custom,
                                          register: .faithful, customLanguage: code)
      precondition(alias.effectiveTarget == .cantonese)
      precondition(alias.target.targetInstruction(customLanguage: code) == spoken.target.targetInstruction(customLanguage: ""))
      precondition(CantoneseTranslationQuality.applies(to: alias))
      precondition(CantoneseOutput.normalizeForOutput(raw, options: alias) == normalized)
      precondition(VoiceLanguageValidator.matches(normalized, target: .custom, customLanguage: code)
                   == VoiceLanguageValidator.matches(normalized, target: .cantonese))
    }
    let german = VoiceOutputConfiguration(cleanupEnabled: false, target: .german,
                                         register: .faithful, customLanguage: "")
    for code in ["de", "de-DE"] {
      let alias = VoiceOutputConfiguration(cleanupEnabled: false, target: .custom,
                                          register: .faithful, customLanguage: code)
      precondition(alias.effectiveTarget == .german)
      precondition(VoiceOutputPrompt.compactPrompt(for: alias, sourceIsCantonese: true)
                   == VoiceOutputPrompt.compactPrompt(for: german, sourceIsCantonese: true))
      precondition(!VoiceLanguageValidator.matches("Hallo 大佬", target: .custom,
                                                   customLanguage: code, rejectsHan: true))
    }
    for code in ["zh-Hans", "zh-Hant", "zh-HK", "de-CH", "ja", "fr"] {
      let alias = VoiceOutputConfiguration(cleanupEnabled: false, target: .custom,
                                          register: .faithful, customLanguage: code)
      precondition(alias.effectiveTarget == .custom && !CantoneseTranslationQuality.applies(to: alias))
    }
    precondition(CantoneseOutput.originalMandarinScript(preferredLanguages: ["en", "zh-Hans"]) == "zh-hans")
    precondition(CantoneseOutput.originalMandarinScript(preferredLanguages: ["de", "zh-Hant"]) == "zh-hant")
    precondition(CantoneseOutput.originalMandarinScript(preferredLanguages: ["en", "yue", "zh-Hans"]) == nil)
    precondition(CantoneseOutput.originalMandarinScript(preferredLanguages: ["ja", "zh-Hant"]) == nil)
    precondition(CantoneseOutput.originalMandarinScript(preferredLanguages: ["en", "de"]) == nil)
    print("PASS Cantonese output, explicit alias parity and final Mandarin-script cases (no model inference)")
  }
}
