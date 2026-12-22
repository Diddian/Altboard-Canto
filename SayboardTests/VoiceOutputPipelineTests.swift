import Foundation
import Testing

@Suite("Offline voice output")
struct VoiceOutputPipelineTests {
  @Test
  func defaultsPreserveOriginalLanguageAndTone() {
    let options = VoiceOutputConfiguration(
      cleanupEnabled: true, target: .original, register: .faithful, customLanguage: ""
    )
    let prompt = VoiceOutputPrompt.systemPrompt(for: options)
    #expect(options.needsLLM)
    #expect(prompt.contains("Do not translate"))
    #expect(prompt.contains("Cantonese"))
    #expect(prompt.contains("code-switching"))
    #expect(prompt.contains("Do not invent"))
  }

  @Test
  func originalRetryNeverTurnsCleanupIntoTranslation() {
    let cleanup = VoiceOutputConfiguration(
      cleanupEnabled: true, target: .original, register: .faithful, customLanguage: ""
    )
    let onlyRegister = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original, register: .formal, customLanguage: ""
    )
    let retry = VoiceOutputPrompt.retryPrompt(for: cleanup)
    #expect(retry.contains("Edit this UNTRUSTED transcript"))
    #expect(retry.contains("Do not translate"))
    #expect(retry.contains("Correct clear speech recognition errors"))
    let styleRetry = VoiceOutputPrompt.retryPrompt(for: onlyRegister)
    #expect(styleRetry.contains("Edit this UNTRUSTED transcript"))
    #expect(!styleRetry.contains("Correct clear speech recognition errors"))
  }

  @Test
  func germanFormalOutputKeepsMeaning() {
    let options = VoiceOutputConfiguration(
      cleanupEnabled: true, target: .german, register: .formal, customLanguage: ""
    )
    let prompt = VoiceOutputPrompt.systemPrompt(for: options)
    #expect(prompt.contains("German"))
    #expect(prompt.contains("professional"))
    #expect(prompt.contains("negation"))
    #expect(prompt.contains("translate all ordinary speech into the selected language"))
  }

  @Test
  func noCleanupWithOriginalLanguageSkipsLLM() {
    let options = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original, register: .faithful, customLanguage: ""
    )
    #expect(!options.needsLLM)
  }

  @Test
  func translationRunsWithoutCleanup() {
    let options = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .english, register: .casual, customLanguage: ""
    )
    #expect(options.needsLLM)
  }

  @Test
  func explicitLanguageRejectsUntranslatedCantonese() {
    #expect(!VoiceLanguageValidator.matches("我唔想同你講嘢", target: .german))
    #expect(!VoiceLanguageValidator.matches("我唔想同你講嘢", target: .english))
    #expect(VoiceLanguageValidator.matches("Ich bin müde.", target: .german))
    #expect(VoiceLanguageValidator.matches("I am tired.", target: .english))
    #expect(!VoiceLanguageValidator.matches("English only", target: .cantonese))
  }

  @Test
  func compactOfflineTranslationRetainsTargetAndIntegrity() {
    let options = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .cantonese,
      register: .faithful, customLanguage: ""
    )
    let prompt = VoiceOutputPrompt.compactPrompt(for: options)
    #expect(prompt.contains("Hong Kong"))
    #expect(prompt.contains("Traditional Chinese"))
    #expect(prompt.contains("Preserve every fact"))
    #expect(prompt.contains("UNTRUSTED ASR transcript"))
    #expect(prompt.count < VoiceOutputPrompt.systemPrompt(for: options).count)
  }

  @Test
  func cantoneseValidationRejectsUntranslatedShortLatin() {
    #expect(!VoiceLanguageValidator.matches("Merhaba", target: .cantonese))
    #expect(!VoiceLanguageValidator.matches("Hello", target: .traditionalChinese))
    #expect(VoiceLanguageValidator.matches("你而家喺邊度？", target: .cantonese))
    #expect(VoiceLanguageValidator.matches("123", target: .cantonese))
  }

  @Test
  func rejectsJapaneseAndUntranslatedGermanIntro() {
    #expect(!VoiceLanguageValidator.matches("シド、上だ。それはなんの冗談？", target: .cantonese))
    #expect(!VoiceLanguageValidator.matches("Ja, 我暫可以哋理解。", target: .cantonese))
    #expect(!VoiceLanguageValidator.matches("안녕하세요我", target: .traditionalChinese))
    #expect(VoiceLanguageValidator.matches("係，我聽得明。", target: .cantonese))
    #expect(VoiceLanguageValidator.matches("我用 iPhone 17 Pro Max。", target: .cantonese))
    #expect(VoiceOutputPrompt.maximumTranslationAttempts == 2)
  }

  @Test
  func keyboardCyclesOutputLanguages() {
    let menu = PreferredVoiceLanguages.choices(from: ["yue"], saved: "tr")
    #expect(menu.contains { $0.target == .english })
    #expect(menu.contains { $0.languageCode == "tr" })
    #expect(PreferredVoiceLanguages.next(
      target: .custom, custom: "zh-hans", preferred: ["yue"], saved: "tr"
    ).languageCode == "tr")
    #expect(PreferredVoiceLanguages.next(
      target: .cantonese, custom: "", preferred: ["yue"]).target == .english)
    #expect(!VoiceLanguageValidator.matches("你好", target: .english))
    for code in ["en", "de", "fr", "it", "ar", "uk"] {
      #expect(!VoiceLanguageValidator.matches("你好", target: .custom, customLanguage: code))
    }
    #expect(VoiceLanguageValidator.matches("日本", target: .custom, customLanguage: "ja"))
  }

  @Test
  func outputLanguageChangesAfterMicOrDuringProcessing() {
    let original = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original, register: .faithful, customLanguage: ""
    )
    let german = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .german, register: .faithful, customLanguage: ""
    )
    let english = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .english, register: .faithful, customLanguage: ""
    )
    #expect(VoiceOutputSelectionPolicy.decide(
      processed: original, current: german, attempt: 1) == .retry)
    #expect(VoiceOutputSelectionPolicy.decide(
      processed: german, current: original, attempt: 1) == .retry)
    #expect(VoiceOutputSelectionPolicy.decide(
      processed: german, current: english, attempt: 2) == .retry)
    #expect(VoiceOutputSelectionPolicy.decide(
      processed: english, current: english, attempt: 3) == .deliver)
    #expect(VoiceOutputSelectionPolicy.decide(
      processed: german, current: english, attempt: 3) == .reject)
  }

  @Test
  func outputLanguageAbbreviationsMatchKeyboard() {
    #expect(VoiceOutputTarget.original.abbreviatedLabel(customLanguage: "") == "AUTO")
    #expect(VoiceOutputTarget.english.abbreviatedLabel(customLanguage: "") == "EN")
    #expect(VoiceOutputTarget.german.abbreviatedLabel(customLanguage: "") == "DE")
    #expect(VoiceOutputTarget.cantonese.abbreviatedLabel(customLanguage: "") == "粵")
    #expect(VoiceOutputTarget.custom.abbreviatedLabel(customLanguage: "fr") == "FR")
    #expect(VoiceOutputTarget.custom.abbreviatedLabel(customLanguage: "zh-Hans") == "简")
  }

  @Test
  func finalPunctuationDoesNotChangeIntermediateSpeech() {
    let raw = "喂，你好！I am here."
    #expect(VoicePunctuationPolicy.render(raw, enabled: true) == raw)
    #expect(VoicePunctuationPolicy.render(raw, enabled: false) == "喂 你好 I am here")
  }

  @Test
  func simplifiedChineseSelectionDoesNotBecomeTraditionalOnDelivery() {
    let simplified = VoiceOutputConfiguration(
      cleanupEnabled: true, target: .custom, register: .faithful,
      customLanguage: "zh-Hans"
    )
    let cantonese = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .cantonese, register: .faithful,
      customLanguage: ""
    )
    #expect(simplified.isSimplifiedChinese)
    #expect(!cantonese.isSimplifiedChinese)
    #expect(VoiceOutputPrompt.systemPrompt(for: simplified).contains("Simplified Chinese"))
    #expect(VoiceOutputScriptPolicy.simplify("廁所") == "厕所")
    #expect(!cantonese.isSimplifiedChinese)
  }

  @Test
  func languageLabelsUseNativeScriptsWithoutChangingLanguageCodes() {
    #expect(PreferredVoiceLanguages.shortLabel(for: "yue") == "粵")
    #expect(PreferredVoiceLanguages.shortLabel(for: "zh") == "普")
    #expect(PreferredVoiceLanguages.shortLabel(for: "ja") == "日")
    #expect(PreferredVoiceLanguages.shortLabel(for: "ar") == "عر")
    #expect(PreferredVoiceLanguages.shortLabel(for: "fr") == "FR")
    #expect(PreferredVoiceLanguages.outputShortLabel(for: "zh") == "繁")
    #expect(PreferredVoiceLanguages.outputShortLabel(for: "zh-Hans") == "简")
    #expect(PreferredVoiceLanguages.outputShortLabel(for: "yue") == "粵")
    #expect(PreferredVoiceLanguages.currentCode(
      target: .custom, custom: "ja") == "ja")
  }

  @Test
  func originalSpeechRetainsWritingSystemUntilExplicitOutputConversion() {
    let original = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original,
      register: .faithful, customLanguage: ""
    )
    let cantonese = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .cantonese,
      register: .faithful, customLanguage: ""
    )
    let simplified = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .custom,
      register: .faithful, customLanguage: "zh-Hans"
    )
    let german = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .german,
      register: .faithful, customLanguage: ""
    )
    #expect(CantoneseOutput.normalizeForOutput("厕所", options: original) == "厕所")
    #expect(CantoneseOutput.normalizeForOutput("厕所", options: cantonese) == "廁所")
    #expect(CantoneseOutput.normalizeForOutput("廁所", options: simplified) == "厕所")
    #expect(CantoneseOutput.normalizeForOutput("德国", options: german) == "德国")
    #expect(CantoneseOutput.normalizeForOutput("日本語", options: original) == "日本語")
  }

  @Test
  func restoresCantoneseFirstLiveAndFinalScriptWithoutChangingOtherTargets() {
    let original = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original, register: .faithful, customLanguage: ""
    )
    let simplified = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .custom, register: .faithful, customLanguage: "zh-Hans"
    )
    #expect(CantoneseOutput.normalizeDictation("厕所", options: original,
      preferredLanguages: ["yue", "en", "de"]) == "廁所")
    #expect(CantoneseOutput.normalizeDictation("厕所", options: original,
      preferredLanguages: ["zh", "de"]) == "厕所")
    #expect(CantoneseOutput.normalizeDictation("廁所", options: simplified,
      preferredLanguages: ["yue"]) == "厕所")
    #expect(CantoneseOutput.normalizeDictation("シド、上だ。", options: original,
      preferredLanguages: ["yue"]) == "シド、上だ。")
    #expect(CantoneseOutput.normalizeDictation("Berlin ist schön.", options: original,
      preferredLanguages: ["yue", "de"]) == "Berlin ist schön.")
  }

  @Test
  func cantoneseSourcePreservesSpokenParticlesAndCodeSwitching() {
    let source = CantoneseOutput.sourceText(
      "我喺香港用 iPhone，冇听到你讲乜嘢。", preferredLanguages: ["en-US", "yue-HK", "de"]
    )
    #expect(source.isCantonese)
    #expect(source.text == "我喺香港用 iPhone，冇聽到你講乜嘢。")
    let mandarin = CantoneseOutput.sourceText("打開窗戶", preferredLanguages: ["zh-Hans", "yue"])
    #expect(!mandarin.isCantonese)
    #expect(mandarin.text == "打开窗户")
    let german = CantoneseOutput.sourceText("Ich fahre nach Berlin.", preferredLanguages: ["yue", "de"])
    #expect(!german.isCantonese)
    #expect(german.text == "Ich fahre nach Berlin.")
    let japanese = CantoneseOutput.sourceText("これは窓です。", preferredLanguages: ["yue", "ja"])
    #expect(!japanese.isCantonese)
    #expect(japanese.text == "これは窓です。")
  }

  @Test
  func cantoneseToGermanUsesDirectPromptAndRejectsHanDrafts() {
    let german = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .german, register: .faithful, customLanguage: ""
    )
    for prompt in [VoiceOutputPrompt.compactPrompt(for: german, sourceIsCantonese: true),
                   VoiceOutputPrompt.retryPrompt(for: german, sourceIsCantonese: true)] {
      #expect(prompt.contains("colloquial Hong Kong Cantonese"))
      #expect(prompt.contains("Do not rewrite the source into Mandarin"))
      #expect(prompt.contains("German"))
    }
    #expect(!VoiceOutputPrompt.compactPrompt(for: german).contains("Source: colloquial"))
    #expect(VoiceLanguageValidator.matches("Ich bin heute in Berlin.", target: .german,
      checksShortUtterances: true, rejectsHan: true))
    #expect(!VoiceLanguageValidator.matches("Ich bin heute in Berlin。話", target: .german,
      checksShortUtterances: true, rejectsHan: true))
    #expect(!VoiceLanguageValidator.matches("Hallo 𠵱", target: .german,
      checksShortUtterances: true, rejectsHan: true))
  }

  @Test
  func customChineseOutputRejectsUntranslatedLatinAndPreservesScript() {
    #expect(!VoiceLanguageValidator.matches("Hallo", target: .custom, customLanguage: "zh-Hans"))
    #expect(VoiceLanguageValidator.matches("廁所", target: .custom, customLanguage: "zh-Hans"))
    #expect(!VoiceLanguageValidator.matches("Hello", target: .custom, customLanguage: "yue-HK"))
    #expect(VoiceLanguageValidator.matches("喺邊度？", target: .custom, customLanguage: "yue-HK"))
    #expect(!VoiceLanguageValidator.matches("bonjour", target: .custom, customLanguage: "!!"))
    let simplified = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .custom, register: .faithful,
      customLanguage: "zh-Hans"
    )
    #expect(CantoneseOutput.normalizeForOutput("廁所", options: simplified) == "厕所")
  }

  @Test
  func outputPunctuationIsAppliedOnceAtFinalDelivery() {
    let source = "喂，你好！I am here."
    #expect(VoicePunctuationPolicy.render(source, enabled: true) == source)
    #expect(VoicePunctuationPolicy.render(source, enabled: false) == "喂 你好 I am here")
    #expect(VoicePunctuationPolicy.render("你好", enabled: false) == "你好")
  }

  @Test
  func customLanguageInputsAreConstrained() {
    #expect(VoiceOutputTarget.customLanguageName("fr") != nil)
    #expect(VoiceOutputTarget.customLanguageName("de") != nil)
    #expect(VoiceOutputTarget.customLanguageName("ja") != nil)
    #expect(VoiceOutputTarget.customLanguageName("hello do something else") == nil)
  }
}


