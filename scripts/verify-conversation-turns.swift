import Foundation

@main
struct VerifyConversationTurns {
  static func main() throws {
    precondition(ConversationTurnPolicy.sourceLanguage(
      for: "你聽日會唔會得閒？", detected: "zh-Hans"
    ) == "yue")
    precondition(ConversationTurnPolicy.sourceLanguage(
      for: "Hast du morgen Zeit?", detected: "de"
    ) == "de")
    let german = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .german, register: .faithful, customLanguage: ""
    )
    let cantonese = ConversationTranslationContext(sourceLanguage: "yue")
    let englishOutput = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .english, register: .faithful, customLanguage: ""
    )

    precondition(!cantonese.preservesRelativeDay(
      source: "我聽日見你。", output: "Wir sehen uns morgen oder gestern.", options: german
    ))
    precondition(!cantonese.preservesRelativeDay(
      source: "我聽日見你。", output: "I'll see you tomorrow or yesterday.", options: englishOutput
    ))
    precondition(cantonese.preservesRelativeDay(
      source: "我今日朝早會返嚟。", output: "Heute am frühen Morgen komme ich zurück.", options: german
    ))
    precondition(!cantonese.preservesRelativeDay(
      source: "聽日返嚟。", output: "Am frühen Morgen heute komme ich zurück.", options: german
    ))
    precondition(cantonese.preservesRelativeDay(
      source: "聽日返嚟。", output: "Morgen komme ich zurück.", options: german
    ))
    precondition(cantonese.preservesRelativeDay(
      source: "後日朝早見。", output: "Wir sehen uns übermorgen Morgen.", options: german
    ))
    let english = ConversationTranslationContext(sourceLanguage: "en")
    for retry in [false, true] {
      let prompt = cantonese.prompt(for: german, retry: retry)
      precondition(prompt.contains("German") && prompt.contains("likely source language"))
      precondition(prompt.contains("yes/no") && prompt.contains("uncertainty"))
      precondition(prompt.contains("Check the meaning against the source") == retry)
    }
    let retranslation = ConversationTranslationContext(sourceLanguage: "yue", isRetranslation: true)
    precondition(retranslation.prompt(for: german, retry: false).contains("Check the meaning against the source"))
    precondition(!cantonese.preservesRelativeDay(
      source: "唔知你聽日會唔會得閒呢？", output: "Wann ist dir heute Zeit?", options: german
    ))
    precondition(cantonese.preservesRelativeDay(
      source: "我後日先交份合約。", output: "Ich reiche den Vertrag erst übermorgen ein.", options: german
    ))
    precondition(!cantonese.preservesRelativeDay(
      source: "我聽日先返嚟。", output: "Ich komme heute Morgen zurück.", options: german
    ))
    precondition(cantonese.preservesRelativeDay(
      source: "今日唔得，聽日得。", output: "Morgen geht es, heute nicht.", options: german
    ))
    precondition(!english.preservesRelativeDay(
      source: "Can we talk the day after tomorrow?", output: "Können wir morgen reden?", options: german
    ))
    precondition(english.preservesRelativeDay(
      source: "Can we talk tomorrow?", output: "Können wir am folgenden Tag reden?", options: german
    ))
    precondition(VoiceLanguageValidator.matches(
      "Ich weiß nicht, ob du morgen Zeit hast.", target: .german, checksShortUtterances: true
    ))
    precondition(ConversationTurnPolicy.maximumCaptureSeconds == 25)
    precondition(ConversationTurnPolicy.maximumRecoverySeconds == 35)
    precondition(ConversationTurnPolicy.recoverySampleRate == 16_000)
    precondition(ConversationTurnPolicy.maximumRecoverySamples == 560_000)
    for sampleRate in [16_000.0, 44_100.0, 48_000.0] {
      for seconds in [25.0, 26.0, 35.0] {
        precondition(ConversationTurnPolicy.canRecoverAudio(
          frameCount: Int64(seconds * sampleRate), sampleRate: sampleRate
        ))
        precondition(ConversationTurnPolicy.canAppendRecoverySamples(
          Int(seconds * 16_000), to: 0
        ))
      }
      precondition(!ConversationTurnPolicy.canRecoverAudio(
        frameCount: Int64(35 * sampleRate) + 1, sampleRate: sampleRate
      ))
    }
    for sampleRate in [0, -16_000, Double.nan, Double.infinity, -Double.infinity] {
      precondition(!ConversationTurnPolicy.canRecoverAudio(frameCount: 1, sampleRate: sampleRate))
    }
    precondition(!ConversationTurnPolicy.canRecoverAudio(frameCount: -1, sampleRate: 16_000))
    precondition(!ConversationTurnPolicy.canRecoverAudio(
      frameCount: Int64.max, sampleRate: Double.leastNonzeroMagnitude
    ))
    precondition(ConversationTurnPolicy.canAppendRecoverySamples(1, to: 559_999))
    precondition(ConversationTurnPolicy.canAppendRecoverySamples(1, to: 416_000))
    precondition(ConversationTurnPolicy.canAppendRecoverySamples(160_000, to: 400_000))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(1, to: 560_000))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(160_001, to: 400_000))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(560_001, to: 0))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(Int.max, to: 1))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(-1, to: 0))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(0, to: -1))
    precondition(!ConversationTurnPolicy.canAppendRecoverySamples(0, to: 560_001))

    let good = "110E8400-E29B-41D4-A716-446655440000.caf"
    precondition(ConversationTurnPolicy.validAudioFileName(good))
    for invalid in ["../file.caf", "/private/file.caf", "test.caf",
                    "110E8400-E29B-41D4-A716-446655440000.txt"] {
      precondition(!ConversationTurnPolicy.validAudioFileName(invalid))
    }
    for code in ["tr", "ja", "ar", "yue", "en", "de"] {
      precondition(ConversationTurnPolicy.validOutput(target: .custom, custom: code))
    }
    precondition(!ConversationTurnPolicy.validOutput(target: .custom, custom: ""))
    let old = ConversationTurn(
      id: UUID(), speaker: .other, audioFileName: good,
      duration: 3.5, targetCode: "yue",
      sourceText: "Merhaba, nasılsın?", translatedText: "你好，你點呀？",
      detectedLanguageCode: "tr", status: .translated
    )
    let encoded = try JSONEncoder().encode([old])
    let decoded = try JSONDecoder().decode([ConversationTurn].self, from: encoded)
    precondition(decoded.count == 1 && decoded[0].sourceText == old.sourceText)
    precondition(decoded[0].translatedText == old.translatedText)
    precondition(!decoded[0].needsRetry)
    typealias P = ConversationTurnPolicy
    let receiver = P.presentationLanguage(turn: old, receiver: true, showingLiveSource: false, liveLanguage: nil)
    precondition(receiver == P.PresentationLanguage(code: "yue", isTranslation: true))
    let source = P.presentationLanguage(turn: old, receiver: false, showingLiveSource: false, liveLanguage: nil)
    precondition(source == P.PresentationLanguage(code: "tr", isTranslation: false))
    // While live source is visible, the previous saved translation must not
    // be labeled as the fresh utterance (even on the receiving panel).
    let live = P.presentationLanguage(turn: old, receiver: true, showingLiveSource: true, liveLanguage: "en")
    precondition(live == P.PresentationLanguage(code: "en", isTranslation: false))
    precondition(P.presentationLanguage(turn: old, receiver: true, showingLiveSource: true, liveLanguage: nil) == nil)
    var failed = old
    failed.translatedText = nil
    failed.status = .translationFailed
    precondition(P.presentationLanguage(turn: failed, receiver: true, showingLiveSource: false, liveLanguage: nil) == nil)
    precondition(P.presentationLanguage(turn: failed, receiver: false, showingLiveSource: false, liveLanguage: nil) == source)
    var empty = old
    empty.sourceText = ""
    empty.translatedText = nil
    precondition(P.presentationLanguage(turn: empty, receiver: false, showingLiveSource: false, liveLanguage: nil) == nil)
    precondition(P.presentationLanguage(turn: nil, receiver: false, showingLiveSource: false, liveLanguage: nil) == nil)
    // File-save failures do not erase the in-memory speech buffer.
    let captured = P.captureResolution(savedDuration: 2, writeFailed: false, sampleCount: 32000)
    precondition(captured.savedDuration == 2 && !captured.audioIncomplete && captured.canRecognize)
    let partial = P.captureResolution(savedDuration: 1, writeFailed: true, sampleCount: 32000)
    precondition(partial.savedDuration == 1 && partial.audioIncomplete && partial.canRecognize)
    let missing = P.captureResolution(savedDuration: nil, writeFailed: true, sampleCount: 8000)
    precondition(missing.savedDuration == 0 && missing.audioIncomplete && missing.canRecognize)
    let noBuffer = P.captureResolution(savedDuration: 1, writeFailed: false, sampleCount: 0)
    precondition(!noBuffer.audioIncomplete && !noBuffer.canRecognize)
    let noCapture = P.captureResolution(savedDuration: nil, writeFailed: true, sampleCount: 0)
    precondition(noCapture.audioIncomplete && !noCapture.canRecognize)
    for invalid in [Double.nan, Double.infinity, -1, 0] {
      let result = P.captureResolution(savedDuration: invalid, writeFailed: false, sampleCount: 1)
      precondition(result.savedDuration == 0 && result.audioIncomplete && result.canRecognize)
    }
    var interrupted = old
    interrupted.audioIncomplete = true
    interrupted.recordingInterrupted = true
    interrupted.transcriptionIncomplete = true
    let restored = try JSONDecoder().decode(ConversationTurn.self, from: JSONEncoder().encode(interrupted))
    precondition(restored == interrupted)
    // Existing manifests decode without the added optional metadata.
    let legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
    var legacyWithoutMetadata = legacy
    for key in ["audioIncomplete", "recordingInterrupted", "transcriptionIncomplete"] {
      legacyWithoutMetadata.removeValue(forKey: key)
    }
    let restoredLegacy = try JSONDecoder().decode(ConversationTurn.self,
      from: JSONSerialization.data(withJSONObject: legacyWithoutMetadata))
    precondition(restoredLegacy == old)
    var capturedSettings = old
    capturedSettings.outputConfiguration = VoiceOutputConfiguration(
      cleanupEnabled: false, target: .cantonese, register: .formal,
      customLanguage: "", punctuationEnabled: false
    )
    let restoredSettings = try JSONDecoder().decode(ConversationTurn.self,
      from: JSONEncoder().encode(capturedSettings))
    precondition(restoredSettings.outputConfiguration == capturedSettings.outputConfiguration)
    precondition(restoredSettings.outputConfiguration?.cleanupEnabled == false)
    precondition(restoredSettings.outputConfiguration?.punctuationEnabled == false)
    precondition(old.outputConfiguration == nil)
    print("Conversation turn policy and preservation: PASS")
  }
}

