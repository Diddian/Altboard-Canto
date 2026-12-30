import Foundation

enum LanguagePriority {
  static func code(_ value: String) -> String {
    let lower = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: "-")
    if lower == "zh-hk" || lower.hasPrefix("zh-hant-hk") { return "yue" }
    let base = lower.split(separator: "-").first.map(String.init) ?? ""
    return base == "cmn" ? "zh" : base
  }

  static func ordered(_ values: [String], available: Set<String>? = nil) -> [String] {
    var seen = Set<String>()
    return values.map(self.code).filter {
      !$0.isEmpty && (available?.contains($0) ?? true) && seen.insert($0).inserted
    }
  }

  static func typingCodes(_ values: [String]) -> [String] {
    ordered(values).filter { code in
      code != "und" && (2...3).contains(code.count)
        && code.allSatisfy { $0.isASCII && $0.isLetter }
    }
  }

  /// Keep exact persisted locale/script identifiers separate from the
  /// language-family projection used by existing input methods and corpora.
  static func typingIdentifiers(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.compactMap { raw -> String? in
      let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        .replacingOccurrences(of: "_", with: "-")
      if value == "zh-hk" || value == "zh-hant-hk" { return "yue-hk" }
      let parts = value.split(separator: "-", omittingEmptySubsequences: false)
      guard let first = parts.first, (2...3).contains(first.count), first != "und",
            first.allSatisfy({ $0.isASCII && $0.isLetter }), parts.count <= 3,
            parts.dropFirst().allSatisfy({ part in
              ((part.count == 2 || part.count == 4) && part.allSatisfy { $0.isASCII && $0.isLetter })
                || (part.count == 3 && part.allSatisfy { $0.isASCII && $0.isNumber })
            }) else { return nil }
      let family = first == "cmn" ? "zh" : String(first)
      return ([family] + parts.dropFirst().map(String.init)).joined(separator: "-")
    }.filter { seen.insert($0).inserted }
  }

  static func latinIdentifiersForMixedEvidence(_ preferred: [String], exactChinese: Bool) -> [String] {
    let ids = self.typingIdentifiers(preferred)
    func isChinese(_ identifier: String) -> Bool { ["yue", "zh"].contains(self.code(identifier)) }
    let eligible = exactChinese ? Array(ids.prefix { !isChinese($0) }) : ids
    return eligible.filter { !isChinese($0) }
  }

  /// An exact Chinese reading/phrase keeps its position unless an earlier
  /// configured Latin language independently recognizes the entire word.
  /// If Chinese evidence is only fuzzy, every selected Latin language may
  /// provide the stronger exact-word evidence.
  static func latinCodesForMixedEvidence(_ preferred: [String], exactChinese: Bool) -> [String] {
    let codes = typingCodes(preferred)
    let eligible = exactChinese ? Array(codes.prefix { $0 != "yue" && $0 != "zh" }) : codes
    return eligible.filter { $0 != "yue" && $0 != "zh" }
  }

  static func boosts(_ preferred: [String]) -> [String: Int] {
    Dictionary(uniqueKeysWithValues: self.ordered(preferred).enumerated().map {
      ($0.element, max(0, 6 - $0.offset) * 3)
    })
  }

  static func boost(for language: String, preferred: [String]) -> Int {
    self.boosts(preferred)[self.code(language)] ?? 0
  }

  static func moving(_ values: [String], offsets: IndexSet, to destination: Int) -> [String] {
    let valid = offsets.filter { values.indices.contains($0) }
    let moved = valid.map { values[$0] }
    var remaining = values.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    let insertion = max(0, min(remaining.count, destination - valid.filter { $0 < destination }.count))
    remaining.insert(contentsOf: moved, at: insertion)
    return remaining
  }
}
