import Foundation

func stroke(_ word: String, order: LetterKeyArrangement) -> [LatinSwipePoint] {
  let centers = LatinSwipeDecoder.centers(arrangement: order, fullWidth: 440)
  return word.lowercased().compactMap { centers[String($0)] }
}

@main
enum SwipeSmoke {
  static func main() {
    for order in [LetterKeyArrangement.qwerty, .qwertz] {
  let centers = LatinSwipeDecoder.centers(arrangement: order, fullWidth: 440)
  precondition(centers.count == 26)
  precondition(centers["q"]!.x < centers["w"]!.x)
  precondition(centers["a"]!.y > centers["q"]!.y)
  precondition(centers["z"]!.y != centers["a"]!.y || order == .qwertz)
  let samples = LatinSwipeDecoder.resample(stroke("hello", order: order))
  precondition(samples.count == LatinSwipeDecoder.sampleCount)
  let choices = LatinSwipeDecoder.rank(
    path: stroke("hello", order: order), arrangement: order,
    fullWidth: 440, words: ["help", "hello", "yellow", "home"])
  precondition(choices.first == "hello", "hello path should rank hello: \(choices)")
  let german = LatinSwipeDecoder.rank(
    path: stroke("danke", order: order), arrangement: order,
    fullWidth: 440, words: ["danach", "danke", "denken", "dann"])
  precondition(german.first == "danke", "danke path: \(german)")
}
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  let path = stroke("to", order: order)
  let candidates = LatinSwipeDecoder.rank(
    path: path, arrangement: order,
    fullWidth: 440, words: ["to", "today", "too", "top"])
  precondition(candidates.first == "to", "two-letter 'to' must be swipable: \\(candidates)")
  let shortSession = LatinSwipeSession()
  shortSession.begin(path[0], arrangement: order, width: 440)
  shortSession.append(path[1], arrangement: order, width: 440)
  precondition(shortSession.isLikelyGlide, "short 'to' stroke should be recognized as glide")
  precondition(abs(shortSession.travelDistance - LatinSwipeDecoder.gestureLength(shortSession.points)) < 0.000_001)
}
precondition(LatinSwipeDecoder.rank(
  path: [LatinSwipePoint(x: 100, y: 20), LatinSwipePoint(x: 105, y: 20)],
  arrangement: .qwerty, fullWidth: 440, words: ["to"]).isEmpty)
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  for word in ["become", "evermore"] {
    let path = stroke(word, order: order)
    let decoded = LatinSwipeDecoder.rank(
      path: path, arrangement: order, fullWidth: 440,
      words: ["hello", "world", word]
    )
    precondition(decoded.first == word, "revisited letters: \\(word) -> \\(decoded)")
  }
}
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  for word in ["penetrate", "strange", "tight", "intervention"] {
    let ideal = stroke(word, order: order)
    let decoded = LatinSwipeDecoder.rank(
      path: ideal, arrangement: order, fullWidth: 440,
      words: ["world", "hello", "through", word]
    )
    precondition(decoded.first == word, "long swipe path \(word): \(decoded)")
  }
}
let bounded = LatinSwipeSession()
let longTrace = stroke("penetrate", order: .qwerty)
bounded.begin(longTrace[0], arrangement: .qwerty, width: 440)
for _ in 0..<20 {
  for point in longTrace.dropFirst() { bounded.append(point, arrangement: .qwerty, width: 440) }
}
precondition(bounded.points.count <= 384, "swipe points must remain bounded")
precondition(abs(bounded.travelDistance - LatinSwipeDecoder.gestureLength(bounded.points)) < 0.000_001,
             "cached distance must match bounded, backtracking stroke")
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  for word in ["you", "not", "actually", "penetrate", "strange", "tight"] {
    let choices = LatinSwipeDecoder.rank(
      path: stroke(word, order: order), arrangement: order,
      fullWidth: 440, words: ["hello", "keyboard", "never", word]
    )
    precondition(choices.first == word, "common swipe \(word): \(choices)")
  }
}
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  let contractions = LatinSwipeDecoder.rank(
    path: stroke("thats", order: order), arrangement: order,
    fullWidth: 440, words: ["thank", "that", "that's", "thanks"]
  )
  precondition(contractions.first == "that's", "apostrophe contraction: \(contractions)")
}
for order in [LetterKeyArrangement.qwerty, .qwertz] {
  for word in ["aite", "wanna", "gonna", "gotta", "kinda", "thinner",
               "naja", "krass", "chillen", "digga"] {
    let matches = LatinSwipeDecoder.rank(
      path: stroke(word, order: order), arrangement: order,
      fullWidth: 440, words: ["hello", "keyboard", "tomorrow", word]
    )
    precondition(matches.first == word, "colloquial swipe \(word): \(matches)")
  }
}
precondition(LatinSwipeDecoder.normalizedSpelling("that's") == "thats")
precondition(LatinSwipeDecoder.normalizedSpelling("Grüße") == "grusse")
let session = LatinSwipeSession()
let points = stroke("hello", order: .qwerty)
session.begin(points[0], arrangement: .qwerty, width: 440)
for p in points.dropFirst() { session.append(p, arrangement: .qwerty, width: 440) }
precondition(session.isLikelyGlide)
session.reset()
precondition(session.points.isEmpty)
precondition(session.travelDistance == 0)
// A nearby key can be crossed accidentally without becoming a required letter.
for order in [LetterKeyArrangement.qwerty, .qwertz, .german] {
  for width in [375.0, 440.0] {
    let centers = LatinSwipeDecoder.centers(arrangement: order, fullWidth: width)
    let words = ["again", "aggression", "against", "attain", "asian", "adhesion",
                 "accession", "assign", "afghan", "grain", "chain"]
    for gesture in ["again", "aghain", "ahain", "agahain"] {
      let trace = gesture.compactMap { centers[String($0)] }
      let matches = LatinSwipeDecoder.rank(path: trace, arrangement: order,
                                           fullWidth: width, words: words)
      precondition(matches.first == "again", "neighbor detour \(gesture): \(matches)")
    }
    let other = "aggression".compactMap { centers[String($0)] }
    precondition(LatinSwipeDecoder.rank(path: other, arrangement: order,
      fullWidth: width, words: words).first == "aggression")
  }
}
// Synthetic noisy corners that previously preferred aggression over again.
let noisyAgain: [[(Double, Double)]] = [
  [(42.33, 82.10), (213.51, 62.86), (46.23, 64.26), (359.06, 10.65), (307.59, 149.48)],
  [(37.40, 73.53), (224.96, 75.14), (67.54, 98.08), (392.47, 27.60), (301.67, 134.73)]
]
for coordinates in noisyAgain {
  let path = coordinates.map { LatinSwipePoint(x: $0.0, y: $0.1) }
  let choices = LatinSwipeDecoder.rank(path: path, arrangement: .qwerty,
    fullWidth: 440, words: ["again", "against", "attain", "aggression", "adhesion", "accession"])
  precondition(choices.first == "again", "noisy again: \(choices)")
}
// The bounded trail must continue after reaching its capacity and include lift-off.
let latest = LatinSwipePoint(x: 410, y: 113)
bounded.append(latest, arrangement: .qwerty, width: 440, forceEndpoint: true)
precondition(bounded.points.first == longTrace.first && bounded.points.last == latest)
precondition(bounded.points.count <= 384)
let lift = LatinSwipePoint(x: 411, y: 114)
bounded.append(lift, arrangement: .qwerty, width: 440, forceEndpoint: true)
precondition(bounded.points.last == lift)
precondition(abs(bounded.travelDistance - LatinSwipeDecoder.gestureLength(bounded.points)) < 0.000_001)
print("Neighbor-key tolerance, confusable words and continuous bounded trace: PASS")
print("Latin swipe geometry, normalization and EN/DE ranking: PASS")
verifyLexicalPriors()
  }
}

