import Foundation

/// Candidate-only handling of elongated informal Roman spelling.
/// This policy neither changes composition nor guesses an unattested reading.
/// Callers keep the ordinary decoding route and the untouched literal available.
enum CantoneseExpressiveTyping {
  struct Expansion: Equatable {
    /// An exact attested compact alias, not a guessed phonetic reading.
    let code: String
    /// Repeat only the proven single-character candidate, never a whole phrase.
    let repetitions: Int
    var leftover = ""
    var laughter = false
    var wholeUnit = false
  }

  static let maximumInputLength = 48
  static let maximumCodeLength = 24
  static let maximumRepetitions = 16
  private static let maximumVowelRuns = 3
  private static let vowels = Set("aeiou")

  /// For the candidate bar only. Insertion must use the original raw text.
  static func literalTitle(_ raw: String) -> String {
    "“" + raw + "”"
  }

  static func hasExpressiveShape(_ raw: String) -> Bool {
    let chars = Array(raw.lowercased())
    guard chars.count >= 4, chars.count <= 96 else { return false }
    if raw.lowercased().contains("haha") || raw.lowercased().contains("hehe") { return true }
    if repeatedUnit(raw.lowercased()) != nil { return true }
    if raw.lowercased().contains("diuu") || raw.lowercased().contains("yiuu")
       || raw.lowercased().contains("worr") || raw.lowercased().contains("dukk")
       || raw.lowercased().contains("dakk") || raw.lowercased().contains("duckk") { return true }
    for i in 2..<chars.count where chars[i] == chars[i-1] && chars[i] == chars[i-2] { return true }
    return false
  }

  private static func repeatedUnit(_ raw: String) -> (String, Int)? {
    let chars = Array(raw)
    guard chars.count >= 4 else { return nil }
    for width in 2...min(6, chars.count / 2) {
      let unit = String(chars.prefix(width))
      guard Set(unit).count > 1 else { continue }
      var offset = width
      while offset + width <= chars.count && String(chars[offset..<(offset+width)]) == unit { offset += width }
      let count = offset / width
      if count >= 2 && offset == chars.count { return (unit, count) }
      if count >= 3 && String(chars.dropFirst(offset)) == unit.dropFirst() { return (unit, count+1) }
    }
    return nil
  }

  static func isProtectedLatin(_ raw: String, recognizesLatin: (String) -> Bool) -> Bool {
    let lower = raw.lowercased(), chars = Array(lower)
    let protected = Set(["so","no","yes","yeah","wow","please","nice","cool","good","love","hello","hey",
                         "okay","ok","really","what","why","who","you","see","too","to","go"])
    let one = String(chars.enumerated().filter { i,c in i == 0 || chars[i-1] != c }.map(\.element))
    let two = String(chars.enumerated().filter { i,c in i < 2 || chars[i-1] != c || chars[i-2] != c }.map(\.element))
    return ["ff","gg"].contains(lower) || [lower,one,two].contains { protected.contains($0) || recognizesLatin($0) }
  }

  /// All returned codes must be confirmed by an exact lexical lookup.
  /// Unknown spellings and protected Latin words produce no expressive candidates.
  /// The original input remains unchanged even when multiple alternatives exist.
  static func expansions(
    for token: String,
    isAttested: (String) -> Bool,
    recognizesLatin: (String) -> Bool = { _ in false }
  ) -> [Expansion] {
    guard (3...maximumInputLength).contains(token.utf8.count),
          token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
    else { return [] }
    let raw = token.lowercased()
    if isProtectedLatin(raw, recognizesLatin: recognizesLatin) { return [] }
    let chars = Array(raw)
    // Laughter is a sound-unit repetition. The English-like he is mapped to
    // attested hei only to express 嘻; ordinary he remains untouched.
    if let repeated = repeatedUnit(raw), repeated.1 <= maximumRepetitions {
      let code = repeated.0 == "he" ? "hei" : repeated.0
      if isAttested(code) {
        return [.init(code: code, repetitions: repeated.1,
                      leftover: String(raw.dropFirst(repeated.0.count)),
                      laughter: ["ha","he"].contains(repeated.0), wholeUnit: true)]
      }
    }
    // Hesitant laughter may have elongated h or a between complete units.
    var cursor = 0, laughs = 0
    while cursor < chars.count && chars[cursor] == "h" {
      while cursor < chars.count && chars[cursor] == "h" { cursor += 1 }
      let start = cursor
      while cursor < chars.count && chars[cursor] == "a" { cursor += 1 }
      if start == cursor { break }
      laughs += 1
    }
    if cursor == chars.count && laughs >= 2 && laughs <= maximumRepetitions,
       chars.last == "a", isAttested("ha") {
      return [.init(code: "ha", repetitions: laughs, laughter: true)]
    }

    // Ordinary exact aliases retain their normal canonical length. Only
    // shorten actual repeated runs to verified shorter aliases.
    guard !isAttested(raw) else { return [] }
    var runs: [(Character, Int)] = []
    for char in chars {
      if let last = runs.last, last.0 == char { runs[runs.count-1].1 += 1 }
      else { runs.append((char,1)) }
    }
    let longRuns = runs.filter { $0.1 >= 3 }
    guard longRuns.count <= maximumVowelRuns, runs.allSatisfy({ $0.1 <= maximumRepetitions }) else { return [] }
    // Two repeated letters can be expressive only if the exact shorter
    // alias exists and the observed doubled form does not.
    let mayShrink = runs.contains { $0.1 >= 2 }
    guard mayShrink else { return [] }
    var candidates = [(String, String, Int)]([("", "", 0)])
    for (char,count) in runs {
      let sizes = count >= 2 ? Array(1...min(2,count)).reversed() : [1].reversed()
      candidates = candidates.flatMap { prefix, leftover, extra in
        sizes.compactMap { size in
          let code = prefix + String(repeating: String(char), count: size)
          let remainder = leftover + String(repeating: String(char), count: count-size)
          return code.count <= maximumCodeLength ? (code,remainder,extra+count-size) : nil
        }
      }
      if candidates.count > 16 { return [] }
    }
    // The owner explicitly identifies elongated duk as 得 rather than the
    // competing ordinary reading 讀. Apply only to the noncanonical extension.
    let ordered = candidates.filter { $0.2 > 0 }.sorted { $0.2 < $1.2 }
    var result = [Expansion]()
    for (code,leftover,extra) in ordered where extra + 1 <= maximumRepetitions {
      let normalized = code == "duk" ? "dak" : code
      guard !isProtectedLatin(normalized, recognizesLatin: recognizesLatin), isAttested(normalized) else { continue }
      if result.contains(where: { $0.code == normalized }) { continue }
      result.append(.init(code: normalized, repetitions: extra+1, leftover: leftover))
    }
    return Array(result.prefix(4))
  }
}
