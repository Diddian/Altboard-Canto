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
    // Synthetic public phrases, not recorded conversations. Require both alternatives;
    // accept multiple idiomatic renderings, never rewrite a transcript.
    let rows: [(String, String, String, String, Bool)] = [
      ("Hier essen oder zum Mitnehmen?", "喺度食定係拎走呀？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "堂食定外賣呀？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "坐低食定拎返屋企食？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "在店內用餐還是外帶？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "外賣定係堂食？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "喺度食定係？", "de", "yue", false),
      ("Hier essen oder zum Mitnehmen?", "定係拎走呀？", "de", "yue", false),
      ("Hier essen oder zum Mitnehmen?", "食堂定外賣？", "de", "yue", false),
      ("Hier essen oder zum Mitnehmen?", "喺度食？拎走。", "de", "yue", false),
      ("Hier essen oder zum Mitnehmen?", "決定堂食外賣。", "de", "yue", false),
      ("Hier essen oder zum Mitnehmen?", "在這裡吃還是帶走？", "de", "yue", true),
      ("Zum Hieressen oder Mitnehmen?", "喺呢度食定係帶走？", "de", "yue", true),
      ("Vor Ort essen oder zum Mitnehmen?", "堂食還是外帶？", "de", "yue", true),
      ("For here or to go?", "喺度食定係拎走？", "en", "yue", true),
      ("For here or to go?", "喺度食？", "en", "yue", false),
      ("Eat in or take away?", "堂食或者外賣？", "en", "yue", true),
      ("Eat in or take away?", "拎走？", "en", "yue", false),
      ("堂食定外賣呀？", "Hier essen oder zum Mitnehmen?", "yue", "de", true),
      ("喺度食定係拎走呀？", "Zum Mitnehmen oder hier essen?", "yue", "de", true),
      ("喺度食定係拎走呀？", "Möchten Sie hier essen?", "yue", "de", false),
      ("堂食定外賣呀？", "Zum Mitnehmen?", "yue", "de", false),
      ("堂食定外賣呀？", "Hier oder zum Mitnehmen?", "yue", "de", true),
      ("喺度食定係拎走呀？", "For here or to go?", "yue", "en", true),
      ("喺度食定係拎走呀？", "Dine in or takeaway?", "yue", "en", true),
      ("喺度食定係拎走呀？", "Takeaway?", "yue", "en", false),
      ("Hier essen.", "喺度食。", "de", "yue", true),
      ("我想拎走。", "Ich möchte es mitnehmen.", "yue", "de", true),
      ("你想帶走本書定留低？", "Willst du das Buch mitnehmen oder hierlassen?", "yue", "de", true),
      ("For here or to go?", "Aquí o para llevar?", "en", "es", true),
      ("堂食定外賣呀？", "堂食定外賣呀？", "yue", "yue", true),
      ("For here or to go?", "喺度食定係拎走？", "de", "yue", true),
      ("Hier essen oder zum Mitnehmen?", "喺度食定係拎走？ Zum Mitnehmen", "de", "yue", false),
      ("Das Buch hierlassen oder mitnehmen?", "你想攞走本書定留低？", "de", "yue", true),
      ("Hier oder zum Mitnehmen?", "堂食定外賣呀？", "de", "yue", true),
      ("Hier oder zum Mitnehmen?", "外賣呀？", "de", "yue", false),
    ]
    for (index, row) in rows.enumerated() {
      precondition(FoodOrderingChoice.preserves(source: row.0, output: row.1, sourceLanguage: row.2, targetLanguage: row.3) == row.4,
                   "Food ordering case \(index) failed")
    }
    // Existing target quality entry point must reject a dropped choice too.
    precondition(!CantoneseTranslationQuality.usable("喺度食定係？", source: choice, enabled: true))
    precondition(!CantoneseTranslationQuality.usable("42", source: choice, enabled: true))
    precondition(CantoneseTranslationQuality.usable("42", source: "42", enabled: true))
    precondition(!CantoneseTranslationQuality.usable("拎走？", source: "For here or to go?", enabled: true, sourceLanguage: "en"))
    print("PASS Cantonese output, explicit alias parity and final Mandarin-script cases (no model inference)")
  }
}
