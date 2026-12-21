import Foundation

enum ChatTemplate { case chatml, qwenNoThinking, gemma, llama }
enum LLMAction {
  case translate, removeRedundancy, rewrite, formal, casual, fixGrammar, simplify
  case continueWriting, shorten, bulletPoints, summarize, expand, addPunctuation
}
struct LLMCustomPrompt { let prompt: String }

@main
enum VerifyLLMDevicePolicy {
  static func main() {
    precondition(LLMDevicePolicy.usesChinese(["en", "yue-HK"]))
    precondition(LLMDevicePolicy.usesChinese(["zh_Hant_TW"]))
    precondition(!LLMDevicePolicy.usesChinese(["en", "de"]))
    precondition(!LLMDevicePolicy.usesChinese(["xyue"]))
    precondition(LLMDevicePolicy.recommendedTier(
      physicalBytes: 12_884_901_888, availableBytes: 9_000_000_000
    ) == .large)
    precondition(LLMDevicePolicy.recommendedTier(
      physicalBytes: 12_884_901_888, availableBytes: 4_000_000_000
    ) == .balanced)
    precondition(LLMDevicePolicy.recommendedTier(
      physicalBytes: 6_442_450_944, availableBytes: 3_000_000_000
    ) == .balanced)
    precondition(LLMDevicePolicy.recommendedTier(
      physicalBytes: 4_294_967_296, availableBytes: 2_000_000_000
    ) == .compact)
    precondition(LLMDevicePolicy.recommendedTier(
      physicalBytes: 12_884_901_888, availableBytes: 0
    ) == .compact)
    let gib: UInt64 = 1_073_741_824
    precondition(LLMDevicePolicy.canKeepRecognizer(
      physicalBytes: 12 * gib, availableBytes: 5 * gib, textModelMB: 1900))
    precondition(!LLMDevicePolicy.canKeepRecognizer(
      physicalBytes: 12 * gib, availableBytes: 3 * gib, textModelMB: 1900))
    precondition(!LLMDevicePolicy.canKeepRecognizer(
      physicalBytes: 6 * gib, availableBytes: 4 * gib, textModelMB: 850))
    precondition(!LLMDevicePolicy.canKeepRecognizer(
      physicalBytes: 12 * gib, availableBytes: 12 * gib, textModelMB: 7000))
    precondition(LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: 12 * gib, availableBytes: 2 * gib, textModelMB: 1900))
    precondition(!LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: 12 * gib, availableBytes: gib, textModelMB: 1900))
    precondition(!LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: 6 * gib, availableBytes: 4 * gib, textModelMB: 850))
    precondition(!LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: 12 * gib, availableBytes: 5 * gib, textModelMB: 7000))
    let required = LLMDevicePolicy.requiredMemoryBytes(for: .large)
    precondition(!LLMDevicePolicy.supports(.large, physicalBytes: 12_884_901_888, availableBytes: required - 1))
    precondition(LLMDevicePolicy.supports(.large, physicalBytes: 12_884_901_888, availableBytes: required))
    for language in ["zh", "zh-Hant", "zh-Hans", "yue", "yue-HK"] {
      let prompt = LLMPromptTemplates.systemPrompt(for: .rewrite, language: language)
      precondition(prompt.contains("Traditional Chinese"))
      precondition(prompt.contains("political and historical"))
      precondition(prompt.contains("Do not replace them"))
    }
    let request = UUID()
    precondition(LLMOperationPolicy.canPublish(
      requestID: request, currentRequestID: request, cancelled: false))
    precondition(!LLMOperationPolicy.canPublish(
      requestID: request, currentRequestID: nil, cancelled: false))
    precondition(!LLMOperationPolicy.canPublish(
      requestID: request, currentRequestID: UUID(), cancelled: false))
    precondition(!LLMOperationPolicy.canPublish(
      requestID: request, currentRequestID: request, cancelled: true))
    func reusable(_ variant: String?, _ path: String?,
                  _ ready: Bool, _ model: Bool, _ context: Bool) -> Bool {
      LLMOperationPolicy.matchesLoadedModel(
        requestedVariant: "small", requestedPath: "/models/current.gguf",
        loadedVariant: variant, loadedPath: path,
        isLoaded: ready, hasModel: model, hasContext: context
      )
    }
    precondition(reusable("small", "/models/current.gguf", true, true, true))
    precondition(!reusable("large", "/models/current.gguf", true, true, true))
    precondition(!reusable("small", "/models/old.gguf", true, true, true))
    precondition(!reusable(nil, nil, true, true, true))
    precondition(!reusable("small", "/models/current.gguf", false, true, true))
    precondition(!reusable("small", "/models/current.gguf", true, false, true))
    precondition(!reusable("small", "/models/current.gguf", true, true, false))
    print("Device memory tiers, Chinese rewrite, request safety and model handoff PASS")
  }
}
