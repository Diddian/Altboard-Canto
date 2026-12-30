import Foundation

enum MeetingTranslationPolicy {
  static let maximumChunkCharacters = 180

  static func chunks(_ text: String) -> [String] {
    let characters = Array(text)
    guard !characters.isEmpty else { return [] }
    var output = [String]()
    var start = 0

    while start < characters.count {
      var end = min(start + maximumChunkCharacters, characters.count)
      if end < characters.count {
        let earliest = start + maximumChunkCharacters / 2
        if earliest < end,
           let boundary = (earliest..<end).last(where: {
             characters[$0].isWhitespace || ".!?。！？；;".contains(characters[$0])
           }) {
          end = boundary + 1
        }
      }
      let chunk = String(characters[start..<end])
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if !chunk.isEmpty { output.append(chunk) }
      start = end
    }
    return output
  }

  static func sourceFingerprint(_ text: String) -> String {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in text.utf8 {
      hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
    }
    return String(hash, radix: 16)
  }

  static func canResume(
    sourceFingerprint: String, configurationKey: String,
    savedFingerprint: String?, savedConfigurationKey: String?,
    processedChunks: Int?, totalChunks: Int, savedTranslation: String?
  ) -> Bool {
    guard totalChunks > 0,
          savedFingerprint == sourceFingerprint,
          savedConfigurationKey == configurationKey,
          let processedChunks, processedChunks >= 0,
          processedChunks <= totalChunks else { return false }
    return processedChunks == 0 || !(savedTranslation ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  static func pendingChunkIndices(totalChunks: Int, startingAt index: Int) -> Range<Int>? {
    guard totalChunks > 0, (0...totalChunks).contains(index) else { return nil }
    return index..<totalChunks
  }

  static func configurationKey(target: String, customLanguage: String, register: String,
                               cleanupEnabled: Bool, punctuationEnabled: Bool,
                               punctuationLanguagesWithoutMarks: Set<String>? = nil) -> String {
    let legacy = [target, customLanguage, register, cleanupEnabled ? "clean" : "raw",
     punctuationEnabled ? "punct" : "plain"].joined(separator: "|")
    guard let punctuationLanguagesWithoutMarks else { return legacy }
    return legacy + "|languages:" + punctuationLanguagesWithoutMarks.sorted().joined(separator: ",")
  }

  static func hasMatchingSavedOutput(
    _ saved: String?, savedLanguage: String?, targetLanguage: String,
    savedFingerprint: String?, sourceFingerprint: String,
    savedConfigurationKey: String?, configurationKey: String
  ) -> Bool {
    // Older manifests have no provenance: keep their output, but don't
    // represent it as a verified translation of the current selection.
    savedLanguage == targetLanguage && savedFingerprint == sourceFingerprint
      && savedConfigurationKey == configurationKey
      && !(saved ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  static func combined(_ current: String?, next: String) -> String {
    let clean = next.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return current ?? "" }
    guard let current, !current.isEmpty else { return clean }
    return current + "\n" + clean
  }
}
