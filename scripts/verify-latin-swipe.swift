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
  }
}
