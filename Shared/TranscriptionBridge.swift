import Foundation

struct TranscriptionBridge: Sendable {

  @discardableResult
  static func writeTranscription(_ text: String, token: String?) -> Bool {
    let settings = SharedSettings()
    settings.synchronize()
    guard let folder = deliveryDirectory, let token, token == settings.dictationSessionToken,
          !settings.dictationCancellationRequested, self.cancellationToken() != token else {
      FeatureDiagnostics.record(.bridge, .unavailable)
      return false
    }
    let payload = DictationDelivery(
      schemaVersion: 1, resultID: UUID(), sessionToken: token,
      destinationEpoch: settings.dictationDestinationEpoch, text: text
    )
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let pending = try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil
      ).filter { $0.pathExtension == "json" }
      guard pending.count < 64 else {
        FeatureDiagnostics.record(.bridge, .unavailable)
        return false
      }
      let url = folder.appendingPathComponent(payload.resultID.uuidString + ".json")
      let data = try JSONEncoder().encode(payload)
      guard data.count <= 128 * 1_024 else {
        FeatureDiagnostics.record(.bridge, .unavailable)
        return false
      }
      try data.write(
        to: url, options: [.atomic, .completeFileProtectionUnlessOpen]
      )
      FeatureDiagnostics.record(.bridge, .queued, operationID: token, phase: .completed)
      return true
    } catch {
      FeatureDiagnostics.record(.bridge, .failed, operationID: token, phase: .failed)
      return false
    }
  }

  static func readDelivery(
    matching token: String? = nil, destinationEpoch: UUID? = nil,
    allowAnyDestination: Bool = false, maxAgeSeconds: TimeInterval? = nil,
    includeUncommitted: Bool = false,
    accepting: (DictationDelivery) -> Bool = { _ in true }
  ) -> DictationDelivery? {
    guard let folder = deliveryDirectory else { return nil }
    let files = (try? FileManager.default.contentsOfDirectory(at: folder,
      includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    let sorted = files.sorted {
      ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
    }
    let settings = SharedSettings()
    settings.synchronize()
    let active = includeUncommitted ? nil : settings.dictationSessionToken
    let cancelled = includeUncommitted ? nil : self.cancellationToken()
    for url in sorted.prefix(64) {
      if let maxAgeSeconds {
        guard let modified = try? url.resourceValues(
          forKeys: [.contentModificationDateKey]
        ).contentModificationDate,
          Date().timeIntervalSince(modified) >= 0,
          Date().timeIntervalSince(modified) <= maxAgeSeconds else { continue }
      }
      guard let bytes = try? Data(contentsOf: url),
            let result = try? JSONDecoder().decode(DictationDelivery.self, from: bytes),
            result.schemaVersion == 1, result.sessionToken != cancelled,
            result.sessionToken != active, accepting(result) else { continue }
      if token == nil && destinationEpoch == nil { return result }
      if let token, result.sessionToken == token,
         (allowAnyDestination || result.destinationEpoch == destinationEpoch) { return result }
    }
    return nil
  }

  static func readRecoverableDelivery(
    maxAgeSeconds: TimeInterval? = nil, isOwnedByAI: (UUID) -> Bool
  ) -> DictationDelivery? {
    self.readDelivery(maxAgeSeconds: maxAgeSeconds) {
      DictationRecoveryPolicy.canOffer($0, isOwnedByAI: isOwnedByAI)
    }
  }

  static func readTranscription() -> String? { self.readDelivery()?.text }

  @discardableResult
  static func acknowledgeDelivery(_ resultID: UUID) -> Bool {
    guard let url = deliveryDirectory?.appendingPathComponent(resultID.uuidString + ".json") else {
      return false
    }
    do {
      try FileManager.default.removeItem(at: url)
      return true
    } catch {
      return false
    }
  }

  static func requestCancellation(for token: String?) {
    guard let token, UUID(uuidString: token) != nil,
          let url = cancellationFileURL else { return }
    try? Data(token.utf8).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
  }

  static func cancellationToken() -> String? {
    guard let url = cancellationFileURL else { return nil }
    return try? String(contentsOf: url, encoding: .utf8)
  }

  static func requestStop(for token: String?) {
    guard let token, UUID(uuidString: token) != nil,
          let url = stopFileURL else { return }
    try? Data(token.utf8).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
  }

  static func stopToken() -> String? {
    guard let url = stopFileURL else { return nil }
    return try? String(contentsOf: url, encoding: .utf8)
  }

  private static var stopFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent("dictation-stop-v1.txt")
  }

  private static var deliveryDirectory: URL? {
    AppGroup.containerURL?.appendingPathComponent("transcription-outbox-v1", isDirectory: true)
  }

  private static var cancellationFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent("dictation-cancel-v1.txt")
  }

  static func writeVoiceProgress(
    _ stage: VoiceProcessingStage, rawPreview: String? = nil,
    draft: String? = nil, for expectedToken: String? = nil
  ) {
    let settings = SharedSettings()
    guard let url = voiceProgressFileURL, let token = settings.dictationSessionToken,
          expectedToken == nil || expectedToken == token,
          !settings.dictationCancellationRequested, self.cancellationToken() != token else { return }
    let previous = self.readVoiceProgress().flatMap { $0.sessionToken == token ? $0 : nil }
    let now = Date().timeIntervalSinceReferenceDate
    let source = VoiceProgressTextPolicy.admitted(rawPreview, previous: previous?.rawPreview)
    let output = VoiceProgressTextPolicy.admitted(draft)
    let progress = VoiceProcessingProgress(
      sessionToken: token,
      stage: stage,
      startedAt: previous?.startedAt ?? now,
      updatedAt: now,
      rawPreview: source.text,
      draft: output.text,
      previewLimited: source.limited || output.limited || (rawPreview == nil && previous?.previewLimited == true)
    )
    do {
      var payload = try JSONEncoder().encode(progress)
      if payload.count > VoiceProgressTextPolicy.payloadByteLimit {
        // Preserve the stage even when JSON escaping produces an oversized
        // payload. The separate durable final delivery is never truncated.
        payload = try JSONEncoder().encode(VoiceProcessingProgress(sessionToken: token,
          stage: stage, startedAt: previous?.startedAt ?? now, updatedAt: now,
          rawPreview: nil, draft: nil, previewLimited: true))
      }
      try payload.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
      self.postDarwinNotification(DarwinNotificationName.voiceProgressUpdated)
    } catch {
      DiagnosticLog.write("voice progress: write failed: \(error.localizedDescription)")
    }
  }

  static func readVoiceProgress() -> VoiceProcessingProgress? {
    guard let url = voiceProgressFileURL,
          let data = try? Data(contentsOf: url),
          !data.isEmpty, data.count <= VoiceProgressTextPolicy.payloadByteLimit
    else { return nil }
    return try? JSONDecoder().decode(VoiceProcessingProgress.self, from: data)
  }

  static func clearVoiceProgress() {
    guard let url = voiceProgressFileURL else { return }
    try? Data().write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    self.postDarwinNotification(DarwinNotificationName.voiceProgressUpdated)
  }

  static func clearTranscription() {
    if let token = SharedSettings().dictationSessionToken,
       let delivery = self.readDelivery(
         matching: token, allowAnyDestination: true, includeUncommitted: true
       ) {
      self.acknowledgeDelivery(delivery.resultID)
    }
    guard let url = transcriptionFileURL else { return }
    try? Data().write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
  }

  static func postDarwinNotification(_ name: String) {
    let center = CFNotificationCenterGetDarwinNotifyCenter()
    CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
  }

  static func observeDarwinNotification(_ name: String, callback: @escaping () -> Void) -> DarwinNotificationObserver {
    DarwinNotificationObserver(name: name, callback: callback)
  }

  private static let transcriptionFileName = "transcription.txt"
  private static let voiceProgressFileName = "voice-progress.json"

  private static var voiceProgressFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent(voiceProgressFileName)
  }

  private static var transcriptionFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent(transcriptionFileName)
  }
}

