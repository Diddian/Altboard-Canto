import Foundation

extension LatinWordSuggestionPolicy {
  struct CorrectionCandidate {
    let text: String
    let language: String
    let evidence: Int
    let contextEvidence: Int

    init(text: String, language: String, evidence: Int, contextEvidence: Int = 0) {
      self.text = text
      self.language = language
      self.evidence = evidence
      self.contextEvidence = min(180, max(0, contextEvidence))
    }
  }

  struct RankedCorrection {
    let candidate: CorrectionCandidate
    let cost: Int
    let score: Int
  }

  struct TypingGeometry {
    private var centers = [Character: (Double, Double)]()

    init(rows: [[String]]) {
      let offsets = [0.0, 0.45, 1.5]
      for (row, keys) in rows.enumerated() {
        for (column, key) in keys.enumerated() {
          guard let letter = key.lowercased().first else { continue }
          centers[letter] = (Double(column) + offsets[min(row, 2)], Double(row))
        }
      }
    }

    func neighbors(of key: Character) -> [Character] {
      guard let a = centers[key] else { return [] }
      return centers.keys.filter { other in
        guard other != key, let b = centers[other] else { return false }
        return hypot(a.0 - b.0, a.1 - b.1) <= 1.5
      }.sorted()
    }

    func substitution(_ a: Character, _ b: Character) -> Int {
      if a == b { return 0 }
      if (!a.isASCII || !b.isASCII), String(a).folding(options: .diacriticInsensitive, locale: nil)
          == String(b).folding(options: .diacriticInsensitive, locale: nil) { return 45 }
      if let p = centers[a], let q = centers[b], hypot(p.0-q.0, p.1-q.1) <= 1.5 {
        return 65
      }
      return 100
    }
  }

  // Weighted optimal-string-alignment distance, including omitted spaces.
  // The narrow band and input limits bound work even for long compounds.
  static func typoCost(_ typed: String, _ replacement: String,
                       geometry: TypingGeometry) -> Int? {
    let input = typed.lowercased().replacingOccurrences(of: "’", with: "'")
    let normalized = replacement.lowercased().replacingOccurrences(of: "’", with: "'")
    let parts = normalized.split(separator: " ")
    guard (2...32).contains(input.count), (1...3).contains(parts.count),
          parts.joined(separator: " ") == normalized,
          parts.allSatisfy({ part in
            part.allSatisfy { isLatinCorrectionLetter($0) || $0 == "'" }
          }), input.allSatisfy({ isLatinCorrectionLetter($0) || $0 == "'" }) else { return nil }
    let a = Array(input), b = Array(parts.joined())
    guard abs(a.count - b.count) <= 3, !b.isEmpty, b.count <= 35 else { return nil }
    let spaceCost = (parts.count - 1) * 45
    let unreachable = 10_000
    var older = [Int](repeating: unreachable, count: b.count + 1)
    var previous = Array(0...b.count).map { $0 * 80 }
    for i in 1...a.count {
      var current = [Int](repeating: unreachable, count: b.count + 1)
      current[0] = i * 80
      let lower = max(1, i - 4), upper = min(b.count, i + 4)
      if lower <= upper {
        for j in lower...upper {
          let deletion = i > 1 && a[i-1] == a[i-2] ? 45 : 80
          let insertion = j > 1 && b[j-1] == b[j-2] ? 55 : 80
          current[j] = min(previous[j] + deletion, current[j-1] + insertion,
                           previous[j-1] + geometry.substitution(a[i-1], b[j-1]))
          if i > 1 && j > 1 && a[i-1] == b[j-2] && a[i-2] == b[j-1] {
            current[j] = min(current[j], older[j-2] + 65)
          }
        }
      }
      older = previous
      previous = current
    }
    return previous[b.count] + spaceCost
  }

  private static func isLatinCorrectionLetter(_ character: Character) -> Bool {
    character.isLetter && character.unicodeScalars.allSatisfy { scalar in
      (0x0041...0x024F).contains(scalar.value) || (0x0300...0x036F).contains(scalar.value)
    }
  }

  static func corpusEvidence(_ frequency: Int64) -> Int {
    min(64, Int(log10(Double(max(1, frequency))) * 6))
  }

  static func reliableBoundaryWord(frequency: Int64, topFrequency: Int64) -> Bool {
    frequency >= max(1, topFrequency / 50_000)
  }

  static func rankCorrections(for typed: String, candidates: [CorrectionCandidate],
                              geometry: TypingGeometry, limit: Int = 12,
                              allowRecovery: Bool = false) -> [RankedCorrection] {
    guard (3...32).contains(typed.count), limit > 0 else { return [] }
    let ordinaryLimit = typed.count < 5 ? 165 : (typed.count < 9 ? 220 : 285)
    let maxCost = allowRecovery && typed.count >= 5
      ? max(ordinaryLimit, min(480, typed.count * 55)) : ordinaryLimit
    let normalizedInput = typed.lowercased().replacingOccurrences(of: "’", with: "'")
    var best = [String: RankedCorrection]()
    for candidate in candidates {
      let key = candidate.text.lowercased().replacingOccurrences(of: "’", with: "'")
      guard key != normalizedInput,
            let cost = typoCost(typed, key, geometry: geometry), cost > 0, cost <= maxCost
      else { continue }
      let parts = key.split(separator: " ")
      let boundaries = parts.count - 1
      let fuzzySplit = boundaries > 0 && cost > boundaries * 45
      let context = allowRecovery ? candidate.contextEvidence : 0
      if cost > ordinaryLimit && context < 60 && candidate.evidence < 45 { continue }
      let boundaryPenalty = boundaries * 28
        + (fuzzySplit && context < 80 && parts.contains(where: { $0.count <= 2 }) ? 60 : 0)
      let ranked = RankedCorrection(candidate: candidate, cost: cost,
        score: cost + boundaryPenalty - min(85, max(0, candidate.evidence)) - context)
      if let old = best[key], old.score <= ranked.score { continue }
      best[key] = ranked
    }
    return best.values.sorted {
      if $0.score != $1.score { return $0.score < $1.score }
      if $0.cost != $1.cost { return $0.cost < $1.cost }
      return $0.candidate.text < $1.candidate.text
    }.prefix(limit).map { $0 }
  }