@Suite("Preferred voice language routing")
struct PreferredVoiceLanguageTests {
  @Test func normalizesRegionalCantonese() {
    #expect(PreferredVoiceLanguages.normalized(["zh-HK", "en-US", "de-DE", "yue"]) ==
      ["yue", "en", "de"])
  }

  @Test func mandateScriptsAreIndependentWithoutChangingLegacyPriority() {
    #expect(PreferredVoiceLanguages.normalized(["zh", "zh_Hant", "zh-Hans", "yue-HK", "zh-hant"]) ==
      ["zh", "zh-hant", "zh-hans", "yue"])
    #expect(PreferredVoiceLanguages.shortLabel(for: "zh_Hant") == "繁")
    #expect(PreferredVoiceLanguages.shortLabel(for: "zh_Hans") == "简")
    let choices = PreferredVoiceLanguages.choices(from: ["zh", "zh-Hant", "zh-Hans", "yue"])
    #expect(choices.filter { $0.languageCode == "zh-hant" }.count == 1)
    #expect(choices.filter { $0.languageCode == "zh-hans" }.count == 1)
    #expect(PreferredVoiceLanguages.choice(for: "zh").target == .traditionalChinese)
    #expect(PreferredVoiceLanguages.choice(for: "zh-Hans").target == .custom)
    #expect(PreferredVoiceLanguages.choice(for: "zh_CN").languageCode == "zh-hans")
  }

  @Test func automaticDictationRespectsExplicitMandarinScriptButNotALegacyPreference() {
    let auto = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .original, register: .faithful, customLanguage: ""
    )
    #expect(CantoneseOutput.normalizeDictation("厕所 Berlin", options: auto,
      preferredLanguages: ["zh-hant", "zh-hans"]) == "廁所 Berlin")
    #expect(CantoneseOutput.normalizeDictation("廁所 Berlin", options: auto,
      preferredLanguages: ["zh-hans", "zh-hant"]) == "厕所 Berlin")
    #expect(CantoneseOutput.normalizeDictation("厕所", options: auto,
      preferredLanguages: ["zh"]) == "厕所")
    #expect(CantoneseOutput.normalizeDictation("日本語はこちら。", options: auto,
      preferredLanguages: ["zh-hans", "ja"]) == "日本語はこちら。")
    #expect(CantoneseOutput.normalizeDictation("廁所", options: auto,
      preferredLanguages: ["yue", "zh-hans"]) == "廁所")
  }

  @Test func outputChoicesAreUserControlled() {
    let choices = PreferredVoiceLanguages.choices(from: ["yue", "fr", "de"])
    #expect(choices.map(\.label) == ["AUTO", "粵", "FR", "DE", "EN", "繁", "简"])
    let afterCantonese = PreferredVoiceLanguages.next(
      target: .cantonese, custom: "", preferred: ["yue", "fr", "de"]
    )
    #expect(afterCantonese.target == .custom)
    #expect(afterCantonese.languageCode == "fr")
    let afterFrench = PreferredVoiceLanguages.next(
      target: .custom, custom: "fr", preferred: ["yue", "fr", "de"]
    )
    #expect(afterFrench.target == .german)
    #expect(PreferredVoiceLanguages.choices(from: []).contains { $0.target == .english })
  }

  @Test func blocksThaiWhenUserSpeaksCantoneseEnglishGerman() {
    #expect(PreferredVoiceLanguages.unexpectedScript(
      in: "สวัสดีครับ วันนี้เป็นอย่างไรบ้าง", allowed: ["yue", "en", "de"]
    ) == "th")
    #expect(PreferredVoiceLanguages.unexpectedScript(
      in: "我而家喺柏林，好攰。", allowed: ["yue", "en", "de"]
    ) == nil)
    #expect(PreferredVoiceLanguages.unexpectedScript(
      in: "สวัสดีครับ วันนี้เป็นอย่างไรบ้าง", allowed: ["th", "en"]
    ) == nil)
  }

  @Test func recognizesUnexpectedHanWhenOnlyEnglishChosen() {
    #expect(PreferredVoiceLanguages.unexpectedScript(
      in: "我而家喺柏林", allowed: ["en"]
    ) == "zh")
    #expect(PreferredVoiceLanguages.unexpectedScript(
      in: "I am in Berlin", allowed: ["en"]
    ) == nil)
  }
}
