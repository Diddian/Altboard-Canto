import Foundation

struct CantoneseNgramPiece: Equatable {
  let text: String
  let romanization: String
}

enum CantoneseNgramDecoder {
  private struct Route {
    var text: String
    var romanization: String
    var chunks: Int
    var score: Double
  }

  static func decode(
    _ spelling: String,
    limit: Int = 8,
    choices: (String) -> [CantoneseNgramPiece],
    frequency: (String) -> Int,
    wordFrequency: (String) -> Int
  ) -> [CantoneseNgramPiece] {
    let source = spelling.lowercased()
    guard (4...48).contains(source.count),
          source.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }
    let characters = Array(source)
    let width = characters.count
    let beamWidth = 7
    let maxChunks = 7
    var beams = Array(repeating: [Route](), count: width + 1)
    beams[0] = [Route(text: "", romanization: "", chunks: 0, score: 0)]
    var probes = 0
    var cachedChoices = [String: [CantoneseNgramPiece]]()
    var cachedFrequencies = [String: Double]()
    var cachedWords = [String: Double]()

    func gramScore(_ gram: String) -> Double {
      if let cached = cachedFrequencies[gram] { return cached }
      let value = log1p(Double(max(0, frequency(gram))))
      cachedFrequencies[gram] = value
      return value
    }

    func wordScore(_ word: String) -> Double {
      if let cached = cachedWords[word] { return cached }
      let value = log1p(Double(max(0, wordFrequency(word))))
      cachedWords[word] = value
      return value
    }

    func additionScore(_ prior: String, _ next: String) -> Double {
      var last = Array(prior.suffix(2))
      var score = 0.0
      for character in next {
        let current = String(character)
        score += 0.06 * gramScore(current)
        if let previous = last.last {
          score += 1.10 * gramScore(String(previous) + current)
        }
        if last.count == 2 {
          score += 1.45 * gramScore(String(last[0]) + String(last[1]) + current)
        }
        last.append(character)
        if last.count > 2 { last.removeFirst() }
      }
      return score
    }

    func better(_ lhs: Route, _ rhs: Route) -> Bool {
      if lhs.score != rhs.score { return lhs.score > rhs.score }
      if lhs.chunks != rhs.chunks { return lhs.chunks < rhs.chunks }
      if lhs.text != rhs.text { return lhs.text < rhs.text }
      return lhs.romanization < rhs.romanization
    }

    for start in 0..<width where !beams[start].isEmpty {
      let upper = min(width, start + 14)
      for end in (start + 1)...upper {
        let length = end - start
        if length == 1 && characters[start] != "m" { continue }
        if probes >= 88 { break }
        let code = String(characters[start..<end])
        let entries: [CantoneseNgramPiece]
        if let cached = cachedChoices[code] {
          entries = cached
        } else {
          probes += 1
          entries = Array(choices(code).prefix(5))
          cachedChoices[code] = entries
        }
        guard !entries.isEmpty else { continue }
        for route in beams[start] where route.chunks < maxChunks {
          for piece in entries where (1...5).contains(piece.text.count) {
            let extra = additionScore(route.text, piece.text)
              + 0.55 * wordScore(piece.text) - 1.7
            let newRoute = Route(
              text: route.text + piece.text,
              romanization: route.romanization.isEmpty
                ? piece.romanization : route.romanization + " " + piece.romanization,
              chunks: route.chunks + 1,
              score: route.score + extra
            )
            beams[end].append(newRoute)
          }
        }
        if beams[end].count > beamWidth {
          beams[end].sort(by: better)
          beams[end] = Array(beams[end].prefix(beamWidth))
        }
      }
    }

    var seen = Set<String>()
    return beams[width]
      .filter { $0.chunks >= 2 && $0.text.count >= 2 }
      .sorted(by: better)
      .compactMap { route in
        guard seen.insert(route.text).inserted else { return nil }
        return CantoneseNgramPiece(text: route.text, romanization: route.romanization)
      }
      .prefix(max(1, min(16, limit)))
      .map { $0 }
  }
}

