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
