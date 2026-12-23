import Foundation

struct HistoryRecord: Codable, Identifiable, Sendable {

  init(
    id: UUID,
    date: Date,
    duration: TimeInterval,
    transcription: String,
    audioFileName: String,
    waveformSamples: [Float] = [],
    originalASR: String? = nil,
    userCorrection: String? = nil,
    recognitionLanguages: [String] = [],
    outputLanguageCode: String? = nil,
  ) {
    self.id = id
    self.date = date
    self.duration = duration
    self.transcription = transcription
    self.audioFileName = audioFileName
    self.waveformSamples = waveformSamples
    self.originalASR = originalASR
    self.userCorrection = userCorrection
    self.recognitionLanguages = recognitionLanguages
    self.outputLanguageCode = outputLanguageCode
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try container.decode(UUID.self, forKey: .id)
    self.date = try container.decode(Date.self, forKey: .date)
    self.duration = try container.decode(TimeInterval.self, forKey: .duration)
    self.transcription = try container.decode(String.self, forKey: .transcription)
    self.audioFileName = try container.decode(String.self, forKey: .audioFileName)
    self.waveformSamples = (try? container.decode([Float].self, forKey: .waveformSamples)) ?? []
    self.originalASR = try container.decodeIfPresent(String.self, forKey: .originalASR)
    self.userCorrection = try container.decodeIfPresent(String.self, forKey: .userCorrection)
    self.recognitionLanguages = (try? container.decode([String].self, forKey: .recognitionLanguages)) ?? []
    self.outputLanguageCode = try container.decodeIfPresent(String.self, forKey: .outputLanguageCode)
  }

  let id: UUID
  let date: Date
  let duration: TimeInterval
  let transcription: String
  let audioFileName: String
  let waveformSamples: [Float]
  let originalASR: String?
  let userCorrection: String?
  let recognitionLanguages: [String]
  let outputLanguageCode: String?

  var isTranslation: Bool { self.outputLanguageCode?.isEmpty == false }

  var displayedTranscription: String {
    self.userCorrection ?? self.transcription
  }

  func withCorrection(_ correction: String?) -> HistoryRecord {
    HistoryRecord(
      id: self.id, date: self.date, duration: self.duration,
      transcription: self.transcription, audioFileName: self.audioFileName,
      waveformSamples: self.waveformSamples,
      originalASR: self.originalASR, userCorrection: correction,
      recognitionLanguages: self.recognitionLanguages,
      outputLanguageCode: self.outputLanguageCode
    )
  }
}


// Dictation's finalized text and on-disk audio are independent recoverable assets.
enum HistoryCapturePolicy {
  static func allowsAudioRecording(isPractice: Bool, retainsVoiceNotes: Bool) -> Bool {
    !isPractice && retainsVoiceNotes
  }

  static func canKeepAudio(duration: TimeInterval, writeFailed: Bool) -> Bool {
    !writeFailed && duration.isFinite && duration > 0
  }

  static func transcription(
    delivered: String, raw: String, hasUsableAudio: Bool, preserveUntranscribedAudio: Bool
  ) -> String? {
    if !delivered.isEmpty { return delivered }
    if !raw.isEmpty { return raw }
    return hasUsableAudio && preserveUntranscribedAudio
      ? "Recognition interrupted — audio preserved for playback" : nil
  }
}
