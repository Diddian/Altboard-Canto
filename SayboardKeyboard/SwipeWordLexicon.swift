import Foundation

/// Offline English frequency dictionary adapted from the lexical strategy of
/// JBoard (MIT implementation; corpus notices bundled separately). The word
/// list is staged at build time and used locally, never fetched on the phone.
@MainActor
final class SwipeWordLexicon {
  static let shared = SwipeWordLexicon()

  private struct Entry {
    let word: String
    let frequency: Int64
  }

  private let endpoints: [String: [Entry]]
  private let sorted: [Entry]

  init(resourceURL: URL? = Bundle.main.url(forResource: "english-frequency", withExtension: "txt")) {
    var entries = [Entry]()
    if let url = resourceURL,
       let text = try? String(contentsOf: url, encoding: .utf8) {
      for line in text.split(whereSeparator: \.isNewline) {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == 2, let frequency = Int64(fields[1]), frequency > 0 else { continue }
        let word = String(fields[0]).lowercased()
          .replacingOccurrences(of: "\u{feff}", with: "")
        guard (2...32).contains(word.count),
              word.utf8.allSatisfy({ (97...122).contains($0) }) else { continue }
        entries.append(Entry(word: word, frequency: frequency))
      }
    }
    self.sorted = entries.sorted { $0.word < $1.word }
    self.endpoints = Dictionary(grouping: entries) { entry in
      String(entry.word.first!) + String(entry.word.last!)
    }.mapValues { $0.sorted { $0.frequency > $1.frequency } }
  }

  var wordCount: Int { self.sorted.count }

  func contains(_ word: String) -> Bool {
    frequency(of: word) != nil
  }

  func frequency(of word: String) -> Int64? {
    let query = word.lowercased()
    guard (2...32).contains(query.count) else { return nil }
    var low = 0, high = self.sorted.count
    while low < high {
      let mid = (low + high) / 2
      if self.sorted[mid].word < query { low = mid + 1 } else { high = mid }
    }
    guard low < self.sorted.count, self.sorted[low].word == query else { return nil }
    return self.sorted[low].frequency
  }

  // Reuse the bundled English vocabulary rather than constructing a second
  // dictionary. Direct edits find uncommon words; frequency-ordered endpoint
  // buckets supply longer and multiple-error candidates within a fixed budget.
  func correctionPool(for typed: String, geometry: LatinWordSuggestionPolicy.TypingGeometry)
    -> [(word: String, frequency: Int64)] {
    let query = typed.lowercased()
    let letters = Array(query)
    guard (3...32).contains(letters.count), query.utf8.allSatisfy({ (97...122).contains($0) }),
          let first = letters.first, let last = letters.last else { return [] }
    var matches = [String: Int64]()
    func offer(_ candidate: [Character]) {
      let word = String(candidate)
      if word != query, let frequency = self.frequency(of: word) {
        matches[word] = frequency
      }
    }
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
    for i in letters.indices {
      var removed = letters
      removed.remove(at: i)
      offer(removed)
      if i + 1 < letters.count {
        var swapped = letters
        swapped.swapAt(i, i + 1)
        offer(swapped)
      }
      for letter in alphabet {
        if letter != letters[i] {
          var replaced = letters
          replaced[i] = letter
          offer(replaced)
        }
        var inserted = letters
        inserted.insert(letter, at: i)
        offer(inserted)
      }
    }
    for letter in alphabet { offer(letters + [letter]) }
    if letters.count >= 6 {
      for i in 0..<(letters.count - 1) {
        for j in (i + 1)..<letters.count {
          var removed = letters
          removed.remove(at: j)
          removed.remove(at: i)
          offer(removed)
        }
      }
    }
    func options(_ first: Character, _ next: Character) -> [Character] {
      var seen = Set<Character>()
      return ([first, next] + geometry.neighbors(of: first).prefix(4))
        .filter { $0.isASCII && seen.insert($0).inserted }
    }
    let starts = options(first, letters[1])
    let ends = options(last, letters[letters.count - 2])
    func addBucket(_ start: Character, _ end: Character, limit: Int) {
      var count = 0
      for entry in (self.endpoints[String(start) + String(end)] ?? []).prefix(512)
        where abs(entry.word.count - letters.count) <= 3 {
        if entry.word != query { matches[entry.word] = entry.frequency; count += 1 }
        if count >= limit { break }
      }
    }
    for a in starts {
      for z in ends {
        let limit = a == first && z == last ? 144 : (a == first || z == last ? 16 : 4)
        addBucket(a, z, limit: limit)
      }
    }
    return matches.sorted {
      $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
    }.prefix(512).map { (word: $0.key, frequency: $0.value) }
  }

  func prefixMatches(_ prefix: String, limit: Int = 10) -> [String] {
    let query = prefix.lowercased()
    guard (3...32).contains(query.count), limit > 0 else { return [] }
    var low = 0, high = self.sorted.count
    while low < high {
      let middle = (low + high) / 2
      if self.sorted[middle].word < query { low = middle + 1 }
      else { high = middle }
    }
    var matches = [Entry]()
    var index = low
    while index < self.sorted.count && self.sorted[index].word.hasPrefix(query) {
      if self.sorted[index].word != query { matches.append(self.sorted[index]) }
      index += 1
    }
    return matches.sorted { $0.frequency > $1.frequency }.prefix(limit).map(\.word)
  }

  func nearbyWords(path: [LatinSwipePoint], arrangement: LetterKeyArrangement,
                   fullWidth: Double, limit: Int = 2500) -> [(word: String, frequency: Int64)] {
    guard let first = path.first, let last = path.last else { return [] }
    let centers = LatinSwipeDecoder.centers(arrangement: arrangement, fullWidth: fullWidth)
    func nearest(_ point: LatinSwipePoint) -> [String] {
      centers.map { ($0.key, $0.value.distance(to: point)) }
        .filter { $0.1 <= 88 }
        .sorted { $0.1 < $1.1 }
        .prefix(4)
        .map(\.0)
    }
    let starts = nearest(first), ends = nearest(last)
    guard !starts.isEmpty, !ends.isEmpty else { return [] }
    var hits = [Entry]()
    for a in starts {
      for b in ends { hits.append(contentsOf: self.endpoints[a + b] ?? []) }
    }
    return hits.sorted { $0.frequency > $1.frequency }
      .prefix(max(1, limit)).map { (word: $0.word, frequency: $0.frequency) }
  }
}
