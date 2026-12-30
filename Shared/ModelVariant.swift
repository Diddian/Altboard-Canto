import Foundation

enum STTEngine: String, Codable, Sendable {
  case whisperKit
  case parakeet
  case moonshine
  case qwen3
  case senseVoice

  var sectionTitle: String {
    switch self {
    case .whisperKit: "Whisper"
    case .parakeet: "Parakeet"
    case .moonshine: "Moonshine"
    case .qwen3: "Qwen3-ASR"
    case .senseVoice: "SenseVoice"
    }
  }
}

enum ModelVariant: String, CaseIterable, Identifiable, Codable, Sendable {
  case qwen3ASR06B = "qwen3-asr-0.6b-onnx"
  case qwen3ASR17B = "qwen3-asr-1.7b-onnx"
  case qwen3ASR17BCantoneseHK = "qwen3-asr-1.7b-cantonese-hk-gguf"
  case senseVoiceSmall = "sensevoice-small-yue-int8-2025-09"
  case whisperTiny = "openai_whisper-tiny"
  case whisperBase = "openai_whisper-base"
  case whisperSmall = "openai_whisper-small"
  case whisperTurbo = "openai_whisper-large-v3-v20240930_turbo_632MB"
  case parakeetV2 = "parakeet-tdt-0.6b-v2"
  case parakeetV3 = "parakeet-tdt-0.6b-v3"
  case moonshineTiny = "moonshine-tiny-en"
  case moonshineBase = "moonshine-base-en"
  case moonshineTinyStreaming = "moonshine-tiny-streaming-en"
  case moonshineSmallStreaming = "moonshine-small-streaming-en"
  case moonshineMediumStreaming = "moonshine-medium-streaming-en"

  var id: String {
    rawValue
  }

  var engine: STTEngine {
    switch self {
    case .qwen3ASR17B, .qwen3ASR06B, .qwen3ASR17BCantoneseHK:
      .qwen3
    case .senseVoiceSmall:
      .senseVoice
    case .whisperTiny, .whisperBase, .whisperSmall, .whisperTurbo:
      .whisperKit
    case .parakeetV2, .parakeetV3:
      .parakeet
    case .moonshineTiny, .moonshineBase, .moonshineTinyStreaming, .moonshineSmallStreaming, .moonshineMediumStreaming:
      .moonshine
    }
  }

  var displayName: String {
    switch self {
    case .qwen3ASR06B: "Qwen3-ASR 0.6B (ONNX)"
    case .qwen3ASR17B: "Qwen3-ASR 1.7B (ONNX)"
    case .qwen3ASR17BCantoneseHK: "Qwen3-ASR 1.7B · Cantonese-HK v2.1"
    case .senseVoiceSmall: "WSYue SenseVoice Small INT8"
    case .whisperTiny: "Whisper Tiny"
    case .whisperBase: "Whisper Base"
    case .whisperSmall: "Whisper Small"
    case .whisperTurbo: "Whisper Turbo"
    case .parakeetV2: "Parakeet v2"
    case .parakeetV3: "Parakeet v3"
    case .moonshineTiny: "Moonshine Tiny"
    case .moonshineBase: "Moonshine Base"
    case .moonshineTinyStreaming: "Moonshine Tiny Streaming"
    case .moonshineSmallStreaming: "Moonshine Small Streaming"
    case .moonshineMediumStreaming: "Moonshine Medium Streaming"
    }
  }

  var descriptionKey: String {
    switch self {
    case .qwen3ASR06B:
      "Offline multilingual ASR including Cantonese. Downloads directly from a compatible Hugging Face ONNX repository."
    case .qwen3ASR17B:
      "Experimental higher-capacity Cantonese and multilingual ASR. Direct Hugging Face ONNX download; not compatible with MLX or GGUF."
    case .qwen3ASR17BCantoneseHK:
      "Hong Kong Cantonese and English fine-tune, GGUF Q4 with audio encoder. Offline recognition; experimental on iPhone. Original 1.7B stays available."
    case .senseVoiceSmall:
      "Offline WSYue Cantonese-finetuned ONNX recognizer. Supports Cantonese, Mandarin, English, Japanese and Korean; not German. No built-in punctuation."
    case .whisperTiny: "Lightest multilingual model. Basic accuracy, but supports 100 languages."

    case .whisperBase: "Better accuracy than Whisper Tiny. Supports 100 languages."

    case .whisperSmall:
      """
      Compact Whisper model. It is slightly smaller than Parakeet and \
      supports far more languages.
      """

    case .whisperTurbo:
      """
      Most accurate Whisper model. It covers the languages Parakeet does not support. \
      Slower than every other model, especially on the first run.
      """

    case .parakeetV2: "Top English accuracy among all models. English only."

    case .parakeetV3:
      """
      Best overall model. 25 European languages with top-tier accuracy and auto-detection. \
      For English, Whisper Turbo is worth trying too.
      """

    case .moonshineTiny: "Smallest model available. English only, basic accuracy."

    case .moonshineBase: "Small English model. Better than Moonshine Tiny, no streaming."

    case .moonshineTinyStreaming: "Smallest streaming model. Real-time English with basic accuracy."

    case .moonshineSmallStreaming: "Compact streaming model. Good English accuracy at a small size."

    case .moonshineMediumStreaming: "Best streaming accuracy, close to Parakeet. English only."
    }
  }

