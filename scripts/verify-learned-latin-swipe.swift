import Foundation

@main
struct LearnedLatinSwipeRegression {
  static func main() {
    typealias D = LatinSwipeDecoder
    var passed = 0
    var failures = 0
    func expect(_ condition: @autoclosure () -> Bool, _ why: String) {
      if condition() { passed += 1 }
      else { failures += 1; print("FAIL: " + why) }
    }
    func stroke(_ normalized: String, _ arrangement: LetterKeyArrangement) -> [LatinSwipePoint] {
      let centers = D.centers(arrangement: arrangement, fullWidth: 440)
      return normalized.compactMap { centers[String($0)] }
    }
    func candidates(_ counts: [String: Int], path: [LatinSwipePoint], order: LetterKeyArrangement,
                    allows: (String) -> Bool = { _ in true }) -> [String] {
      #if BASELINE
      // Exact former production candidate shortlist; prior global cap precedes gesture geometry.
      return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(120).map(\.key)
      #else
      return D.learnedWords(for: path, arrangement: order, fullWidth: 440, counts: counts, allows: allows)
      #endif
    }
    var counts: [String: Int] = [:]
    for i in 0..<899 {
      // Large synthetic dictionary, never a user's production vocabulary.
      let a = Character(UnicodeScalar(97 + i / 676)!)
      let b = Character(UnicodeScalar(97 + (i / 26) % 26)!)
      let c = Character(UnicodeScalar(97 + i % 26)!)
      counts["b" + String([a, b, c]) + "z"] = 100 + i
    }
    counts["whatchu"] = 1
    let arrangements: [LetterKeyArrangement] = [.qwerty, .qwertz, .german]
    for arrangement in arrangements {
      let path = stroke("whatchu", arrangement)
      let learned = candidates(counts, path: path, order: arrangement)
      expect(learned.contains("whatchu"), "rare confirmed whatchu survives 899 high-count records in \(arrangement)")
      expect(learned.count == 1, "unrelated high-count endpoint buckets excluded")
      let words = ["watch", "which", "whichever", "what", "whatcha", "whatchamacallit"] + learned
      let bonuses = Dictionary(uniqueKeysWithValues: words.map { ($0, D.selectionBonus(counts[$0] ?? 0)) })
      let ranked = D.rank(path: path, arrangement: arrangement, fullWidth: 440, words: words, lexicalBonuses: bonuses)
      expect(ranked.first == "whatchu", "exact personal swipe is ranked first: \(ranked)")
      let hidden = candidates(counts, path: path, order: arrangement, allows: { $0 != "whatchu" })
      expect(!hidden.contains("whatchu"), "hidden learned word excluded before ranking")
      var erased = counts; erased.removeValue(forKey: "whatchu")
      expect(!candidates(erased, path: path, order: arrangement).contains("whatchu"), "forgotten word not cached")
      expect(candidates(counts, path: stroke("hello", arrangement), order: arrangement).isEmpty,
             "unrelated gestures cannot force a personal alias into the shortlist")
    }
    for (surface, normalized) in [("café", "cafe"), ("mañana", "manana"), ("Grüße", "grusse"),
      ("crème", "creme"), ("dziękuję", "dziekuje"), ("fødselsdag", "fodselsdag"),
      ("œuvre", "oeuvre"), ("čau", "cau"), ("ça", "ca"), ("l'été", "lete")] {
      expect(D.normalizedSpelling(surface) == normalized, "physical alphabet normalized for \(surface)")
      let path = stroke(normalized, .qwerty)
      // A two-key gesture may remain intentionally ineligible under existing short-glide policy.
      if normalized.count > 2 {
        let learned = candidates([surface: 1], path: path, order: .qwerty)
        expect(learned.contains(surface), "accented learned word eligible: \(surface)")
        let ranked = D.rank(path: path, arrangement: .qwerty, fullWidth: 440, words: learned)
        expect(ranked.first == surface, "surface accents retained in insertion: \(surface) \(ranked)")
      }
    }
    let path = stroke("whatchu", .qwerty)
    expect(candidates(["w刻hu": 99, "wh4tchu": 99, "wh atchu": 99, "whatchu": 0, "whatcha": -1],
                      path: path, order: .qwerty).isEmpty, "reject unsupported, multiword, and invalid count records")
    expect(candidates(["whatchu": 1], path: [], order: .qwerty).isEmpty, "no path no candidate")
    let timestamp = ProcessInfo.processInfo.systemUptime
    for _ in 0..<100 { _ = candidates(counts, path: path, order: .qwerty) }
    print("Personal endpoint shortlist: \((ProcessInfo.processInfo.systemUptime - timestamp) * 10) ms/lookup average (100 synthetic 900-entry runs)")
    print("Learned swipe: \(passed) pass, \(failures) fail")
    if failures > 0 { exit(1) }
  }
}
