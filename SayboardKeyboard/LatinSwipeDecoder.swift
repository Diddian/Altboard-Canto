import Foundation

struct LatinSwipePoint: Equatable, Sendable {
  let x: Double
  let y: Double

  func distance(to other: Self) -> Double {
    hypot(self.x - other.x, self.y - other.y)
  }
}

enum LatinSwipeDecoder {
  static let sampleCount = 40

  static func centers(
    arrangement: LetterKeyArrangement, fullWidth: Double
  ) -> [String: LatinSwipePoint] {
    guard fullWidth > 200 else { return [:] }
    let rows = arrangement.rows
    let insets = [3.67, 25.0, 0.0]
    let origins = [0.0, 0.0, 6.67 + 50.0 + 11.67]
    let widths = [
      fullWidth, fullWidth,
      fullWidth - (2 * 6.67 + 2 * 50.0 + 2 * 11.67)
    ]
    let y = [22.5, 78.5, 134.5]
    var result = [String: LatinSwipePoint]()
    for row in 0..<3 {
      let letters = rows[row]
      let cell = (widths[row] - 2 * insets[row]) / Double(letters.count)
      for (col, letter) in letters.enumerated() {
        result[letter.lowercased()] = LatinSwipePoint(
          x: origins[row] + insets[row] + cell * (Double(col) + 0.5),
          y: y[row]
        )
      }
    }
    return result
  }

  static func nearestLetter(
    to point: LatinSwipePoint,
    arrangement: LetterKeyArrangement,
    fullWidth: Double
  ) -> String? {
    centers(arrangement: arrangement, fullWidth: fullWidth)
      .min { $0.value.distance(to: point) < $1.value.distance(to: point) }?.key
  }

  static func resample(_ points: [LatinSwipePoint], count: Int = sampleCount)
    -> [LatinSwipePoint] {
    guard let first = points.first, count > 1 else { return points }
    var distance = [0.0]
    for i in 1..<points.count {
      distance.append(distance[i-1] + points[i-1].distance(to: points[i]))
    }
    let total = distance.last ?? 0
    guard total > 0 else { return Array(repeating: first, count: count) }
    var sampled = [LatinSwipePoint]()
    var position = 1
    for i in 0..<count {
      let target = total * Double(i) / Double(count - 1)
      while position < distance.count - 1 && distance[position] < target {
        position += 1
      }
      let lower = position - 1
      let upper = position
      let section = max(0.00001, distance[upper] - distance[lower])
      let fraction = min(1, max(0, (target - distance[lower]) / section))
      let a = points[lower], b = points[upper]
      sampled.append(LatinSwipePoint(
        x: a.x + (b.x - a.x) * fraction,
        y: a.y + (b.y - a.y) * fraction
      ))
    }
    return sampled
  }

  static func gestureLength(_ points: [LatinSwipePoint]) -> Double {
    guard points.count > 1 else { return 0 }
    return zip(points, points.dropFirst()).reduce(0) {
      $0 + $1.0.distance(to: $1.1)
    }
  }

  private static func foldedSpelling(_ word: String) -> String {
    let lower = word.lowercased()
    // The usual ASCII corpus does not need Unicode normalization. For words
    // typed with accented Latin letters, use the same available physical keys
    // while preserving the original surface text in the ranked result.
    if lower.utf8.allSatisfy({ $0 < 128 }) { return lower }
    return lower.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .replacingOccurrences(of: "ß", with: "ss")
      .replacingOccurrences(of: "æ", with: "ae")
      .replacingOccurrences(of: "œ", with: "oe")
      .replacingOccurrences(of: "ø", with: "o")
      .replacingOccurrences(of: "ł", with: "l")
      .replacingOccurrences(of: "đ", with: "d")
      .replacingOccurrences(of: "ð", with: "d")
      .replacingOccurrences(of: "þ", with: "th")
      .replacingOccurrences(of: "ı", with: "i")
  }