  var downloadSizeMB: Int {
    switch self {
    case .qwen3ASR06B: 1000
    case .qwen3ASR17B: 3300
    case .qwen3ASR17BCantoneseHK: 1460
    case .senseVoiceSmall: 237
    case .whisperTiny: 69
    case .whisperBase: 132
    case .whisperSmall: 445
    case .whisperTurbo: 478
    case .parakeetV2: 450
    case .parakeetV3: 477
    case .moonshineTiny: 29
    case .moonshineBase: 107
    case .moonshineTinyStreaming: 33
    case .moonshineSmallStreaming: 105
    case .moonshineMediumStreaming: 202
    }
  }

  var ramRequirementMB: Int {
    switch self {
    case .qwen3ASR06B: 2500
    case .qwen3ASR17B: 6000
    case .qwen3ASR17BCantoneseHK: 3500
    case .senseVoiceSmall: 850
    case .whisperTiny: 130
    case .whisperBase: 250
    case .whisperSmall: 850
    case .whisperTurbo: 1200
    case .parakeetV2: 860
    case .parakeetV3: 890
    case .moonshineTiny: 60
    case .moonshineBase: 200
    case .moonshineTinyStreaming: 70
    case .moonshineSmallStreaming: 200
    case .moonshineMediumStreaming: 380
    }
  }

  var accuracy: Double {
    switch self {
    case .qwen3ASR06B: 0.75
    case .qwen3ASR17B: 0.85
    case .qwen3ASR17BCantoneseHK: 0.852
    case .senseVoiceSmall: 0.60
    case .whisperTiny: 0.35
    case .whisperBase: 0.48
    case .whisperSmall: 0.68
    case .whisperTurbo: 0.90
    case .parakeetV2: 0.93
    case .parakeetV3: 0.95
    case .moonshineTiny: 0.38
    case .moonshineBase: 0.52
    case .moonshineTinyStreaming: 0.40
    case .moonshineSmallStreaming: 0.65
    case .moonshineMediumStreaming: 0.80
    }
  }

  var speed: Double {
    switch self {
    case .qwen3ASR06B: 0.50
    case .qwen3ASR17B: 0.25
    case .qwen3ASR17BCantoneseHK: 0.247
    case .senseVoiceSmall: 0.75
    case .whisperTiny: 0.98
    case .whisperBase: 0.93
    case .whisperSmall: 0.85
    case .whisperTurbo: 0.30
    case .parakeetV2: 0.9
    case .parakeetV3: 0.85
    case .moonshineTiny: 0.97
    case .moonshineBase: 0.94
    case .moonshineTinyStreaming: 0.96
    case .moonshineSmallStreaming: 0.88
    case .moonshineMediumStreaming: 0.78
    }
  }

  var catalogRank: Double {
    self.accuracy * Self.accuracyWeight + self.speed * (1 - Self.accuracyWeight)
  }

  var isRecommended: Bool {
    self == .parakeetV3
  }

  var minimumDeviceMemoryMB: Int? {
    switch self {
    case .qwen3ASR06B: 4000
    case .qwen3ASR17B, .qwen3ASR17BCantoneseHK: 8000
    case .whisperTurbo: 5000
    default: nil
    }
  }

  var isSupportedOnCurrentDevice: Bool {
    let physicalMemory = ProcessInfo.processInfo.physicalMemory
    guard physicalMemory >= self.ramRequirementMB.megabytesInBytes else { return false }
    guard let floor = self.minimumDeviceMemoryMB else { return true }
    return physicalMemory >= floor.megabytesInBytes
  }

  var supportedLanguages: Set<String> {
    switch self {
    case .qwen3ASR17B, .qwen3ASR06B:
      ["yue", "zh", "en", "de", "ja", "tr", "ar"]
    case .qwen3ASR17BCantoneseHK:
      ["yue", "zh", "en"]
    case .senseVoiceSmall:
      ["yue", "zh", "en", "ja", "ko"]
    case .whisperTiny, .whisperBase, .whisperSmall, .whisperTurbo:
      SpeechLanguages.whisper
    case .parakeetV2:
      SpeechLanguages.englishOnly
    case .parakeetV3:
      SpeechLanguages.parakeetV3
    case .moonshineTiny, .moonshineBase, .moonshineTinyStreaming, .moonshineSmallStreaming, .moonshineMediumStreaming:
      SpeechLanguages.englishOnly
    }
  }

