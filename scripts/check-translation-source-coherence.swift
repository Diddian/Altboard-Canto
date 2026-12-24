import Foundation

@main
struct TranslationSourceCoherenceRegression {
  static func main() throws {
    typealias Case = (String, Bool?, String?, String, Bool)
    let cases: [Case] = [
      ("扑街。做乜卵嘢呀？", nil, "zh-Hans", "仆街。做乜撚嘢呀？", true),
      ("你痴線？", nil, nil, "你痴線？", true),
      ("佢癡撚咗邊條線呀？", nil, "zh-Hant", "佢癡撚咗邊條線呀？", true),
      ("魚卵同蛋", true, nil, "魚卵同蛋", true),
      ("扑街。卵细胞。", false, "zh-Hans", "扑街。卵细胞。", false),
      ("请问青岛在哪里？", nil, "zh-Hans", "请问青岛在哪里？", false),
      ("Wie komme ich nach Berlin?", nil, "de", "Wie komme ich nach Berlin?", false),
      ("Meet me at 3:30 p.m.", nil, "en", "Meet me at 3:30 p.m.", false),
      ("これは撲街。", nil, "ja", "これは撲街。", false),
      ("電話線接去了哪裡？", nil, "zh-Hant", "電話線接去了哪裡？", false),
      ("撲街道書店喺左邊。", true, nil, "撲街道書店喺左邊。", true),
      ("電話線黐咗邊條線呀？", nil, "zh-Hant", "電話線黐咗邊條線呀？", true)
    ]
    for (input, known, detected, expected, cantonese) in cases {
      let actual = CantoneseOutput.translationSource(
        input, knownCantonese: known, detectedLanguage: detected
      )
      precondition(actual.text == expected && actual.isCantonese == cantonese, input)
    }
    precondition(CantoneseGermanMeaning.avoidsLiteralCalque(
      source: cases[11].0, output: "An welcher Leitung klebt das Telefonkabel?", enabled: true
    ))
    let raw = "扑街。做乜卵嘢呀？"
    for preferences in [["zh-Hans", "yue"], ["yue", "zh-Hant"], ["en", "zh-Hans", "yue"]] {
      let mic = CantoneseOutput.sourceForDictation(raw, preferredLanguages: preferences, target: .german)
      precondition(mic.text == raw && mic.knownCantonese == nil)
      let translatedSource = CantoneseOutput.translationSource(
        mic.text, knownCantonese: mic.knownCantonese, detectedLanguage: mic.languageHint
      )
      precondition(translatedSource.isCantonese && mic.previewText == "仆街。做乜撚嘢呀？")
      precondition(translatedSource.text == cases[0].3)
    }
    let rawMandarin = "请问青岛在哪里？"
    let mixed = CantoneseOutput.sourceForDictation(
      rawMandarin, preferredLanguages: ["yue", "zh-Hans"], target: .german
    )
    precondition(mixed.text == rawMandarin && mixed.knownCantonese == nil && mixed.previewText == rawMandarin)
    let nativeMandarin = CantoneseOutput.sourceForDictation(
      rawMandarin, preferredLanguages: ["zh-Hans"], target: .german
    )
    precondition(nativeMandarin.languageHint == "zh-Hans" && nativeMandarin.previewText == rawMandarin)
    let japanese = "これは撲街。"
    let mixedJapanese = CantoneseOutput.sourceForDictation(
      japanese, preferredLanguages: ["yue", "ja"], target: .german
    )
    precondition(mixedJapanese.knownCantonese == nil && mixedJapanese.previewText == japanese)
    let onlyYueHan = CantoneseOutput.sourceForDictation(
      raw, preferredLanguages: ["de", "yue"], target: .german
    )
    precondition(onlyYueHan.knownCantonese == true && onlyYueHan.text == raw)
    for preference in ["zh-Hant", "zh-Hans", "yue"] {
      let original = CantoneseOutput.sourceForDictation(
        rawMandarin, preferredLanguages: ["en", preference], target: .original
      )
      let established = CantoneseOutput.sourceText(rawMandarin, preferredLanguages: ["en", preference])
      precondition(original.text == established.text && original.previewText == established.text)
      precondition(original.knownCantonese == established.isCantonese)
    }
    let idiom = "大佬，你痴撚線啊？"
    let idiomMic = CantoneseOutput.sourceForDictation(
      idiom, preferredLanguages: ["zh-Hans", "yue"], target: .german
    )
    let idiomSource = CantoneseOutput.translationSource(
      idiomMic.text, knownCantonese: idiomMic.knownCantonese, detectedLanguage: idiomMic.languageHint
    )
    precondition(idiomSource.isCantonese)
    precondition(!CantoneseGermanMeaning.preservesKinship(
      source: idiomSource.text, output: "Opa, bist du verrückt?", enabled: idiomSource.isCantonese
    ))
    let historySource = CantoneseOutput.sourceForDictationTranslation(raw, preferredLanguages: ["zh-Hans", "yue"])
    precondition(historySource.previewText == "仆街。做乜撚嘢呀？")

    var picker = VoiceOutputConfiguration(cleanupEnabled: false, target: .german,
      register: .faithful, customLanguage: "")
    let acceptedLanguage = PreferredVoiceLanguages.acceptedTranslationCode(
      for: picker, receivedModelOutput: true
    )
    picker = .init(cleanupEnabled: true, target: .original, register: .faithful, customLanguage: "")
    precondition(PreferredVoiceLanguages.acceptedTranslationCode(
      for: picker, receivedModelOutput: true
    ) == nil)
    precondition(acceptedLanguage == "de")
    func row(source: String, corrected: String, languages: [String], output: String?) -> HistoryRecord {
      HistoryRecord(id: UUID(), date: Date(), duration: 0, transcription: source,
        audioFileName: "", originalASR: source, userCorrection: corrected,
        recognitionLanguages: languages, outputLanguageCode: output)
    }
    let speech = row(source: "我聽日會到", corrected: "我聽日會嚟", languages: ["yue"], output: nil)
    let speechTranslation = row(source: "我聽日會到", corrected: "我聽日會嚟",
      languages: ["yue"], output: acceptedLanguage)
    precondition(speechTranslation.isTranslation && !speech.isTranslation)
    precondition(SpeechCorrectionLearning.recurringPairs(in: [speech], minimumCount: 1).count == 1)
    precondition(SpeechCorrectionLearning.recurringPairs(in: [speechTranslation], minimumCount: 1).isEmpty)
    let oldOriginal = row(source: "Ich habe Karten", corrected: "Ich habe Katzen", languages: ["de"], output: "")
    let translationEdit = row(source: "Ich habe Karten", corrected: "Ich habe Katzen",
      languages: ["de"], output: acceptedLanguage)
    precondition(!oldOriginal.isTranslation && translationEdit.isTranslation)
    precondition(LatinSpeechCorrectionLearning.recurringRules(in: [oldOriginal], minimumCount: 1).count == 1)
    precondition(LatinSpeechCorrectionLearning.recurringRules(in: [translationEdit], minimumCount: 1).isEmpty)
    let reread = try JSONDecoder().decode(HistoryRecord.self, from: JSONEncoder().encode(speechTranslation))
    precondition(reread.originalASR == speechTranslation.originalASR && reread.outputLanguageCode == "de")
    precondition(reread.withCorrection("edited").isTranslation)
    typealias H = HostVoiceLanguageSelection
    let liveChoices = H.choices(allowsOriginal: true)
    let meetingChoices = H.choices(allowsOriginal: false)
    precondition(liveChoices.map(\.languageCode) == ["", "yue", "en", "de", "zh-hant", "zh-hans"])
    precondition(meetingChoices.map(\.languageCode) == ["yue", "en", "de", "zh-hant", "zh-hans"])
    let traditional = H.choice(selection: "zh-hant", otherCode: "ja")
    let simplified = H.choice(selection: "zh-hans", otherCode: "ja")
    precondition(traditional.target == .traditionalChinese && simplified.target == .custom)
    precondition(traditional.languageCode == "zh-hant" && simplified.languageCode == "zh-hans")
    precondition(SpeechLanguageNames.name(for: traditional.languageCode) == "中文（繁體）")
    precondition(SpeechLanguageNames.name(for: simplified.languageCode) == "中文（簡體）")
    let visitor = H.choice(selection: H.other, otherCode: "de-DE")
    let me = H.choice(selection: H.other, otherCode: "ja")
    precondition(visitor.languageCode == "de-de" && me.languageCode == "ja")
    precondition(H.choice(selection: H.other, otherCode: "").target == .custom)
    precondition(H.restore(savedCode: "zh", allowsOriginal: false) == H.Restoration(selection: "zh-hant", otherCode: nil))
    precondition(H.restore(savedCode: "zh-cn", allowsOriginal: false) == H.Restoration(selection: "zh-hans", otherCode: nil))
    precondition(H.restore(savedCode: "ja", allowsOriginal: false) == H.Restoration(selection: H.other, otherCode: "ja"))
    precondition(H.restore(savedCode: "ja", allowsOriginal: false, preferredLanguages: ["ja"]) ==
      H.Restoration(selection: "ja", otherCode: nil))
    precondition(H.choices(allowsOriginal: false, preferredLanguages: ["ja", "de"]).map(\.languageCode)
      == ["ja", "de", "yue", "en", "zh-hant", "zh-hans"])
    precondition(H.choices(allowsOriginal: false, preferredLanguages: [], saved: "ko").last?.languageCode == "ko")
    precondition(H.choice(selection: H.other, otherCode: "invalid long value").label == "→")
    precondition(H.restore(savedCode: "mixed", allowsOriginal: false) == nil)
    precondition(H.restore(savedCode: "", allowsOriginal: false) == nil)
    print("PASS translation source routing, accepted History metadata, and speech-learning separation.")
  }
}