  static func normalizedSpelling(_ word: String) -> String {
    self.foldedSpelling(word).filter { $0.isASCII && $0.isLetter }
  }

  /// Personal words are intentionally bounded by the existing learning store
  /// (normally <=900 entries). Filter against the physical gesture *before*
  /// ranking; a newly learned word must not compete for a global top-word cap.
  /// Unsupported scripts, numbers, phrases and hidden words never become a
  /// partial Latin gesture merely because some characters could be discarded.
  static func learnedWords(for path: [LatinSwipePoint], arrangement: LetterKeyArrangement,
                           fullWidth: Double, counts: [String: Int],
                           allows: (String) -> Bool = { _ in true }) -> [String] {
    guard let first = path.first, let last = path.last else { return [] }
    let centers = self.centers(arrangement: arrangement, fullWidth: fullWidth)
    let measuredLength = self.gestureLength(path)
    guard measuredLength >= 45 || self.isPreciseShortGlide(path, centers: centers) else { return [] }
    var seen = Set<String>()
    return counts.compactMap { surface, count -> (String, Int, Double)? in
      guard count > 0, (2...32).contains(surface.count), allows(surface) else { return nil }
      let folded = self.foldedSpelling(surface)
      guard folded.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == "'" || $0 == "’" }),
            folded.first?.isLetter == true, folded.last?.isLetter == true else { return nil }
      let normalized = folded.filter { $0.isASCII && $0.isLetter }
      guard (2...32).contains(normalized.count), measuredLength >= 45 || normalized.count == 2,
            let a = normalized.first, let z = normalized.last,
            let start = centers[String(a)], let end = centers[String(z)] else { return nil }
      let startDistance = first.distance(to: start), endDistance = last.distance(to: end)
      guard startDistance <= 88, endDistance <= 88 else { return nil }
      return (surface, count, startDistance + endDistance)
    }.sorted {
      if $0.2 != $1.2 { return $0.2 < $1.2 }
      if $0.1 != $1.1 { return $0.1 > $1.1 }
      let left = self.surfaceKey($0.0), right = self.surfaceKey($1.0)
      return left == right ? $0.0 < $1.0 : left < right
    }.compactMap { seen.insert(self.surfaceKey($0.0)).inserted ? $0.0 : nil }
  }

  static func surfaceKey(_ word: String) -> String {
    word.lowercased().replacingOccurrences(of: "’", with: "'")
  }

  static let englishFunctionWords = Set("a an the i you he she it we they me him her us them my your his its our their mine yours hers ours theirs this that these those who whom whose what which when where why how all some any each every both either neither other another to of in on at by for from with without about into onto over under after before through between during around as is am are was were be been being have has had do does did can could will would shall should may might must not no nor so if or and but than then there here yes too very just up down out off go get let more most much many few now only again".split(separator: " ").map(String.init))
  static let englishContractions = [
    "I'm", "I've", "I'll", "I'd", "you're", "you've", "you'll", "you'd",
    "he's", "he'll", "he'd", "she's", "she'll", "she'd", "it's", "it'll", "it'd",
    "we're", "we've", "we'll", "we'd", "they're", "they've", "they'll", "they'd",
    "isn't", "aren't", "wasn't", "weren't", "haven't", "hasn't", "hadn't",
    "don't", "doesn't", "didn't", "can't", "couldn't", "won't", "wouldn't",
    "shouldn't", "mustn't", "mightn't", "needn't", "could've", "would've",
    "should've", "might've", "must've", "that's", "that'll", "that'd", "there's",
    "there'll", "there'd", "here's", "what's", "what'll", "what're", "who's",
    "who'll", "who'd", "where's", "when's", "why's", "how's", "how'd",
    "let's", "ain't", "y'all", "ma'am", "shan't"
  ]
  private static let contractionKeys = Set(englishContractions.map(surfaceKey))
  private static let germanFunctionWords = Set("ich du er sie es wir ihr mir dir ihm ihr uns euch mich dich sich mein dein sein unser euer der die das den dem des ein eine einer einem einen eines und oder aber denn dass weil wenn als am an ab auf aus bei bis durch für gegen im in mit nach neben ob ohne seit so um unter von vor zu zum zur über nicht kein keine ja nein ist sind war waren haben hat kann können wird werden".split(separator: " ").map(String.init))
  private static let shortGlideWords = Set(englishFunctionWords.union(germanFunctionWords)
    .union(["hi", "oh", "ok", "ah"]).filter { $0.count == 2 })

  private static let possessiveContext: Set<String> = ["of", "at", "in", "on", "by", "for", "from", "with", "to", "about", "under", "over", "into", "without", "lost", "changed"]
  private static let subjectContext: Set<String> = ["you", "we", "they", "there", "who", "these", "those"]
  private static let degreeContext: Set<String> = ["very", "quite", "pretty", "really", "too", "as", "doing", "done", "so"]
  private static let illnessContext: Set<String> = ["feel", "felt", "fell", "is", "was", "am", "get", "got", "very", "seriously"]
  private static let determinerContext: Set<String> = ["a", "an", "the", "my", "your", "his", "her", "their", "our", "its"]
  private static let clauseContext: Set<String> = ["think", "know", "guess", "hope", "believe", "say", "said", "that", "because", "if", "when", "maybe", "sure"]

  // Modest grammatical priors help resolve similar trajectories. They never
  // exclude a valid word, and all preferences are bounded by the shape score.
  private static let infinitiveVerbs = Set("be do go get have make see take give use try find need want know think feel work talk look help come leave keep put let say tell ask call show start stop move change read write run walk play wait meet pay open close check learn understand remember enjoy like love buy sell send receive hear watch eat drink live sleep choose decide become".split(separator: " ").map(String.init))
  private static let subjectPronouns: Set<String> = ["i", "you", "he", "she", "it", "we", "they"]
  private static let auxiliaries = Set("am is are was were have has had do does did can could will would should shall may might must don't doesn't didn't can't couldn't won't wouldn't shouldn't haven't hasn't hadn't mustn't mightn't could've would've should've might've must've".split(separator: " ").map(String.init))
  private static let prepositionVerbs: Set<String> = ["look", "stare", "glance", "point", "listen", "speak", "talk", "wait", "think", "laugh", "smile", "shout", "search", "reach", "ask"]
  private static let prepositions: Set<String> = ["at", "to", "for", "on", "in", "by", "of", "with", "from", "about", "after", "into", "over", "through", "around", "toward", "under", "upon"]
  private static let copulas: Set<String> = ["am", "is", "are", "was", "were", "i'm", "you're", "he's", "she's", "it's", "we're", "they're"]
  private static let predicates: Set<String> = ["here", "there", "ready", "right", "wrong", "sure", "fine", "good", "okay", "late", "early", "home", "back", "done", "still", "going", "coming", "working", "waiting", "looking", "trying", "not"]

  static func grammarBonus(word: String, preceding: [String]) -> Double {
    let key = surfaceKey(word)
    guard let previous = preceding.last.map(surfaceKey) else { return 0 }
    if previous == "to" && infinitiveVerbs.contains(key) { return 6 }
    if subjectPronouns.contains(previous) && auxiliaries.contains(key) { return 6 }
    if prepositionVerbs.contains(previous) && prepositions.contains(key) { return 6 }
    if copulas.contains(previous) && predicates.contains(key) { return 5 }
    return 0
  }

  static func selectionBonus(_ count: Int) -> Double {
    guard count > 0 else { return 0 }
    return min(10, 4 + 2 * log2(Double(count)))
  }

  // Frequency is a bounded preference, not permission to ignore the gesture.
  // The corpus omits apostrophes, so standard contractions need their own floor.
  static func lexicalBonus(word: String, language: String, frequency: Int64? = nil,
                           preceding: [String] = [], contextWeight: Int = 0,
                           selectionCount: Int = 0) -> Double {
    let key = surfaceKey(word)
    var bonus = frequency.map { min(8, max(0, (log10(Double(max(1, $0))) - 4) * 1.5)) } ?? 0
    if language == "en" {
      if englishFunctionWords.contains(key) { bonus = max(bonus, 7.5) }
      if contractionKeys.contains(key) { bonus = max(bonus, 8.5) }
      let previous = preceding.last.map(surfaceKey) ?? ""
      func prefer(_ plain: String, _ contracted: String, plainLikely: Bool, contractedLikely: Bool) -> Double {
        if plainLikely { return key == plain ? 5 : (key == contracted ? -4 : 0) }
        if contractedLikely { return key == contracted ? 4 : (key == plain ? -3 : 0) }
        return 0
      }
      switch key {
      case "its", "it's":
        bonus += prefer("its", "it's", plainLikely: possessiveContext.contains(previous), contractedLikely: previous.isEmpty || clauseContext.contains(previous))
      case "were", "we're":
        bonus += prefer("were", "we're", plainLikely: subjectContext.contains(previous), contractedLikely: previous.isEmpty || clauseContext.contains(previous))
      case "well", "we'll":
        bonus += prefer("well", "we'll", plainLikely: degreeContext.contains(previous), contractedLikely: clauseContext.contains(previous))
      case "ill", "i'll":
        bonus += prefer("ill", "i'll", plainLikely: illnessContext.contains(previous), contractedLikely: previous.isEmpty || clauseContext.contains(previous))
      case "id", "i'd":
        bonus += prefer("id", "i'd", plainLikely: determinerContext.contains(previous), contractedLikely: previous.isEmpty || clauseContext.contains(previous))
      case "hell", "he'll":
        bonus += prefer("hell", "he'll", plainLikely: determinerContext.contains(previous) || possessiveContext.contains(previous), contractedLikely: clauseContext.contains(previous))
      case "shell", "she'll":
        bonus += prefer("shell", "she'll", plainLikely: determinerContext.contains(previous), contractedLikely: clauseContext.contains(previous))
      case "wed", "we'd":
        bonus += prefer("wed", "we'd", plainLikely: previous == "to", contractedLikely: previous.isEmpty || clauseContext.contains(previous))
      default: break
      }
    } else if language == "de" && germanFunctionWords.contains(key) {
      bonus = max(bonus, 7.5)
    }
    bonus += Double(min(18, max(0, contextWeight))) / 3
    if language == "en" { bonus += grammarBonus(word: key, preceding: preceding) }
    return min(24, max(0, bonus) + selectionBonus(selectionCount))
  }

  // A deliberate centre-to-centre stroke can be shorter than the ordinary
  // glide threshold (for example WE or AS). Do not promote small tap drift.
  static func isPreciseShortGlide(_ path: [LatinSwipePoint], centers: [String: LatinSwipePoint]) -> Bool {
    guard path.count >= 2, let first = path.first, let last = path.last else { return false }
    let direct = first.distance(to: last)
    guard (28...65).contains(direct), gestureLength(path) <= direct * 1.3,
          let start = centers.min(by: { $0.value.distance(to: first) < $1.value.distance(to: first) }),
          let end = centers.min(by: { $0.value.distance(to: last) < $1.value.distance(to: last) }),
          start.key != end.key else { return false }
    let tolerance = min(11, direct * 0.28)
    return start.value.distance(to: first) <= tolerance
      && end.value.distance(to: last) <= tolerance
      && shortGlideWords.contains(start.key + end.key)
  }

  private static func warpedDistance(_ a: [LatinSwipePoint],
                                     _ b: [LatinSwipePoint]) -> Double {
    guard a.count == b.count, !a.isEmpty else { return .infinity }
    let size = a.count
    let band = max(8, size * 3 / 10)
    var previous = [Double](repeating: .infinity, count: size + 1)
    previous[0] = 0
    for i in 1...size {
      var current = [Double](repeating: .infinity, count: size + 1)
      for j in max(1, i - band)...min(size, i + band) {
        let cost = a[i - 1].distance(to: b[j - 1])
        current[j] = cost + min(previous[j - 1], previous[j], current[j - 1])
      }
      previous = current
    }
    return previous[size] / Double(size)
  }

  // Align letters in order, while allowing intervening samples to be skipped.
  // Interior letters need only be approached; endpoints remain anchored.
  private static func orderedKeyDistance(
    _ samples: [LatinSwipePoint], _ keys: [LatinSwipePoint], pitch: Double
  ) -> Double {
    guard keys.count >= 2, samples.count >= keys.count else { return .infinity }
    let last = samples.count - 1
    let tolerance = pitch * 0.65
    func cost(_ distance: Double) -> Double {
      distance + 0.6 * max(0, distance - tolerance)
    }
    var previous = [Double](repeating: .infinity, count: samples.count)
    previous[0] = cost(samples[0].distance(to: keys[0]))
    for keyIndex in 1..<keys.count {
      var current = [Double](repeating: .infinity, count: samples.count)
      var best = Double.infinity
      let finalKey = keyIndex == keys.count - 1
      for pointIndex in 1...last {
        best = min(best, previous[pointIndex - 1])
        if finalKey && pointIndex != last { continue }
        if !finalKey && pointIndex > last - (keys.count - 1 - keyIndex) { break }
        current[pointIndex] = best + cost(samples[pointIndex].distance(to: keys[keyIndex]))
      }
      previous = current
    }
    return previous[last] / Double(keys.count)
  }

  static func rank(
    path: [LatinSwipePoint], arrangement: LetterKeyArrangement,
    fullWidth: Double, words: [String], limit: Int = 3,
    lexicalBonuses: [String: Double] = [:]
  ) -> [String] {
    guard path.count >= 2, limit > 0 else { return [] }
    let centers = centers(arrangement: arrangement, fullWidth: fullWidth)
    guard let first = path.first, let last = path.last else { return [] }
    let measuredLength = gestureLength(path)
    guard measuredLength >= 45 || isPreciseShortGlide(path, centers: centers) else { return [] }
    let sampled = resample(path)
    let pitch = (fullWidth - 7.34) / Double(arrangement.rows[0].count)
    var shortlist = [(word: String, rough: Double, template: [LatinSwipePoint],
                      keys: [LatinSwipePoint], short: Bool, bonus: Double, order: Int)]()
    var seen = Set<String>()
    for (frequencyOrder, raw) in words.enumerated() {
      let normalized = normalizedSpelling(raw)
      let surface = surfaceKey(raw)
      guard (2...32).contains(normalized.count), seen.insert(surface).inserted,
            measuredLength >= 45 || normalized.count == 2,
            let firstChar = normalized.first, let lastChar = normalized.last,
            let a = centers[String(firstChar)], let z = centers[String(lastChar)],
            first.distance(to: a) <= 88, last.distance(to: z) <= 88
      else { continue }
      var template = [LatinSwipePoint]()
      for letter in normalized {
        guard let point = centers[String(letter)] else { continue }
        if template.last != point { template.append(point) }
      }
      guard template.count >= 2 else { continue }
      let templateLength = gestureLength(template)
      let normalizedLengthCost = abs(log((measuredLength + 30) / (templateLength + 30))) * 30
      let reference = resample(template)
      let location = zip(sampled, reference).reduce(0.0) {
        $0 + $1.0.distance(to: $1.1)
      } / Double(sampled.count)
      let endpoints = 0.2 * (first.distance(to: a) + last.distance(to: z))
      let prior = lexicalBonuses.isEmpty ? log1p(Double(frequencyOrder)) * 0.18 : 0
      let bonus = min(24, max(0, lexicalBonuses[surface] ?? 0))
      // Do not discard a word solely because an extra corner lengthened the trace.
      let rough = location + normalizedLengthCost * 0.72 + endpoints + prior
      if rough < 150 {
        shortlist.append((word: raw, rough: rough, template: reference,
                          keys: template, short: normalized.count == 2, bonus: bonus, order: frequencyOrder))
      }
    }
    let shortlisted = shortlist.sorted {
      let a = $0.rough - $0.bonus * 0.65, b = $1.rough - $1.bonus * 0.65
      return a == b ? $0.order < $1.order : a < b
    }.prefix(96)
    return Array(shortlisted.compactMap { candidate -> (String, Double, Int)? in
      let elastic = warpedDistance(sampled, candidate.template)
      let shape = candidate.rough * 0.42 + elastic * 0.58
      let ordered = orderedKeyDistance(sampled, candidate.keys, pitch: pitch)
      // Preserve whole-shape discrimination: passing through extra keys does
      // not mean they are part of the word.
      let score = candidate.short ? shape : shape * 0.72 + ordered * 0.28
      guard candidate.short ? score < 38 : shape < 105 && score < 105 else { return nil }
      // Reject poor geometry before applying language and frequency evidence.
      let surface = surfaceKey(candidate.word)
      let output = ["i'm", "i've", "i'll", "i'd"].contains(surface)
        ? "I" + candidate.word.dropFirst() : candidate.word
      return (output, score - candidate.bonus, candidate.order)
    }.sorted { $0.1 == $1.1 ? $0.2 < $1.2 : $0.1 < $1.1 }.prefix(limit).map(\.0))
  }

}

