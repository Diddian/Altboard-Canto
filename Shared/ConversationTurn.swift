import Foundation

enum ConversationSpeaker: String, Codable, Sendable, CaseIterable {
  case other, me

  var title: String {
    switch self {
    case .other: "Other person"
    case .me: "You"
    }
  }
}

enum ConversationTurnState: String, Codable, Sendable {
  case recording, processing, speechFailed, noSpeech, transcribed
  case original, translationFailed, translated, interrupted

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: value) ?? .interrupted
  }
}

struct ConversationDraft: Codable {
  let schemaVersion: Int
  var turns: [ConversationTurn]
}

struct ConversationTurn: Identifiable, Codable, Sendable, Equatable {
  let id: UUID
  let speaker: ConversationSpeaker
  let audioFileName: String
  var duration: TimeInterval
  let targetCode: String
  var sourceText: String
  var cleanedSourceText: String? = nil
  var translatedText: String?
  var detectedLanguageCode: String?
  var status: ConversationTurnState

  var needsRetry: Bool { status != .translated && status != .original }
}


enum ConversationTurnPolicy {
  static let maximumCaptureSeconds: TimeInterval = 25
  static let maximumRecoverySeconds: TimeInterval = 35
  static let recoverySampleRate: Double = 16_000
  static let maximumRecoverySamples = Int(maximumRecoverySeconds * recoverySampleRate)

  static func sourceLanguage(for text: String, detected: String?) -> String? {
    let cantoneseMarkers = ["聽日", "听日", "得閒", "得闲", "會唔會", "会唔会",
                             "唔知", "而家", "冇", "嘅", "喺", "佢", "咗", "啲"]
    return cantoneseMarkers.contains(where: { text.contains($0) }) ? "yue" : detected
  }

  static func canRecoverAudio(frameCount: Int64, sampleRate: Double) -> Bool {
    guard frameCount >= 0, sampleRate.isFinite, sampleRate > 0 else { return false }
    return Double(frameCount) / sampleRate <= maximumRecoverySeconds
  }

  static func canAppendRecoverySamples(_ count: Int, to currentCount: Int) -> Bool {
    guard count >= 0, currentCount >= 0, currentCount <= maximumRecoverySamples else {
      return false
    }
    return count <= maximumRecoverySamples - currentCount
  }

  static func validAudioFileName(_ name: String) -> Bool {
    name.range(of: "^[A-Fa-f0-9-]{36}\\.caf$", options: .regularExpression) != nil
  }

  static func validOutput(target: VoiceOutputTarget, custom: String) -> Bool {
    target != .custom || VoiceOutputTarget.customLanguageName(custom) != nil
  }
}

