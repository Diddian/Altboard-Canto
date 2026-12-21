import Foundation

enum VoiceOutputSelectionPolicy {
  enum Decision: Equatable {
    case deliver
    case retry
    case reject
  }

  static func outputCodes(preferred: [String], defaults: [String], saved: String) -> [String] {
    var seen = Set<String>()
    return (preferred + defaults + [saved]).compactMap { value in
      let code = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard !code.isEmpty, seen.insert(code).inserted else { return nil }
      return code
    }
  }

  struct Draft {
    private var lastTime: TimeInterval?
    private var lastSize = 0

    mutating func update(bytes: [UInt8], now: TimeInterval) -> String? {
      guard bytes.count > lastSize, now - (lastTime ?? -TimeInterval.infinity) >= 0.25,
            let text = String(bytes: bytes, encoding: .utf8),
            !text.contains("<"), !text.contains(">"),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else { return nil }
      lastTime = now
      lastSize = bytes.count
      return String(text.suffix(240))
    }
  }

  static let maximumAttempts = 3

  static func decide<Options: Equatable>(
    processed: Options, current: Options, attempt: Int
  ) -> Decision {
    if processed == current { return .deliver }
    return attempt < maximumAttempts ? .retry : .reject
  }
}