  var languageTagKey: String {
    switch self {
    case .qwen3ASR17B, .qwen3ASR06B: "Cantonese + multilingual"
    case .qwen3ASR17BCantoneseHK: "Hong Kong Cantonese + English"
    case .senseVoiceSmall: "Cantonese / Japanese + 3"
    case .whisperTiny, .whisperBase, .whisperSmall, .whisperTurbo:
      "100 languages"
    case .parakeetV2:
      "English"
    case .parakeetV3:
      "25 languages"
    case .moonshineTiny, .moonshineBase, .moonshineTinyStreaming, .moonshineSmallStreaming, .moonshineMediumStreaming:
      "English"
    }
  }

  var parakeetRepoFolderName: String? {
    switch self {
    case .parakeetV2: "parakeet-tdt-0.6b-v2-coreml"
    case .parakeetV3: "parakeet-tdt-0.6b-v3-coreml"
    default: nil
    }
  }

  var supportsTranslation: Bool {
    switch self.engine {
    case .whisperKit: true
    case .parakeet, .moonshine, .qwen3, .senseVoice: false
    }
  }

  var supportsLanguageSelection: Bool {
    switch self.engine {
    case .whisperKit, .parakeet: self.supportedLanguages.count > 1
    case .moonshine, .qwen3: false
    case .senseVoice: true
    }
  }

  var moonshineModelArch: String? {
    switch self {
    case .moonshineTiny: "tiny"
    case .moonshineBase: "base"
    case .moonshineTinyStreaming: "tinyStreaming"
    case .moonshineSmallStreaming: "smallStreaming"
    case .moonshineMediumStreaming: "mediumStreaming"
    default: nil
    }
  }

  func specializesForNeuralEngine(
    neuralEngineBlocked: Bool = OperatingSystem.isBackgroundNeuralEngineBlocked
  ) -> Bool {
    guard !neuralEngineBlocked else { return false }
    return switch self {
    case .whisperTiny, .whisperBase, .whisperSmall, .parakeetV2, .parakeetV3:
      true
    case .qwen3ASR17B, .qwen3ASR06B, .qwen3ASR17BCantoneseHK, .senseVoiceSmall, .whisperTurbo, .moonshineTiny, .moonshineBase, .moonshineTinyStreaming, .moonshineSmallStreaming,
         .moonshineMediumStreaming:
      false
    }
  }

  func formattedDownloadSize(locale: Locale = .current) -> String {
    self.downloadSizeMB.formattedAsBytes(locale: locale)
  }

  func formattedRAM(locale: Locale = .current) -> String {
    self.ramRequirementMB.formattedAsBytes(locale: locale)
  }

  private static let accuracyWeight = 0.7

}

extension Int {

  var megabytesInBytes: UInt64 {
    UInt64(self) * 1_000_000
  }

  func formattedAsBytes(locale: Locale = .current) -> String {
    Int64(self.megabytesInBytes).formatted(.byteCount(style: .file).locale(locale))
  }
}

enum ModelServer {
  static let baseURL = "https://models.sayboard.app"
  static let manifestPath = "/manifest.json"
  static let manifestURL = "\(baseURL)\(manifestPath)"
}

/// Runtime identity receipt, distinct from files verified on disk and user's selection.
struct SpeechModelLoadOwnership: Equatable, Sendable {
  struct Request: Equatable, Sendable {
    let variant: ModelVariant
    let generation: UUID
  }
  private(set) var pending: Request?
  private var ready: Request?
  private var failed: Request?
  var readyVariant: ModelVariant? { ready?.variant }
  var failedVariant: ModelVariant? { failed?.variant }

  mutating func begin(_ variant: ModelVariant) -> Request? {
    if let pending { return pending.variant == variant ? pending : nil }
    let request = Request(variant: variant, generation: UUID())
    self.ready = nil
    self.failed = nil
    self.pending = request
    return request
  }

  /// Concurrent waiters for the same generation can observe success, but not
  /// a later same-variant load after another request or unload.
  mutating func complete(_ request: Request, loaded: Bool) -> Bool {
    guard self.pending == request else { return loaded && self.ready == request }
    self.pending = nil
    self.ready = loaded ? request : nil
    self.failed = loaded ? nil : request
    return loaded
  }

  mutating func clear() {
    self.pending = nil
    self.ready = nil
    self.failed = nil
  }
}

enum ModelDownloadState: Equatable, Sendable {
  case notDownloaded
  case downloading(progress: Double)
  case downloaded
  case error(message: LocalizedStringResource)

  var errorMessage: LocalizedStringResource? {
    guard case .error(let message) = self else { return nil }
    return message
  }
}
