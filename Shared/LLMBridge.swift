
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct LLMRequest: Codable, Sendable {
  var requestID = UUID()
  let text: String
  let action: LLMAction
  let customPromptId: UUID?
  let language: String?
  var translationTarget: String? = nil
  var customTranslationLanguage: String? = nil
  var sourceDeliveryID: UUID? = nil
}

struct LLMResult: Codable, Sendable {
  let requestID: UUID
  let text: String
  var sourceDeliveryID: UUID? = nil
}

struct LLMJobStatus: Codable, Sendable {
  let schemaVersion: Int
  let requestID: UUID
  let phase: OperationPhase
}

struct LLMBridge: Sendable {

  @discardableResult
  static func writeStatus(_ phase: OperationPhase, requestID: UUID) -> Bool {
    self.withBridgeLock { self.writeStatusUnlocked(phase, requestID: requestID) } ?? false
  }

  private static func writeStatusUnlocked(_ phase: OperationPhase, requestID: UUID) -> Bool {
    guard let folder = AppGroup.containerURL?.appendingPathComponent("text-job-status", isDirectory: true)
    else { return false }
    guard OperationPolicy.mayTransition(
      from: self.readStatus(matching: requestID)?.phase, to: phase
    ) else { return false }
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let status = LLMJobStatus(schemaVersion: 1, requestID: requestID, phase: phase)
      try JSONEncoder().encode(status).write(
        to: folder.appendingPathComponent(requestID.uuidString + ".json"),
        options: [.atomic, .completeFileProtectionUnlessOpen]
      )
      let files = (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
      )) ?? []
      if files.count > 64 {
        let sorted = files.sorted {
          ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        for file in sorted.dropFirst(64) {
          if let bytes = try? Data(contentsOf: file),
             let old = try? JSONDecoder().decode(LLMJobStatus.self, from: bytes),
             old.phase.isTerminal {
            try? FileManager.default.removeItem(at: file)
          }
        }
      }
      return true
    } catch {
      FeatureDiagnostics.record(.bridge, .failed)
      return false
    }
  }

  static func readStatus(matching requestID: UUID) -> LLMJobStatus? {
    guard let url = AppGroup.containerURL?
      .appendingPathComponent("text-job-status", isDirectory: true)
      .appendingPathComponent(requestID.uuidString + ".json"),
      let bytes = try? Data(contentsOf: url),
      let status = try? JSONDecoder().decode(LLMJobStatus.self, from: bytes),
      status.schemaVersion == 1, status.requestID == requestID else { return nil }
    return status
  }

  static func clearStatus(matching requestID: UUID) {
    if self.readStatus(matching: requestID)?.phase.isTerminal == true { return }
    guard let url = AppGroup.containerURL?
      .appendingPathComponent("text-job-status", isDirectory: true)
      .appendingPathComponent(requestID.uuidString + ".json") else { return }
    try? FileManager.default.removeItem(at: url)
  }

  @discardableResult
  static func writeRequest(_ request: LLMRequest) -> Bool {
    guard let url = requestFileURL else {
      FeatureDiagnostics.record(.bridge, .unavailable)
      return false
    }
    return self.withBridgeLock {
      guard !FileManager.default.fileExists(atPath: url.path),
            !self.hasResult() else { return false }
      do {
        let data = try JSONEncoder().encode(request)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        guard self.writeStatusUnlocked(.requested, requestID: request.requestID) else {
          try? FileManager.default.removeItem(at: url)
          return false
        }
        FeatureDiagnostics.record(.bridge, .queued)
        return true
      } catch {
        FeatureDiagnostics.record(.bridge, .failed)
        return false
      }
    } ?? false
  }

  static func readRequest() -> LLMRequest? {
    guard let url = requestFileURL else { return nil }
    guard let data = try? Data(contentsOf: url) else {
      return nil
    }
    return try? JSONDecoder().decode(LLMRequest.self, from: data)
  }

  @discardableResult
  static func writeResult(_ text: String, requestID: UUID) -> Bool {
    guard let url = resultFileURL else {
      FeatureDiagnostics.record(.bridge, .unavailable)
      return false
    }
    return self.withBridgeLock {
      guard let request = self.readRequest(), request.requestID == requestID,
            let phase = self.readStatus(matching: requestID)?.phase,
            phase == .accepted || phase == .running,
            !self.hasResult() else { return false }
      do {
        let payload = LLMResult(
          requestID: requestID, text: text, sourceDeliveryID: request.sourceDeliveryID
        )
        try JSONEncoder().encode(payload).write(
          to: url, options: [.atomic, .completeFileProtectionUnlessOpen]
        )
        guard self.writeStatusUnlocked(.completed, requestID: requestID) else {
          try? FileManager.default.removeItem(at: url)
          return false
        }
        FeatureDiagnostics.record(.bridge, .queued)
        return true
      } catch {
        FeatureDiagnostics.record(.bridge, .failed)
        return false
      }
    } ?? false
  }

  static func readResult(matching requestID: UUID?) -> String? {
    self.readResultPayload(matching: requestID)?.text
  }

  static func readResultPayload(matching requestID: UUID?) -> LLMResult? {
    guard let requestID, let payload = self.readAnyResultPayload(),
          payload.requestID == requestID else { return nil }
    return payload
  }

  static func ownsDelivery(_ deliveryID: UUID) -> Bool {
    if self.readAnyResultPayload()?.sourceDeliveryID == deliveryID { return true }
    guard let request = self.readRequest(), request.sourceDeliveryID == deliveryID
    else { return false }
    return self.readStatus(matching: request.requestID)?.phase.isTerminal != true
  }

  static func recoverableResult() -> LLMResult? {
    guard let requestURL = requestFileURL,
          !FileManager.default.fileExists(atPath: requestURL.path),
          let result = self.readAnyResultPayload(), !result.text.isEmpty,
          self.readStatus(matching: result.requestID)?.phase == .completed
    else { return nil }
    return result
  }

  private static func readAnyResultPayload() -> LLMResult? {
    guard let url = resultFileURL, let bytes = try? Data(contentsOf: url),
          bytes.count <= 128 * 1_024 else { return nil }
    return try? JSONDecoder().decode(LLMResult.self, from: bytes)
  }

  static func hasResult() -> Bool {
    guard let url = resultFileURL else { return false }
    return FileManager.default.fileExists(atPath: url.path)
  }

  static func clearRequest(matching requestID: UUID) {
    _ = self.withBridgeLock {
      guard self.readRequest()?.requestID == requestID else { return false }
      if let phase = self.readStatus(matching: requestID)?.phase,
         !phase.isTerminal { return false }
      guard let url = requestFileURL else { return false }
      try? FileManager.default.removeItem(at: url)
      return true
    }
  }

  static func clearRequest() {
    guard let request = self.readRequest() else { return }
    self.clearRequest(matching: request.requestID)
  }

  @discardableResult
  static func clearResult(matching requestID: UUID) -> Bool {
    self.withBridgeLock {
      guard self.readResult(matching: requestID) != nil,
            let url = resultFileURL else { return false }
      do {
        try FileManager.default.removeItem(at: url)
        return !FileManager.default.fileExists(atPath: url.path)
      } catch {
        FeatureDiagnostics.record(.bridge, .failed)
        return false
      }
    } ?? false
  }

  static func clearResult() {
    guard let url = resultFileURL,
          let data = try? Data(contentsOf: url),
          let result = try? JSONDecoder().decode(LLMResult.self, from: data)
    else { return }
    self.clearResult(matching: result.requestID)
  }

  private static func withBridgeLock<T>(_ operation: () -> T) -> T? {
    guard let root = AppGroup.containerURL else { return nil }
    let path = root.appendingPathComponent("llm-bridge-v1.lock").path
    let fd = open(path, O_CREAT | O_RDWR, mode_t(0o600))
    guard fd >= 0 else { return nil }
    defer { _ = close(fd) }
    for attempt in 0..<5 {
      if flock(fd, LOCK_EX | LOCK_NB) == 0 {
        defer { _ = flock(fd, LOCK_UN) }
        return operation()
      }
      if attempt < 4 { usleep(2_000) }
    }
    return nil
  }

  private static let requestFileName = "llm_request.json"
  private static let resultFileName = "llm_result.txt"

  private static var requestFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent(requestFileName)
  }

  private static var resultFileURL: URL? {
    AppGroup.containerURL?.appendingPathComponent(resultFileName)
  }
}


