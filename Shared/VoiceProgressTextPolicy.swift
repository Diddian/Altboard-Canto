import Foundation

/// Keep a complete preview or explicitly decline it; never drop the beginning
/// of a transcript to silently fit a display limit. The durable result is separate.
enum VoiceProgressTextPolicy {
  static let textByteLimit = 64 * 1024
  static let payloadByteLimit = 256 * 1024
  static func admitted(_ text: String?, previous: String? = nil) -> (text: String?, limited: Bool) {
    guard let text else { return (previous, false) }
    guard text.utf8.count <= textByteLimit else { return (previous, true) }
    return (text, false)
  }
}
