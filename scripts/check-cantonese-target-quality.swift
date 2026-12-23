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
      ("今天我們沒有辦法過去。", "Wir können heute nicht vorbeikommen.", true, false),
      ("今天我们没有办法过去。", "Wir können heute nicht vorbeikommen.", true, false),
      ("你們現在想怎麼辦？", "Was wollt ihr jetzt machen?", true, false),
      ("今日我哋過唔到嚟。", "Wir können heute nicht vorbeikommen.", true, true),
      ("你哋而家想點做呀？", "Was wollt ihr jetzt machen?", true, true),
      ("下午三點，柏林中央車站。", "Drei Uhr am Berliner Hauptbahnhof.", true, true),
      ("好。今天我們沒有辦法過去。", "Okay. Wir können heute nicht vorbeikommen.", true, false),
      ("聽日見。今天我們沒有辦法過去。", "Bis morgen. Wir können heute nicht vorbeikommen.", true, false),
      ("「今天我們沒有辦法過去」呢本書。", "Das Buch „今天我們沒有辦法過去“.", true, true),
      ("「今天我們沒有辦法過去」。", "Wir können heute nicht vorbeikommen.", true, false),
    ]
    for (i, row) in inputs.enumerated() {
      precondition(CantoneseTranslationQuality.usable(row.0, source: row.1, enabled: row.2) == row.3,
                   "Output case \(i) failed")
    }
    precondition(CantoneseTranslationQuality.hint(source: choice, retry: false).contains("定係"))
    precondition(CantoneseTranslationQuality.hint(source: "Guten Morgen", retry: true)
                 .contains("Keep each source sentence complete"))
    precondition(CantoneseTranslationQuality.hint(
      source: "Ist das dein Ernst?", retry: false, sourceLanguage: "de-DE"
    ).contains("你講真㗎？"))
    precondition(!CantoneseTranslationQuality.hint(
      source: "Ist das Ihr Ernst?", retry: false, sourceLanguage: "de", register: .formal
    ).contains("你講真㗎？"))
    precondition(!CantoneseTranslationQuality.hint(
      source: "Bonjour", retry: false, sourceLanguage: "fr"
    ).contains("doch"))
    precondition(CantoneseTranslationQuality.usable(
      "今天我們沒有辦法過去。", source: "Wir können heute nicht vorbeikommen.",
      enabled: true, register: .formal
    ))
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
