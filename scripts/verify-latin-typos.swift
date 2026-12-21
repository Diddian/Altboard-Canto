import Foundation
@main
struct VerifyTypos {
  @MainActor static func main() {
    typealias P = LatinWordSuggestionPolicy
    let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map(String.init) }
    let geometry = P.TypingGeometry(rows: rows)
    let contractions = P.Contractions(LatinSwipeDecoder.englishContractions)
    for word in ["didn't", "Didn’t", "DIDN'T", "couldn’t", "we’re"] {
      precondition(contractions.contains(word))
      precondition(P.trailingWord(in: "I " + word) == word)
      precondition(contractions.completion(for: word, codes: ["en", "de"]) == nil)
    }
    for (input, expected) in [("didnt", "didn't"), ("Didnt", "Didn't"), ("wouldnt", "wouldn't")] {
      let word = contractions.completion(for: input, codes: ["de", "en"])
      precondition(word == expected)
      let ranked = P.rankCorrections(for: input, candidates: [
        .init(text: word!, language: "en", evidence: 55)
      ], geometry: geometry)
      precondition(P.confidentCorrection(ranked, typed: input) == expected)
    }
    for word in ["dient", "deient", "were", "well", "ill", "wont", "cant", "DIDNT", "diDnt"] {
      precondition(contractions.completion(for: word, codes: ["en"]) == nil)
    }
    precondition(contractions.completion(for: "didnt", codes: ["de"]) == nil)
    let cases: [(String,String)] = [("chexk","check"), ("ajd","and"), ("spelk","spell"), ("chrck","check"), ("possobky","possibly"), ("missspells","misspells"), ("clrrectin","correction"), ("transpsoeing","transposing"), ("connectedwords","connected words"), ("connectonedwords","connected words"), ("somepeolpe","some people"), ("schriben","schreiben"), ("verfugbar","verfügbar")]
    for (typed, correct) in cases {
      let ranked = P.rankCorrections(for: typed, candidates: [
        .init(text: correct, language: "en", evidence: 48),
        .init(text: "incorrect", language: "en", evidence: 30),
        .init(text: "tomorrow", language: "en", evidence: 45)
      ], geometry: geometry)
      print(typed, ranked.first?.candidate.text ?? "NONE", ranked.first?.cost ?? -1, P.confidentCorrection(ranked, typed: typed) ?? "suggest-only")
      precondition(ranked.first?.candidate.text == correct)
      precondition(P.confidentCorrection(ranked, typed: typed) == correct)
    }
    let ambiguous = P.rankCorrections(for: "helo", candidates: [.init(text:"hello",language:"en",evidence:40), .init(text:"help",language:"en",evidence:40)], geometry: geometry)
    precondition(P.confidentCorrection(ambiguous, typed: "helo") == nil)
    let names = P.rankCorrections(for:"ABCD",candidates:[.init(text:"ABCDs",language:"en",evidence:70)],geometry:geometry)
    precondition(P.confidentCorrection(names,typed:"ABCD") == nil)
    let compound = P.rankCorrections(for: "gutenmorgen", candidates:[.init(text:"Guten Morgen",language:"de",evidence:65)], geometry:geometry)
    precondition(P.confidentCorrection(compound,typed:"gutenmorgen") == nil)
    let dictionary = ["connected", "words", "some", "people", "good", "morning", "very", "much", "indeed", "household", "house", "hold"]
    func known(_ s: String)->String? { dictionary.contains(s) ? s : nil }
    func nearby(_ s: String)->[String] { P.rankCorrections(for:s,candidates:dictionary.map{.init(text:$0,language:"en",evidence:30)},geometry:geometry).map(\.candidate.text) }
    for (typed, expected) in [("connectedwords","connected words"),("connectonedwords","connected words"),("somepeolpe","some people"),("goodmorning","good morning"),("verymuchindeed","very much indeed")] {
      let found = P.joinedWordCorrections(for:typed,known:known,nearby:nearby)
      print(typed,found)
      precondition(found.contains(expected))
    }
    precondition(P.joinedWordCorrections(for:"household",known:known,nearby:nearby).isEmpty)
    precondition(P.canAutomaticallyReplace("chexk",before:"please chexk",after:nil,selection:nil))
    precondition(!P.canAutomaticallyReplace("chexk",before:"test@chexk",after:nil,selection:nil))
    precondition(!P.canAutomaticallyReplace("chexk",before:"please chexk",after:"ing",selection:nil))
    precondition(!P.canAutomaticallyReplace("chexk",before:"please chexk",after:nil,selection:"selected"))
    precondition(!P.canAutomaticallyReplace("chexk",before:"please different",after:nil,selection:nil))
    let competing = P.rankCorrections(for: "clrrectin", candidates: [
      .init(text: "correct in", language: "en", evidence: 60),
      .init(text: "correction", language: "en", evidence: 48)
    ], geometry: geometry)
    precondition(P.confidentCorrection(competing, typed: "clrrectin") == "correction")
    let repeated = P.rankCorrections(for: "missspells", candidates: [
      .init(text: "miss spells", language: "en", evidence: 55),
      .init(text: "misspells", language: "en", evidence: 31)
    ], geometry: geometry)
    precondition(repeated.first?.candidate.text == "misspells")
    precondition(P.confidentCorrection(repeated, typed: "missspells") == nil)
    precondition(P.corpusEvidence(12_997_637_966) - P.corpusEvidence(50_022_454) >= 14)
    precondition(!P.reliableBoundaryWord(frequency: 263_117, topFrequency: 23_135_851_162))
    precondition(P.reliableBoundaryWord(frequency: 28_448_231, topFrequency: 23_135_851_162))
    // Recovery must distinguish strong contextual evidence from a merely
    // frequent guess. These are synthetic inputs, not stored user typing.
    let recoveryCases: [(String, String, Int, Int)] = [
      ("sowmfjifn", "something", 53, P.recoveryContextEvidence(weight: 4)),
      ("righrbkow", "right now", 59, P.recoveryContextEvidence(weight: 0, phraseWeight: 3)),
      ("ibtyoe", "I type", 60, P.recoveryContextEvidence(weight: 3, phraseWeight: 3)),
      ("xcontexgually", "contextually", 40, 0)
    ]
    for (input, expected, evidence, context) in recoveryCases {
      let options: [P.CorrectionCandidate] = [
        .init(text: expected, language: "en", evidence: evidence, contextEvidence: context),
        .init(text: "highbrow", language: "en", evidence: 30),
        .init(text: "bowfin", language: "en", evidence: 27),
        .init(text: "subtype", language: "en", evidence: 36)
      ]
      let recovered = P.rankCorrections(for: input, candidates: options,
                                        geometry: geometry, allowRecovery: true)
      precondition(recovered.first?.candidate.text == expected, "Recovery: \(input)")
      precondition(P.confidentCorrection(recovered, typed: input) == expected)
    }
    let unsupported = P.rankCorrections(for: "sowmfjifn", candidates: [
      .init(text: "something", language: "en", evidence: 53)
    ], geometry: geometry, allowRecovery: true)
    precondition(unsupported.first?.candidate.text == "something")
    precondition(P.confidentCorrection(unsupported, typed: "sowmfjifn") == nil)
    let protected = P.rankCorrections(for: "gutenmorgen", candidates: [
      .init(text: "Guten Morgen", language: "de", evidence: 60, contextEvidence: 180)
    ], geometry: geometry, allowRecovery: true)
    precondition(P.confidentCorrection(protected, typed: "gutenmorgen") == nil)
    precondition(P.recoveryContextEvidence(weight: 99, phraseWeight: 99) == 180)
    if CommandLine.arguments.count > 1 {
      verifyCorpus(URL(fileURLWithPath: CommandLine.arguments[1]), geometry: geometry)
    }
    print("weighted typo, joined words, ambiguity and replacement guards PASS")
  }

  @MainActor static func verifyCorpus(_ url: URL, geometry: LatinWordSuggestionPolicy.TypingGeometry) {
    typealias P = LatinWordSuggestionPolicy
    let lexicon = SwipeWordLexicon(resourceURL: url)
    precondition(lexicon.wordCount > 10000)
    let frequent = lexicon.frequentRecoveryWords(for: "sowmfjifn")
    precondition(frequent.count <= 216)
    precondition(frequent.contains { $0.word == "something" })
    let longRecovery = lexicon.frequentRecoveryWords(for: "xcontexgually")
    precondition(longRecovery.count <= 216)
    precondition(longRecovery.contains { $0.word == "contextually" })
    func pool(_ input: String) -> [P.CorrectionCandidate] {
      lexicon.correctionPool(for: input, geometry: geometry).map {
        .init(text: $0.word, language: "en", evidence: P.corpusEvidence($0.frequency))
      }
    }
    for (input, expected) in [("chexk", "check"), ("ajd", "and"), ("spelk", "spell"),
                             ("possobky", "possibly"), ("clrrectin", "correction"),
                             ("transpsoeing", "transposing")] {
      precondition(lexicon.contains(expected), "Corpus missing word \(expected)")
      precondition(pool(input).contains { $0.text == expected }, "Corpus missing candidate \(expected)")
    }
    func known(_ word: String) -> String? {
      guard let count = lexicon.frequency(of: word),
            P.reliableBoundaryWord(frequency: count, topFrequency: lexicon.frequency(of: "the") ?? 1)
      else { return nil }
      return word
    }
    for (input, expected) in [("connectedwords", "connected words"),
                             ("connectonedwords", "connected words"), ("somepeolpe", "some people")] {
      let joined = P.joinedWordCorrections(for: input, known: known, nearby: { word in
        P.rankCorrections(for: word, candidates: pool(word), geometry: geometry, limit: 3)
          .filter { $0.cost <= 190 && known($0.candidate.text) != nil }.map(\.candidate.text)
      })
      precondition(joined.contains(expected), "Corpus split \(input): \(joined)")
    }
    print("Offline dictionary retrieval and joined-word candidates PASS")
  }
}
