import Foundation

enum LiveDictationChunkPolicy {
  static let firstQwenSamples = 24_000
  static let subsequentQwenSamples = 24_000
  static let otherEngineSamples = 48_000
  static let firstWindowOptions = [1_600, 3_200, 8_000, 16_000, 24_000]

  static func defaultFirstWindowSamples(physicalMemoryBytes: UInt64) -> Int {
    let gib: UInt64 = 1_073_741_824
    if physicalMemoryBytes >= 11 * gib { return 1_600 }
    if physicalMemoryBytes >= 7 * gib { return 3_200 }
    if physicalMemoryBytes >= 5 * gib { return 8_000 }
    return 24_000
  }

  static var deviceDefaultFirstWindowSamples: Int {
    defaultFirstWindowSamples(physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
  }

  // If model loading or decoding took longer than a retry window, use the audio already captured.
  static func readyWindow(requested: Int, available: Int) -> Int {
    max(requested, firstWindowOptions.last { $0 <= available } ?? requested)
  }

  static func samples(isQwen: Bool, hasAttemptedFirst: Bool,
                      firstWindowSamples: Int = firstQwenSamples) -> Int {
    guard isQwen else { return hasAttemptedFirst ? otherEngineSamples : firstQwenSamples }
    if hasAttemptedFirst { return subsequentQwenSamples }
    return firstWindowOptions.contains(firstWindowSamples)
      ? firstWindowSamples : firstQwenSamples
  }

  static func retryFirstWindow(after samples: Int) -> Int? {
    firstWindowOptions.first { $0 > samples }
  }
}

// Register on the same actor as the worker count. Signals never carry over to a later request.
@MainActor
final class SpeechWorkerGate {
  private var waiters = [UUID: AsyncStream<Void>.Continuation]()

  func signal() {
    for continuation in self.waiters.values {
      continuation.yield(())
      continuation.finish()
    }
    self.waiters.removeAll(keepingCapacity: true)
  }

  func wait(until deadline: ContinuousClock.Instant) async -> Bool {
    guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
    let id = UUID()
    let (events, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    self.waiters[id] = continuation
    let timeout = Task {
      do { try await Task.sleep(until: deadline, clock: .continuous) }
      catch { return }
      continuation.finish()
    }
    defer {
      timeout.cancel()
      self.waiters.removeValue(forKey: id)
      continuation.finish()
    }
    for await _ in events { return !Task.isCancelled }
    return false
  }
}