extension CantoneseNgramDecoder {
  /// An attested code edge. The romanization is always canonical, never the
  /// user's arbitrary spelling. Aliases may cover a word or one syllable.
  struct MixedPiece {
    let text: String
    let romanization: String
    let penalty: Double
    let imported: Bool
    var contextOnly = false
    var shorthand = false
    var reviewedPhrase = false
    var expressive = false
    var leftover = ""
    var normalizedCode = ""
    var formalTier: Int? = nil
  }

  struct MixedResult {
    let text: String
    let romanization: String
    let hasLiteral: Bool
    let imported: Bool
    let leftoverText: String
    let unrecognizedCount: Int
  }

  private struct MixedRoute {
    var text = ""
    var leftoverText = ""
    var readings = [String]()
    var tail = [String]()
    var tailReadings = [String]()
    var score = 0.0
    var pieces = 0
    var chinese = 0
    var literals = 0
    var imported = false
    var lastWasLiteral = false
    var expressive = false
    var previousCode = ""
    var previousWord = ""
    var unrecognized = 0
    var lastWasUnknown = false
  }

  /// A bounded graph over verified pronunciation choices. A space is a real
  /// input boundary, not a string to discard. Compact spelling also works by
  /// probing bounded edges. No alias combinations are stored/materialized.
  static func decodeMixed(
    _ raw: String, limit: Int = 12,
    choices: (String) -> [MixedPiece],
    frequency: (String) -> Int,
    wordFrequency: (String) -> Int,
    isLexical: (String, String) -> Bool,
    recognizesLatin: (String) -> Bool = { _ in false },
    expressive: Bool = false, repeatExpressive: Bool = false,
    mayHaveChoice: (String) -> Bool = { _ in true }, allowUnknown: Bool = false
  ) -> [MixedResult] {
    let longContext = raw.count > 96
    // The short route remains byte-for-byte unchanged. Longer input uses a
    // narrower rolling lattice, strict lexical-key prefilter and independent
    // budgets rather than simply expanding the old beam.
    guard (2...256).contains(raw.count), !longContext || !expressive, raw.allSatisfy({
      $0.isASCII && ($0.isLetter || $0 == " ")
    }) else { return [] }
    let tokens = raw.split(separator: " ").map(String.init)
    let spaced = tokens.count > 1
    guard !tokens.isEmpty, tokens.count <= (longContext ? 64 : 24),
          !raw.hasPrefix(" "), !raw.hasSuffix(" "), !raw.contains("  ") else { return [] }
    let units = spaced ? tokens : raw.map(String.init)
    let n = units.count
    let width = longContext ? (allowUnknown ? 3 : raw.count <= 144 ? 5 : raw.count <= 192 ? 4 : 3) : (spaced ? 12 : 10)
    let maxChinese = longContext ? 112 : 32
    let maxEdges = longContext ? 560 : 240
    let choiceLimit = longContext ? (allowUnknown ? 5 : raw.count <= 144 ? 7 : raw.count <= 192 ? 6 : 4) : 14
    let maxLongTransitions = allowUnknown ? 12_000 : 24_000
    var transitions = 0
    var beams = Array(repeating: [MixedRoute](), count: n + 1)
    beams[0] = [MixedRoute()]
    var choiceCache = [String: [MixedPiece]]()
    var grams = [String: Double]()
    var words = [String: Double]()
    var attested = [String: Bool]()
    var probes = 0

    func gram(_ value: String) -> Double {
      if let cached = grams[value] { return cached }
      let score = log1p(Double(max(0, frequency(value))))
      grams[value] = score
      return score
    }
    func word(_ value: String) -> Double {
      if let cached = words[value] { return cached }
      let score = log1p(Double(max(0, wordFrequency(value))))
      words[value] = score
      return score
    }
    func lexical(_ chars: [String], _ readings: [String]) -> Bool {
      let value = chars.joined()
      let canonical = readings.joined(separator: " ")
      let key = value + "|" + canonical
      if let cached = attested[key] { return cached }
      // A hard ceiling also bounds SQLite work on adversarial ambiguous runs.
      guard attested.count < 180 else { return false }
      let present = isLexical(value, canonical)
      attested[key] = present
      return present
    }
    func better(_ a: MixedRoute, _ b: MixedRoute) -> Bool {
      if a.score != b.score { return a.score > b.score }
      if a.literals != b.literals { return a.literals < b.literals }
      if a.pieces != b.pieces { return a.pieces < b.pieces }
      if a.text != b.text { return a.text < b.text }
      return a.readings.lexicographicallyPrecedes(b.readings)
    }
    func trim(_ routes: [MixedRoute]) -> [MixedRoute] {
      var seen = Set<String>()
      return routes.sorted(by: better).filter {
        seen.insert($0.text + "|" + $0.readings.joined(separator: " ")).inserted
      }.prefix(width).map { $0 }
    }
    func lookup(_ code: String) -> [MixedPiece] {
      if let cached = choiceCache[code] { return cached }
      guard probes < maxEdges, !longContext || mayHaveChoice(code) else { return [] }
      probes += 1
      let values = Array(choices(code).filter { !$0.shorthand || $0.contextOnly || (expressive && $0.reviewedPhrase) }.prefix(choiceLimit))
      choiceCache[code] = values
      return values
    }
    func append(_ piece: MixedPiece, to prior: MixedRoute, edgeRank: Int, code: String) -> MixedRoute? {
      if longContext {
        transitions += 1
        guard transitions <= maxLongTransitions else { return nil }
      }
      let chars = piece.text.map(String.init)
      let readings = piece.romanization.split(separator: " ").map(String.init)
      guard !chars.isEmpty, chars.count == readings.count,
            chars.count + prior.chinese <= maxChinese,
            chars.allSatisfy({ $0.unicodeScalars.allSatisfy { scalar in
              (0x3400...0x9fff).contains(scalar.value) || (0x20000...0x323af).contains(scalar.value)
            }}), readings.allSatisfy({ reading in
              reading.last.map { "123456".contains($0) } == true && reading.dropLast().allSatisfy { $0.isASCII && $0.isLetter }
            }) else { return nil }
      var out = prior
      if out.lastWasLiteral { out.text += " "; out.leftoverText += " " }
      out.text += piece.text
      out.leftoverText += piece.leftover.isEmpty ? piece.text : piece.leftover
      out.lastWasLiteral = false
      out.lastWasUnknown = false
      out.readings += readings
      out.chinese += chars.count
      out.imported = out.imported || piece.imported
      out.expressive = out.expressive || piece.expressive
      out.pieces += 1
      if piece.reviewedPhrase { out.score += 22.0 }
      if piece.expressive { out.score += 30.0 + (spaced ? 0 : 11.0 * Double(max(0, chars.count - 1))) }
      out.score -= piece.penalty + (expressive ? 2.8 : longContext ? 1.8 : 0.80) * log1p(Double(edgeRank)) + 1.3 + (spaced ? 0.0 : 11.0 * Double(chars.count))
      let currentCode = piece.normalizedCode.isEmpty ? code : piece.normalizedCode
      if (expressive || longContext) && !prior.previousCode.isEmpty && currentCode.count + prior.previousCode.count <= 14 {
        // Join only actual reviewed short lexical aliases. This is general
        // source-backed context, not a table of expected full sentences.
        let joined = prior.previousCode + currentCode
        if lookup(joined).contains(where: { $0.reviewedPhrase && $0.text == prior.previousWord + piece.text }) {
          out.score += 18.0
        }
      }
      out.previousCode = currentCode
      out.previousWord = piece.text
      for (character, reading) in zip(chars, readings) {
        out.score += 0.35 * gram(character) + 0.12 * word(character)
        out.tail.append(character)
        out.tailReadings.append(reading)
        if out.tail.count > 3 { out.tail.removeFirst(); out.tailReadings.removeFirst() }
        if out.tail.count >= 2 {
          let chars2 = Array(out.tail.suffix(2)), readings2 = Array(out.tailReadings.suffix(2))
          let value = chars2.joined()
          out.score += 0.95 * gram(value) + 0.22 * word(value)
          if (spaced || longContext) && lexical(chars2, readings2) { out.score += longContext ? 5.0 : 2.45 }
        }
        if out.tail.count == 3 {
          let value = out.tail.joined()
          out.score += 1.30 * gram(value) + 0.35 * word(value)
          if (spaced || longContext) && lexical(out.tail, out.tailReadings) { out.score += longContext ? 3.0 : 1.7 }
        }
      }
      return out
    }
    func appendLiteral(_ token: String, to prior: MixedRoute, certain: Bool) -> MixedRoute {
      var out = prior
      if !out.text.isEmpty { out.text += " "; out.leftoverText += " " }
      out.text += token
      out.leftoverText += token
      out.lastWasLiteral = true
      out.lastWasUnknown = false
      out.literals += 1
      out.pieces += 1
      out.tail.removeAll(keepingCapacity: true)
      out.tailReadings.removeAll(keepingCapacity: true)
      out.previousCode = ""; out.previousWord = ""
      out.score -= certain ? 0.2 : 5.0
      return out
    }
    func appendUnknown(_ token: String, to prior: MixedRoute) -> MixedRoute? {
      // Only a small bounded fraction may remain unrecognized. Never infer
      // or discard a missing Latin fragment. The candidate stays explicit.
      guard prior.unrecognized < min(24, max(4, raw.count / 5)) else { return nil }
      var out = prior
      if !out.text.isEmpty && !out.lastWasUnknown { out.text += " "; out.leftoverText += " " }
      out.text += token
      out.leftoverText += token
      out.unrecognized += token.count
      out.literals += out.lastWasUnknown ? 0 : 1
      out.lastWasLiteral = true
      out.lastWasUnknown = true
      out.pieces += 1
      out.tail.removeAll(keepingCapacity: true)
      out.tailReadings.removeAll(keepingCapacity: true)
      out.previousCode = ""; out.previousWord = ""
      out.score -= 24.0
      return out
    }
    func expressivePieces(_ code: String) -> [MixedPiece] {
      guard expressive else { return [] }
      let expansions = CantoneseExpressiveTyping.expansions(
        for: code, isAttested: { !lookup($0).isEmpty }, recognizesLatin: recognizesLatin)
      var result = [MixedPiece]()
      for expansion in expansions {
        let options = lookup(expansion.code)
        if expansion.repetitions > 1 {
          // Explicit owner examples are lexical preferences only; the chosen
          // Han character must actually exist in the exact alias lookup.
          let preferred = ["diu": "屌", "ha": "哈", "hei": "嘻", "wor": "喎",
                           "dak": "得", "duck": "得", "ma": "嘛", "maa": "嘛", "wa": "嘩", "waa": "嘩",
                           "gum": "咁", "ho": "呵", "hor": "呵", "chi": "痴", "sin": "線"][expansion.code]
          let singles = options.filter { $0.text.count == 1 }
          let chosen = preferred.flatMap { value in singles.first { $0.text == value } }
          let alternatives = ([chosen].compactMap { $0 } + singles.filter { $0.text != chosen?.text }).prefix(5)
          for (index, option) in alternatives.enumerated() {
            let count = repeatExpressive || expansion.laughter || expansion.wholeUnit ? expansion.repetitions : 1
            result.append(.init(text: String(repeating: option.text, count: count),
              romanization: Array(repeating: option.romanization, count: count).joined(separator: " "),
              penalty: option.penalty + Double(index) * 4.0 - (chosen != nil && index == 0 ? 13.0 : 0), imported: true, expressive: true,
              leftover: expansion.laughter || expansion.wholeUnit || expansion.leftover.isEmpty ? "" : option.text + expansion.leftover,
              normalizedCode: expansion.code))
          }
        } else {
          result += options.prefix(5).map { option in
            var value = option
            value.expressive = true
            value.normalizedCode = expansion.code
            return value
          }
        }
      }
      return result
    }
    for start in 0..<n where !beams[start].isEmpty {
      if Task.isCancelled { return [] }
      beams[start] = trim(beams[start])
      let current = beams[start]
      // Once expanded, this frontier can never be visited again. Keep only
      // the bounded lookahead's active paths and their last three readings.
      if longContext { beams[start].removeAll(keepingCapacity: false) }
      let upper = min(n, start + (spaced ? 3 : (expressive ? 48 : 9)))
      for end in (start + 1)...upper {
        let source = units[start..<end].joined()
        let code = source.lowercased()
        let protected = code == "ff" || code == "gg"
        // A long compact edge is allowed only at an actual repeated run/laugh
        // ending. Never enumerate general longer syllable combinations.
        let longEdge = !spaced && code.count > 9
        if longEdge && (!expressive || !CantoneseExpressiveTyping.hasExpressiveShape(code)) { continue }
        let splitRun = expressive && !spaced && end < n && units[end-1] == units[end]
        // A tripled (or longer) sound belongs to one expressive edge. Do
        // not let another ordinary edge consume its middle and manufacture
        // extra syllables. Canonical doubles remain unaffected.
        let longSplitRun = splitRun && ((end >= 2 && units[end-2] == units[end])
          || (end + 1 < n && units[end+1] == units[end]))
        if longSplitRun || (longEdge && splitRun) { continue }
        let containsProtected = spaced && units[start..<end].contains { ["ff", "gg"].contains($0.lowercased()) }
        let invalidCompactSingle = !spaced && code.count == 1 && !["m","g","a","d"].contains(code)
        let rawEntries = protected || containsProtected || code.count > 14 || invalidCompactSingle ? [] : lookup(code)
        var entries = rawEntries.filter { piece in
          if spaced && end - start > 1 { return piece.text.count == end - start }
          if spaced && piece.text.count > 1 { return piece.contextOnly || (expressive && piece.reviewedPhrase) }
          return true
        }
        if expressive && !protected && !containsProtected && !splitRun && (!spaced || end == start + 1) {
          let normalized = expressivePieces(code)
          entries += normalized
          // A single space-delimited token may itself contain a compact
          // Cantonese phrase (e.g. mghaiamaaaaa). Reuse the same bounded
          // compact graph, never crossing another token or host boundary.
          if spaced && normalized.isEmpty && CantoneseExpressiveTyping.hasExpressiveShape(code) {
            let nested = decodeMixed(code, limit: 6, choices: choices, frequency: frequency,
              wordFrequency: wordFrequency, isLexical: isLexical, recognizesLatin: recognizesLatin,
              expressive: true, repeatExpressive: repeatExpressive)
            entries += nested.filter { !$0.hasLiteral }.map {
              .init(text: $0.text, romanization: $0.romanization, penalty: 0, imported: true, expressive: true, leftover: $0.leftoverText)
            }
          }
        }
        for prior in current {
          if longContext && !spaced && code.count >= 3 && !mayHaveChoice(code) && recognizesLatin(source) {
            beams[end].append(appendLiteral(source, to: prior, certain: true))
          }
          if longContext && allowUnknown && !spaced && end == start + 1,
             let unknown = appendUnknown(source, to: prior) {
            beams[end].append(unknown)
          }
          for (index, piece) in entries.enumerated() {
            if let out = append(piece, to: prior, edgeRank: index, code: code) { beams[end].append(out) }
          }
          if spaced && end == start + 1 {
            // English-like syllables can also be genuine English. Keep the
            // literal candidate when known, or when a whole token has no
            // attested conversion; a partial result is always explicit only.
            let known = recognizesLatin(source) || protected
            if known || (entries.isEmpty && source.count >= 3) {
              beams[end].append(appendLiteral(source, to: prior, certain: known))
            }
          }
        }
        if beams[end].count > width * 3 { beams[end] = trim(beams[end]) }
      }
    }
    var seen = Set<String>()
    return trim(beams[n]).filter { route in
      (expressive ? route.expressive && route.chinese >= 1 : route.chinese >= 2 && (route.pieces >= 2 || spaced)) &&
      (spaced ? route.chinese >= route.literals : (longContext || route.imported)) && seen.insert(route.text).inserted
    }.prefix(max(1, min(16, limit))).map { route in
      MixedResult(text: route.text,
                  romanization: route.literals == 0 ? route.readings.joined(separator: " ") : "",
                  hasLiteral: route.literals > 0, imported: route.imported, leftoverText: route.leftoverText, unrecognizedCount: route.unrecognized)
    }
  }
}