func verifyLexicalPriors() {
  typealias D = LatinSwipeDecoder
  let english = D.englishFunctionWords.sorted() + D.englishContractions
    + ["its", "were", "well", "ill", "hell", "shell", "id", "wed", "wont", "cant", "dont",
       "wouldnt", "couldve", "too", "inn", "ass", "bee", "not", "now", "penetrate", "actually",
       "aggression", "again", "strange", "thanks", "thank", "there", "their", "theirs", "word"]
  let dictionary = Array(Set(english)).sorted()
  func ranked(_ input: String, previous: [String] = [], order: LetterKeyArrangement = .qwerty, width: Double = 440, language: String = "en", words: [String]? = nil) -> [String] {
    let centers = D.centers(arrangement: order, fullWidth: width)
    let trace = D.normalizedSpelling(input).compactMap { centers[String($0)] }
    let candidates = words ?? dictionary
    let bonuses = Dictionary(candidates.map { word in
      (D.surfaceKey(word), D.lexicalBonus(word: word, language: language, preceding: previous))
    }, uniquingKeysWith: max)
    return D.rank(path: trace, arrangement: order, fullWidth: width, words: candidates, lexicalBonuses: bonuses)
  }
  let pairs: [(String,[String],String)] = [
    ("its", ["think"], "it's"), ("its", ["at"], "its"),
    ("were", ["they"], "were"), ("were", [], "we're"),
    ("well", ["very"], "well"), ("well", ["think"], "we'll"),
    ("ill", ["feel"], "ill"), ("ill", [], "I'll"),
    ("id", ["your"], "id"), ("id", [], "I'd"),
    ("hell", ["the"], "hell"), ("hell", ["think"], "he'll"),
    ("shell", ["the"], "shell"), ("shell", ["think"], "she'll"),
    ("wed", ["to"], "wed"), ("wed", [], "we'd")
  ]
  for order in [LetterKeyArrangement.qwerty, .qwertz, .german] {
    for width in [375.0, 440.0] {
      for (input, preceding, expected) in pairs {
        let matches = ranked(input, previous: preceding, order: order, width: width)
        precondition(matches.first == expected, "\(input), \(preceding): \(matches) expected \(expected)")
      }
      for word in ["on", "at", "by", "of", "in", "to", "as", "we", "he", "you", "they", "them", "your", "their", "wouldn't", "could've", "should've", "would've", "don't", "can't", "I'm", "I've", "actually", "penetrate", "aggression", "again"] {
        let matches = ranked(word, order: order, width: width)
        precondition(matches.first == word, "\(word): \(matches)")
      }
      for word in ["am", "an", "im", "in", "zu", "du", "ich", "und", "oder", "danke", "arbeiten"] {
        let matches = ranked(word, order: order, width: width, language: "de", words: ["am", "an", "im", "in", "zu", "du", "ich", "und", "oder", "danke", "arbeiten", "dann", "denken", "durch"])
        precondition(matches.first == word, "German \(word): \(matches)")
      }
      let centers = D.centers(arrangement: order, fullWidth: width)
      for word in ["we", "as"] {
        let points = D.normalizedSpelling(word).compactMap { centers[String($0)] }
        let session = LatinSwipeSession()
        session.begin(points[0], arrangement: order, width: width)
        session.append(points[1], arrangement: order, width: width)
        precondition(session.isLikelyGlide)
        precondition(ranked(word, order: order, width: width).first == word)
      }
      let tap = LatinSwipeSession()
      let start = centers["w"]!
      tap.begin(start, arrangement: order, width: width)
      tap.append(.init(x: start.x + 12, y: start.y), arrangement: order, width: width)
      precondition(!tap.isLikelyGlide)
    }
  }
  // Same geometry, different spelling: do not discard either valid form.
  let options = ranked("its", previous: ["think"], words: ["its", "it's", "it’s"])
  precondition(options == ["it's", "its"], "Variants must remain selectable: \(options)")
  let frequent = D.lexicalBonus(word: "book", language: "en", frequency: 1_000_000_000)
  let rare = D.lexicalBonus(word: "book", language: "en", frequency: 100_000)
  precondition(frequent > rare + 4)
  precondition(D.lexicalBonus(word: "book", language: "en", contextWeight: 18) == 6)
  precondition(D.selectionBonus(0) == 0)
  precondition(D.selectionBonus(1) == 4)
  precondition(D.selectionBonus(2) == 6)
  precondition(D.selectionBonus(4) == 8)
  precondition(D.selectionBonus(20) == 10)
  precondition(D.selectionBonus(Int.max) == 10)
  precondition(D.lexicalBonus(word: "book", language: "en", selectionCount: 4) == 8)
  precondition(D.grammarBonus(word: "do", preceding: ["want", "to"]) > D.grammarBonus(word: "duo", preceding: ["want", "to"]))
  precondition(D.grammarBonus(word: "wouldn't", preceding: ["i"]) > D.grammarBonus(word: "surfing", preceding: ["i"]))
  precondition(D.grammarBonus(word: "at", preceding: ["look"]) > D.grammarBonus(word: "sgt", preceding: ["look"]))
  precondition(D.grammarBonus(word: "here", preceding: ["we're"]) > D.grammarBonus(word: "jer", preceding: ["we're"]))
  for order in [LetterKeyArrangement.qwerty, .qwertz, .german] {
    for width in [375.0, 440.0] {
      for (word, history, distractors) in [
        ("do", ["want", "to"], ["duo", "so", "go", "did"]),
        ("wouldn't", ["i"], ["surfing", "would", "wouldnt", "would've"]),
        ("at", ["look"], ["sgt", "as", "sat", "it"]),
        ("here", ["we're"], ["jer", "her", "there", "hear"])
      ] {
        let matches = ranked(word, previous: history, order: order, width: width,
                             words: [word] + distractors)
        precondition(matches.first == word, "Contextual gesture \(word): \(matches)")
      }
      let centers = D.centers(arrangement: order, fullWidth: width)
      let path = D.normalizedSpelling("its").compactMap { centers[String($0)] }
      let alternatives = ["its", "it's"]
      let untrained = Dictionary(uniqueKeysWithValues: alternatives.map {
        ($0, D.lexicalBonus(word: $0, language: "en"))
      })
      precondition(D.rank(path: path, arrangement: order, fullWidth: width,
        words: alternatives, lexicalBonuses: untrained).first == "it's")
      let trained = Dictionary(uniqueKeysWithValues: alternatives.map {
        ($0, D.lexicalBonus(word: $0, language: "en", selectionCount: $0 == "its" ? 4 : 0))
      })
      precondition(D.rank(path: path, arrangement: order, fullWidth: width,
        words: alternatives, lexicalBonuses: trained).first == "its")
      let clear = D.normalizedSpelling("keyboard").compactMap { centers[String($0)] }
      precondition(D.rank(path: clear, arrangement: order, fullWidth: width,
        words: ["keyboard", "its"], lexicalBonuses: ["keyboard": 0, "its": 24]).first == "keyboard")
    }
  }
  // A noisy two-letter gesture must use context without globally penalizing
  // the legitimate longer word with the similar trajectory.
  let doVocabulary = Array(Set(["do", "duo", "so", "go", "did", "dog", "due"]
    + D.englishFunctionWords + D.englishContractions)).sorted()
  let doBonuses = Dictionary(uniqueKeysWithValues: doVocabulary.map {
    (D.surfaceKey($0), D.lexicalBonus(word: $0, language: "en", preceding: ["want", "to"]))
  })
  let noisyDo = [LatinSwipePoint(x: 137.09643735409543, y: 52.879139479294764),
                 LatinSwipePoint(x: 361.14065707433565, y: 14.041098541852616)]
  precondition(D.rank(path: noisyDo, arrangement: .qwerty, fullWidth: 440,
    words: doVocabulary, lexicalBonuses: doBonuses).first == "do")
  for order in [LetterKeyArrangement.qwerty, .qwertz, .german] {
    for width in [375.0, 440.0] {
      precondition(ranked("duo", previous: ["the"], order: order, width: width,
        words: doVocabulary).first == "duo")
    }
  }
  print("Common-word, contraction-context, short-glide and language regression PASS")
}