  static func confidentCorrection(_ ranked: [RankedCorrection], typed: String) -> String? {
    guard (3...32).contains(typed.count), let first = ranked.first else { return nil }
    // Never auto-rewrite acronyms, mixed-case identifiers, or uncertain guesses.
    let rest = typed.dropFirst()
    guard !rest.contains(where: \.isUppercase) else { return nil }
    let maxCost = typed.count == 3 ? 100 : (typed.count < 6 ? 130 : (typed.count < 10 ? 190 : 235))
    let evidence = first.candidate.evidence
    let context = first.candidate.contextEvidence
    // Strong contextual evidence can recover longer, badly distorted words.
    // Without such evidence the expanded search is suggestion-only.
    let recovery = typed.count >= 5 && first.cost > maxCost
      && first.cost <= min(450, typed.count * 50)
      && context >= (first.cost >= 320 ? 120 : 70) && evidence >= 35
    guard (first.cost <= maxCost || recovery),
          evidence >= (first.cost > 100 ? 24 : 10) else { return nil }
    let split = first.candidate.text.contains(" ")
    // German compounds may be offered as suggestions, never automatically split.
    guard !split || (first.candidate.language == "en" && typed.count >= 5) else { return nil }
    if split {
      let parts = first.candidate.text.split(separator: " ")
      if first.cost > (parts.count - 1) * 45 {
        guard evidence >= 45,
              context >= 80 || parts.allSatisfy({ $0.count >= 3 }) else { return nil }
      }
    }
    if let second = ranked.dropFirst().first {
      let margin = recovery ? (first.cost >= 320 ? 40 : 30) : (first.cost > 100 || split ? 22 : 14)
      guard second.score - first.score >= margin else { return nil }
    } else if recovery && context < 120 {
      return nil
    }
    return matchCapitalization(first.candidate.text, typed: typed)
  }

  // Editorial n-gram weights are bounded priors, not corpus probabilities.
  static func recoveryContextEvidence(weight: Int, phraseWeight: Int = 0) -> Int {
    let history = min(4, max(0, weight)) * 45
    let phrase = phraseWeight > 0 ? 25 + min(3, phraseWeight) * 25 : 0
    return min(180, history + phrase)
  }

  // Exact segmentation first; then one fuzzy segment anchored by an exact word.
  // Three exact pieces or two pieces with a typo are supported without a beam
  // over the entire dictionary. No query may fan out without a fixed bound.
  static func joinedWordCorrections(for typed: String, limit: Int = 12,
                                    known: (String) -> String?,
                                    nearby: (String) -> [String]) -> [String] {
    let query = typed.lowercased()
    let letters = Array(query)
    guard (5...32).contains(letters.count), limit > 0, known(query) == nil else { return [] }
    var result = [String](), seen = Set<String>()
    var anchors = [(word: String, other: String, left: Bool)]()
    func append(_ words: [String]) {
      let phrase = words.joined(separator: " ")
      if result.count < limit, seen.insert(phrase.lowercased()).inserted {
        result.append(phrase)
      }
    }
    for split in 2...(letters.count - 2) {
      let left = String(letters[..<split]), right = String(letters[split...])
      let a = known(left), b = known(right)
      if let a, let b { append([a,b]) }
      else if let a, right.count >= 4 { anchors.append((a,right,true)) }
      else if let b, left.count >= 4 { anchors.append((b,left,false)) }
      if let a, right.count >= 4 {
        let tail = Array(right)
        for next in 2...(tail.count - 2) {
          if let middle = known(String(tail[..<next])), let end = known(String(tail[next...])) {
            append([a,middle,end])
          }
        }
      }
    }
    // Exact segmentation outranks speculative fuzzy splits.
    if !result.isEmpty { return result }
    for anchor in anchors.sorted(by: { $0.word.count > $1.word.count }).prefix(4) {
      for word in nearby(anchor.other).prefix(3) {
        append(anchor.left ? [anchor.word,word] : [word,anchor.word])
      }
    }
    return result
  }

  static func canAutomaticallyReplace(_ typed: String, before: String?,
                                       after: String?, selection: String?) -> Bool {
    guard let before, canReplace(typed, in: before),
          selection?.isEmpty != false, (3...32).contains(typed.count),
          !typed.dropFirst().contains(where: \.isUppercase) else { return false }
    let forbidden = "@#_-/\\.'’+"
    if let previous = before.dropLast(typed.count).last,
       previous.isNumber || forbidden.contains(previous) || isLatinCorrectionLetter(previous) {
      return false
    }
    if let next = after?.first,
       next.isNumber || forbidden.contains(next) || isLatinCorrectionLetter(next) {
      return false
    }
    return true
  }
}
