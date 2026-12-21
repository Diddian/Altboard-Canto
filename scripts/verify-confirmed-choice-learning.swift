import Foundation

@main
struct VerifyConfirmedChoiceLearning {
  struct Candidate: ConfirmedChoiceLearning.RankedWord {
    let text: String
    var requiresSelection = false
  }

  static func main() {
    let suite = "altboard.learning.test." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { fatalError("No test defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }

    precondition(!ConfirmedChoiceLearning.rememberConfirmedChinese("hello", defaults: defaults))
    precondition(!ConfirmedChoiceLearning.rememberConfirmedChinese("", defaults: defaults))
    precondition(ConfirmedChoiceLearning.chineseCounts(defaults: defaults).isEmpty)
    precondition(ConfirmedChoiceLearning.rememberConfirmedChinese("佢", defaults: defaults))
    precondition(ConfirmedChoiceLearning.rememberConfirmedChinese("佢", defaults: defaults))
    precondition(ConfirmedChoiceLearning.rememberConfirmedChinese("の", defaults: defaults))
    precondition(ConfirmedChoiceLearning.rememberConfirmedChinese("食花生", defaults: defaults))
    let seen = ConfirmedChoiceLearning.chineseCounts(defaults: defaults)
    precondition(seen["佢"] == 2 && seen["の"] == 1 && seen["食花生"] == 1)
    precondition(ConfirmedChoiceLearning.chinesePreference("佢", counts: seen) == 2)
    typealias Learning = ConfirmedChoiceLearning
    typealias Hidden = Learning.HiddenWords
    let cantoneseKey = "test.cantonese"
    defaults.set(["de|dient": 8, "und|deient": 2, "en|didn't": 4, "en|dient": 1],
                 forKey: Learning.latinKey)
    let words = Learning.words(defaults: defaults, cantoneseKey: cantoneseKey)
    precondition(words.first?.language == "de" && words.first?.text == "dient")
    let search = Learning.Search("DIDNT")
    precondition(words.filter { search.matches($0.text) }.map(\.id) == ["en|didn't"])
    precondition(Learning.Search("didn’t").matches("didn't"))
    precondition(Learning.Search("EIEN").matches("deient"))
    precondition(Learning.Search("花").matches("食花生"))
    let german = words.first { $0.id == "de|dient" }!
    precondition(!Learning.forget(german, defaults: nil, cantoneseKey: cantoneseKey))
    defaults.set(["en|other": 1, "de|dient": 9, "en|dient": 1], forKey: Learning.latinKey)
    precondition(Learning.forget(german, defaults: defaults, cantoneseKey: cantoneseKey))
    precondition(Learning.latinCounts(defaults: defaults) == ["en|other": 1, "en|dient": 1])
    precondition(Learning.chineseCounts(defaults: defaults) == seen)
    defaults.set(["佢|keoi5": 3, "佢哋|keoi5 dei6": 2], forKey: cantoneseKey)
    defaults.set(["stroke|佢": 1, "quick|佢哋": 2], forKey: Learning.shapeWordKey)
    defaults.set(["nm|佢": 2], forKey: Learning.strokePrefixKey)
    let all = Learning.words(defaults: defaults, cantoneseKey: cantoneseKey)
    precondition(all.filter { $0.text == "佢哋" }.count == 1)
    let chinese = words.first { $0.text == "佢" }!
    precondition(Learning.forget(chinese, defaults: defaults, cantoneseKey: cantoneseKey))
    precondition(Learning.chineseCounts(defaults: defaults)["佢"] == nil)
    precondition(defaults.dictionary(forKey: cantoneseKey) as? [String: Int] == ["佢哋|keoi5 dei6": 2])
    precondition(defaults.dictionary(forKey: Learning.shapeWordKey) as? [String: Int] == ["quick|佢哋": 2])
    precondition(defaults.dictionary(forKey: Learning.strokePrefixKey)?.isEmpty == true)

    precondition(!Hidden.setHidden(true, word: "invalid@word", defaults: defaults))
    precondition(!Hidden.setHidden(true, word: "word", defaults: nil))
    for word in ["Dient", "deient", "DIENT", "can’t", "schön"] {
      precondition(Hidden.setHidden(true, word: word, defaults: defaults))
    }
    let hidden = Hidden(defaults: UserDefaults(suiteName: suite))
    precondition(hidden.words.count == 4 && !hidden.allows("DIENT"))
    precondition(!hidden.allows("deient") && !hidden.allows("es dient"))
    precondition(hidden.allows("diente") && hidden.allows("didn't"))
    precondition(!hidden.allows("can't") && hidden.allows("cant"))
    precondition(!hidden.allows("Schön") && hidden.allows("schon"))
    precondition(Hidden.setHidden(false, word: "dient", defaults: defaults))
    precondition(Hidden(defaults: defaults).allows("Dient"))
    precondition(Learning.latinCounts(defaults: defaults)["en|dient"] == 1)
    let samples = ["佢", "の", "日本語", "안녕", "élève", "Привіт", "κόσμος", "مرحبا", "हिन्दी"]
    for word in samples {
      precondition(Hidden.setHidden(true, word: word, defaults: defaults))
    }
    let multilingual = Hidden(defaults: defaults)
    precondition(samples.allSatisfy { !multilingual.allows($0) })
    precondition(multilingual.allows("佢哋") && multilingual.allows("eleve"))
    var choices = [Candidate(text: "佢"), Candidate(text: "佢哋"), Candidate(text: "の")]
    multilingual.filter(&choices)
    precondition(choices.map(\.text) == ["佢哋"] && choices[0].requiresSelection)
    precondition(Hidden.setHidden(false, word: "佢", defaults: defaults))
    var restored = [Candidate(text: "佢"), Candidate(text: "の")]
    Hidden(defaults: defaults).filter(&restored)
    precondition(restored.map(\.text) == ["佢"] && !restored[0].requiresSelection)

    var counts: [String: Int] = ["old": 200, "rare": 1]
    counts = ConfirmedChoiceLearning.increment(
      "new", in: counts, maximum: 300, trimAt: 20, retain: 10, ageAtTotal: 150
    )
    precondition(counts["old"] == 100 && counts["new"] == 1 && counts["rare"] == nil)
    var bounded: [String: Int] = [:]
    for index in 0..<16 {
      bounded = ConfirmedChoiceLearning.increment(
        "word-\(index)", in: bounded, trimAt: 12, retain: 8, ageAtTotal: 99999
      )
    }
    precondition(bounded.count <= 12)
    let unchanged = ConfirmedChoiceLearning.increment("", in: bounded)
    precondition(unchanged == bounded)
    precondition(ConfirmedChoiceLearning.chinesePreference("none", counts: seen) == 0)
    let normal = ChineseShapeRanking.score(
      priority: 100, variant: 3, preferred: 3, count: 0, exact: true
    )
    let boosted = ChineseShapeRanking.score(
      priority: 100, variant: 3, preferred: 3, count: 0,
      exact: true, sharedCount: 5
    )
    let prefix = ChineseShapeRanking.score(
      priority: 100, variant: 3, preferred: 3, count: 0,
      exact: false, sharedCount: 8
    )
    precondition(boosted < normal && normal < prefix)
    print("Confirmed selection learning verified")
  }
}
