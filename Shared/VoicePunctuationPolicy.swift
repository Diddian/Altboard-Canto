import Foundation

enum VoicePunctuationPolicy {
  static func render(_ text: String, enabled: Bool) -> String {
    guard !enabled else { return text }
    var result = ""
    result.reserveCapacity(text.utf8.count)
    var pendingSpace = false
    let scalars = text.unicodeScalars
    var previous: Unicode.Scalar?
    var position = scalars.startIndex
    while position < scalars.endIndex {
      let scalar = scalars[position]
      let nextPosition = scalars.index(after: position)
      let following = nextPosition < scalars.endIndex ? scalars[nextPosition] : nil
      let innerApostrophe = (scalar == "'" || scalar == "’")
        && previous.map { CharacterSet.letters.contains($0) } == true
        && following.map { CharacterSet.letters.contains($0) } == true
      let numberSeparator = (scalar == "." || scalar == ",")
        && previous.map { CharacterSet.decimalDigits.contains($0) } == true
        && following.map { CharacterSet.decimalDigits.contains($0) } == true
      if innerApostrophe || numberSeparator {
        if pendingSpace { result.append(" "); pendingSpace = false }
        result.append(String(scalar))
      } else if CharacterSet.punctuationCharacters.contains(scalar)
        || CharacterSet.whitespacesAndNewlines.contains(scalar) {
        if !result.isEmpty { pendingSpace = true }
      } else {
        if pendingSpace { result.append(" "); pendingSpace = false }
        result.append(String(scalar))
      }
      previous = scalar
      position = nextPosition
    }
    return result
  }

  static let selectableLanguages = ["yue", "en", "de", "zh-hant", "zh-hans"]

  /// Optional overrides are intentionally not migrated until the person changes
  /// a language or selects the explicit Cantonese-only preset.
  static func decodeOverrides(_ raw: String?) -> Set<String>? {
    guard let raw else { return nil }
    return Set(raw.split(separator: ",").map(String.init)).intersection(selectableLanguages)
  }

  static func encodeOverrides(_ languages: Set<String>) -> String {
    languages.intersection(selectableLanguages).sorted().joined(separator: ",")
  }

  static func language(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let code = raw.lowercased().replacingOccurrences(of: "_", with: "-")
    let parts = code.split(separator: "-")
    switch parts.first {
    case "yue": return "yue"
    case "en": return "en"
    case "de": return "de"
    case "zh", "cmn":
      if parts.contains("hans") || parts.contains("cn") || parts.contains("sg") { return "zh-hans" }
      if parts.contains("hant") || parts.contains("tw") || parts.contains("hk") || parts.contains("mo") { return "zh-hant" }
      return nil
    default: return nil
    }
  }

  static func outputLanguage(target: String, customLanguage: String, originalLanguage: String?) -> String? {
    switch target {
    case "original": return language(originalLanguage)
    case "cantonese": return "yue"
    case "english": return "en"
    case "german": return "de"
    case "traditionalChinese": return "zh-hant"
    case "custom": return language(customLanguage)
    default: return nil
    }
  }

  static func originalLanguage(preferred: [String], knownCantonese: Bool, hint: String?) -> String? {
    if preferred.count == 1 { return language(hint ?? preferred.first) }
    // A real source can mix Cantonese and Latin words. Distinguish Han
    // competitors rather than inferring Cantonese from Traditional glyphs.
    let otherHan = preferred.contains {
      let base = $0.lowercased().replacingOccurrences(of: "_", with: "-").split(separator: "-").first
      return ["zh", "cmn", "ja"].contains(base.map(String.init) ?? "")
    }
    if knownCantonese, !otherHan, preferred.contains(where: { language($0) == "yue" }) { return "yue" }
    return nil
  }

  /// Legacy off retains its previous stored behavior. Once per-language
  /// settings are explicitly chosen, only selected-language sentence marks
  /// are replaced. Ambiguous source language, other scripts and links stay as typed.
  static func render(_ text: String, enabled: Bool, overrides: Set<String>?, language: String?) -> String {
    guard let overrides else { return render(text, enabled: enabled) }
    guard let language = self.language(language), overrides.contains(language) else { return text }
    let hanLanguage = ["yue", "zh-hant", "zh-hans"].contains(language)
    let chars = Array(text)
    guard !chars.isEmpty else { return text }
    let ns = text as NSString
    let protected = (try? NSRegularExpression(pattern: #"(?i)(?:https?://|www\.)[^\s，。！？；：、…「」『』]+|[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#))?
      .matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range) ?? []
    var linkIndex = 0
    var offset = 0
    let offsets = chars.map { value -> Int in defer { offset += String(value).utf16.count }; return offset }
    func isHan(_ character: Character?) -> Bool {
      guard let character, let first = character.unicodeScalars.first else { return false }
      return [0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF].contains { $0.contains(Int(first.value)) }
    }
    func isProtected(_ i: Int) -> Bool {
      while linkIndex < protected.count, NSMaxRange(protected[linkIndex]) <= offsets[i] { linkIndex += 1 }
      return linkIndex < protected.count && NSLocationInRange(offsets[i], protected[linkIndex])
    }
    let hanMarks = "，。！？；：、…"
    let latinMarks = ",.!?;:"
    func content(_ character: Character) -> Bool {
      !character.isWhitespace && !latinMarks.contains(character) && !hanMarks.contains(character)
    }
    // Linear nearest-script classification, even for long punctuation runs.
    var preceding = Array<Character?>(repeating: nil, count: chars.count)
    var following = preceding
    var nearest: Character?
    for i in chars.indices {
      if chars[i].isNewline { nearest = nil }
      preceding[i] = nearest
      if content(chars[i]) { nearest = chars[i] }
    }
    nearest = nil
    for i in chars.indices.reversed() {
      if chars[i].isNewline { nearest = nil }
      following[i] = nearest
      if content(chars[i]) { nearest = chars[i] }
    }
    func removable(_ i: Int) -> Bool {
      let mark = chars[i]
      guard !isProtected(i) else { return false }
      let before = i > 0 ? chars[i - 1] : nil
      let after = i + 1 < chars.count ? chars[i + 1] : nil
      if (mark == "." || mark == "," || mark == ":"), before?.isNumber == true, after?.isNumber == true { return false }
      if hanLanguage {
        // CJK punctuation explicitly belongs to Han prose. ASCII marks
        // are removable only beside Han text, including runs of punctuation.
        if hanMarks.contains(mark) { return true }
        guard latinMarks.contains(mark) else { return false }
        let left = preceding[i], right = following[i]
        // A Latin word before a mark owns its punctuation even if Han follows.
        return isHan(left) || (left == nil && isHan(right))
      }
      return latinMarks.contains(mark) && !isHan(preceding[i]) && !isHan(following[i])
    }
    var out = ""
    var pending = false
    for i in chars.indices {
      let ch = chars[i]
      if removable(i) {
        while out.last == " " { out.removeLast() }
        pending = true
      } else if pending && ch == " " {
        continue
      } else {
        if pending && !out.isEmpty && out.last?.isWhitespace == false && !ch.isWhitespace { out.append(" ") }
        pending = false
        out.append(ch)
      }
    }
    return out
  }
}