enum VoiceProcessingStage: String, Codable, Sendable {
  case stoppingAudio
  case loadingRecognizer
  case transcribing
  case translating
  case editing
  case finalizing

  var title: String {
    switch self {
    case .stoppingAudio: "Preparing recorded audio"
    case .loadingRecognizer: "Loading offline speech model"
    case .transcribing: "Transcribing speech"
    case .translating: "Translating recognized text"
    case .editing: "Cleaning up recognized text"
    case .finalizing: "Finalizing text"
    }
  }
}

struct VoiceProcessingProgress: Codable, Equatable, Sendable {
  let sessionToken: String?
  let stage: VoiceProcessingStage
  let startedAt: TimeInterval
  let updatedAt: TimeInterval
  let rawPreview: String?
  var draft: String? = nil
  var previewLimited: Bool? = nil

  func isCurrent(
    for activeToken: String?, cancelled: Bool,
    now: TimeInterval = Date().timeIntervalSinceReferenceDate,
    maximumAge: TimeInterval = 180
  ) -> Bool {
    guard !cancelled, let sessionToken, UUID(uuidString: sessionToken) != nil,
          sessionToken == activeToken,
          startedAt.isFinite, updatedAt.isFinite, now.isFinite,
          startedAt <= updatedAt, updatedAt <= now,
          maximumAge > 0 else { return false }
    return now - updatedAt < maximumAge
  }
}

final class DarwinNotificationObserver: @unchecked Sendable {

  init(name: String, callback: @escaping () -> Void) {
    self.name = name
    self.callback = callback

    let center = CFNotificationCenterGetDarwinNotifyCenter()
    let observer = Unmanaged.passRetained(self).toOpaque()

    CFNotificationCenterAddObserver(
      center,
      observer,
      { _, observer, _, _, _ in
        guard let observer else { return }
        let obj = Unmanaged<DarwinNotificationObserver>.fromOpaque(observer).takeUnretainedValue()
        obj.callback()
      },
      name as CFString,
      nil,
      .deliverImmediately,
    )
    self.isObserving = true
  }

  deinit {
    if self.isObserving {
      let center = CFNotificationCenterGetDarwinNotifyCenter()
      let observer = Unmanaged.passUnretained(self).toOpaque()
      CFNotificationCenterRemoveObserver(center, observer, CFNotificationName(self.name as CFString), nil)
    }
  }

  func stopObserving() {
    guard self.isObserving else { return }
    self.isObserving = false

    let center = CFNotificationCenterGetDarwinNotifyCenter()
    let observer = Unmanaged.passUnretained(self).toOpaque()
    CFNotificationCenterRemoveObserver(center, observer, CFNotificationName(self.name as CFString), nil)

    Unmanaged.passUnretained(self).release()
  }

  private let name: String
  private let callback: () -> Void
  private var isObserving = false
}

