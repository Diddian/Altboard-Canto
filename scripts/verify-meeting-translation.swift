import Foundation

@main
struct VerifyMeetingTranslationPolicy {
  static func main() {
    typealias P = MeetingTranslationPolicy
    precondition(P.chunks("").isEmpty)
    precondition(P.chunks("Hello").count == 1)
    precondition(P.chunks("Hello") == ["Hello"])
    let phrase = String(repeating: "Merhaba, arkadaşım nasılsın? ", count: 60)
      + String(repeating: "我今日真係好開心。", count: 25)
    let segments = P.chunks(phrase)
    precondition(segments.count > 5)
    precondition(segments.allSatisfy { !$0.isEmpty && $0.count <= P.maximumChunkCharacters })
    precondition(
      segments.joined().filter { !$0.isWhitespace }
        == phrase.filter { !$0.isWhitespace }
    )
    precondition(P.sourceFingerprint("Turkish") == P.sourceFingerprint("Turkish"))
    precondition(P.sourceFingerprint("Turkish") != P.sourceFingerprint("Cantonese"))
    precondition(!P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "b", savedConfigurationKey: "yue",
      processedChunks: 2, totalChunks: 5, savedTranslation: "A"
    ))
    precondition(!P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "en",
      processedChunks: 2, totalChunks: 5, savedTranslation: "A"
    ))
    precondition(!P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "yue",
      processedChunks: 6, totalChunks: 5, savedTranslation: "A"
    ))
    precondition(!P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "yue",
      processedChunks: 2, totalChunks: 5, savedTranslation: nil
    ))
    precondition(P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "yue",
      processedChunks: 2, totalChunks: 5, savedTranslation: "A"
    ))
    precondition(P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "yue",
      processedChunks: 0, totalChunks: 5, savedTranslation: nil
    ))
    precondition(!P.canResume(
      sourceFingerprint: "a", configurationKey: "yue",
      savedFingerprint: "a", savedConfigurationKey: "yue",
      processedChunks: 2, totalChunks: 5, savedTranslation: "  \n  "
    ))
    precondition(Array(P.pendingChunkIndices(totalChunks: 4, startingAt: 2)!) == [2, 3])
    precondition(P.pendingChunkIndices(totalChunks: 4, startingAt: 4)?.isEmpty == true)
    precondition(P.pendingChunkIndices(totalChunks: 4, startingAt: -1) == nil)
    precondition(P.pendingChunkIndices(totalChunks: 4, startingAt: 5) == nil)
    let source = ["A", "B", "C", "D"]
    var saved = ["translated A", "translated B"]
    var cursor = 2
    for index in P.pendingChunkIndices(totalChunks: source.count, startingAt: cursor)! {
      if index == 2 { break }
    }
    precondition(cursor == 2 && saved.count == 2)
    for index in P.pendingChunkIndices(totalChunks: source.count, startingAt: cursor)! {
      saved.append("translated " + source[index])
      cursor = index + 1
    }
    precondition(cursor == 4 && saved == ["translated A", "translated B", "translated C", "translated D"])
    precondition(P.combined(nil, next: "   粵語內容  ") == "粵語內容")
    precondition(P.combined("粵語內容", next: " 下一段 ") == "粵語內容\n下一段")
    let currentFingerprint = P.sourceFingerprint("Original meeting")
    let currentConfig = P.configurationKey(target: "cantonese", customLanguage: "", register: "faithful",
      cleanupEnabled: true, punctuationEnabled: true)
    let changedRegister = P.configurationKey(target: "cantonese", customLanguage: "", register: "formal",
      cleanupEnabled: true, punctuationEnabled: true)
    let changedPunctuation = P.configurationKey(target: "cantonese", customLanguage: "", register: "faithful",
      cleanupEnabled: true, punctuationEnabled: false)
    let changedCleanup = P.configurationKey(target: "cantonese", customLanguage: "", register: "faithful",
      cleanupEnabled: false, punctuationEnabled: true)
    let cases: [(String?, String?, String?, String?, Bool)] = [
      ("translated", "yue", currentFingerprint, currentConfig, true),
      ("translated", "yue", nil, nil, false),
      ("translated", "yue", P.sourceFingerprint("Updated meeting"), currentConfig, false),
      ("translated", "yue", currentFingerprint, changedRegister, false),
      ("translated", "yue", currentFingerprint, changedPunctuation, false),
      ("translated", "yue", currentFingerprint, changedCleanup, false),
      ("translated", "en", currentFingerprint, currentConfig, false),
      ("  ", "yue", currentFingerprint, currentConfig, false),
      (nil, "yue", currentFingerprint, currentConfig, false),
      ("translated", "mixed", currentFingerprint, currentConfig, false),
    ]
    for (saved, lang, fingerprint, configuration, expected) in cases {
      precondition(P.hasMatchingSavedOutput(saved, savedLanguage: lang, targetLanguage: "yue",
        savedFingerprint: fingerprint, sourceFingerprint: currentFingerprint,
        savedConfigurationKey: configuration, configurationKey: currentConfig) == expected)
    }
    precondition(currentConfig == "cantonese||faithful|clean|punct")
    precondition(!P.canResume(sourceFingerprint: currentFingerprint, configurationKey: currentConfig,
      savedFingerprint: currentFingerprint, savedConfigurationKey: changedRegister, processedChunks: 2,
      totalChunks: 3, savedTranslation: "Draft"))
    print("meeting translation policy: bounded segmentation, resume and original fidelity PASS")
  }
}