final class LatinSwipeSession {
  private(set) var points = [LatinSwipePoint]()
  private(set) var travelDistance = 0.0
  private(set) var visited = Set<String>()
  private var cachedCenters = [String: LatinSwipePoint]()
  private static let pointLimit = 384

  func begin(_ point: LatinSwipePoint, arrangement: LetterKeyArrangement, width: Double) {
    points = []
    visited = []
    travelDistance = 0
    cachedCenters = LatinSwipeDecoder.centers(
      arrangement: arrangement, fullWidth: width
    )
    append(point, arrangement: arrangement, width: width)
  }

  func append(_ point: LatinSwipePoint, arrangement: LetterKeyArrangement, width: Double,
              forceEndpoint: Bool = false) {
    guard point.x.isFinite, point.y.isFinite else { return }
    let previous = points.last
    let distance = previous?.distance(to: point) ?? 0
    guard distance.isFinite else { return }
    if previous != nil && (distance == 0 || (!forceEndpoint && distance < 4)) { return }
    let segments = max(1, Int(min(384, ceil(distance / 18))))
    for index in 1...segments {
      // Retain the full trajectory and its newest endpoint when the buffer fills.
      if points.count >= Self.pointLimit {
        let last = points.last!
        points = stride(from: 0, to: points.count, by: 2).map { points[$0] }
        if points.last != last { points.append(last) }
        travelDistance = LatinSwipeDecoder.gestureLength(points)
      }
      let step = Double(index) / Double(segments)
      let next = previous.map {
        LatinSwipePoint(
          x: $0.x + (point.x - $0.x) * step,
          y: $0.y + (point.y - $0.y) * step
        )
      } ?? point
      if let lastPoint = points.last {
        travelDistance += lastPoint.distance(to: next)
      }
      points.append(next)
      if let key = cachedCenters.min(by: {
        $0.value.distance(to: next) < $1.value.distance(to: next)
      })?.key {
        visited.insert(key)
      }
    }
  }

  var isLikelyGlide: Bool {
    (visited.count >= 3 && travelDistance >= 62)
      || (visited.count >= 2 && travelDistance >= 65)
      || (visited.count >= 2 && LatinSwipeDecoder.isPreciseShortGlide(points, centers: cachedCenters))
  }

  func reset() {
    points.removeAll(keepingCapacity: true)
    visited.removeAll(keepingCapacity: true)
    cachedCenters.removeAll(keepingCapacity: true)
    travelDistance = 0
  }
}
