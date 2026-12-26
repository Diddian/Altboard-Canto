import Foundation

@main
struct VerifyLatinSuggestions {
  static func main() {
    let choices = LatinWordSuggestionPolicy.checkerLocales(
      preferred: ["yue", "en", "de", "en"],
      available: ["de_DE", "fr_FR", "en_GB"]
    )
    precondition(choices.map(\.preference) == ["en", "de"])
    precondition(choices.map(\.identifier) == ["en_GB", "de_DE"])
    let installed = LatinWordSuggestionPolicy.checkerLocales(
      preferred: ["fr-CA", "es", "yue", "zh", "haw", "fr"],
      available: ["es_ES", "fr_FR", "haw_US", "zh_HK"]
    )
    precondition(installed.map(\.preference) == ["fr", "es", "haw"])
    precondition(LatinWordSuggestionPolicy.trailingWord(in: "Hello schöne") == "schöne")
    precondition(LatinWordSuggestionPolicy.trailingWord(in: "Hallo ") == nil)
    precondition(LatinWordSuggestionPolicy.swipeLeadingSeparator(in: "I") == " ")
    precondition(LatinWordSuggestionPolicy.swipeLeadingSeparator(in: "I think ") == "")
    precondition(LatinWordSuggestionPolicy.swipeLeadingSeparator(in: "Hallo!") == "")
    precondition(LatinWordSuggestionPolicy.swipeLeadingSeparator(in: "你好") == "")
    precondition(LatinWordSuggestionPolicy.trailingWord(in: "中文字") == nil)
    precondition(LatinWordSuggestionPolicy.canReplace("Hallo", in: "ja Hallo"))
    precondition(!LatinWordSuggestionPolicy.canReplace("Hallo", in: "ja Hallo "))
    let canEdit = LatinWordSuggestionPolicy.canReplaceExplicitWord
    precondition(canEdit("ok", "ja ok", nil, nil))
    precondition(canEdit("BERLN", "nach BERLN", " now", nil))
    precondition(canEdit("morgn", "am morgn", ". Danke", nil))
    precondition(canEdit("morgn", "am morgn", ".", nil))
    precondition(canEdit("verfugbar", "係verfugbar", "嗎", nil))
    precondition(canEdit("didn't", "I didn't", " go", ""))
    precondition(!canEdit("git", "git", "arren", nil))
    precondition(!canEdit("git", "git", nil, "arren"))
    precondition(!canEdit("git", "user@git", nil, nil))
    precondition(!canEdit("git", "git", ".de", nil))
    precondition(!canEdit("git", "https://git", nil, nil))
    precondition(!canEdit("git", "a#git", nil, nil))
    precondition(!canEdit("git", "git", "9", nil))
    precondition(!canEdit("git", "guitar", nil, nil))
    precondition(!canEdit("git", nil, nil, nil))
    let doc = UUID(), epoch = UUID()
    func anchor(_ before: String, _ after: String? = "", typed: String = "Eng",
                document: UUID? = nil, currentEpoch: UUID? = nil) -> LatinWordSuggestionPolicy.ExplicitAnchor {
      .init(typed: typed, document: document ?? doc, epoch: currentEpoch ?? epoch, before: before, after: after)
    }
    let full = anchor("A longer phrase Eng")
    precondition(full.matches(anchor("A longer phrase Eng"))) // full WhatsApp-style snapshot
    precondition(full.matches(anchor("phrase Eng"))) // shorter ChatGPT-style window
    precondition(anchor("phrase Eng").matches(full)) // window expands
    precondition(!full.matches(anchor("Eng"))) // unverified preceding boundary
    precondition(!full.matches(anchor("different Eng"))) // stale same token after cursor move
    precondition(!full.matches(anchor("A longer phrase Eng", "land"))) // larger identifier
    precondition(!full.matches(anchor("A longer phrase Eng", " next"))) // changed right side
    precondition(!full.matches(anchor("A longer phrase Eng", nil))) // known -> unavailable boundary
    precondition(!full.matches(anchor("A longer phrase Eng", document: UUID())))
    precondition(!full.matches(anchor("A longer phrase Eng", currentEpoch: UUID())))
    precondition(!full.matches(anchor("A longer phrase Eng", typed: "English")))
    let partial = anchor("A longer phrase Eng", " next words")
    precondition(partial.matches(anchor("phrase Eng", " next")))
    precondition(!partial.matches(anchor("phrase Eng", " other")))
    let german = anchor("Ich mag schöne", typed: "schöne")
    precondition(german.matches(anchor("mag schöne", typed: "schöne")))
    let unknown = LatinWordSuggestionPolicy.ExplicitAnchor(typed: "Eng", document: nil, epoch: epoch, before: "a phrase Eng", after: nil)
    precondition(unknown.matches(unknown))
    precondition(!unknown.matches(.init(typed: "Eng", document: nil, epoch: epoch, before: "phrase Eng", after: nil)))

    precondition(LatinWordSuggestionPolicy.matchCapitalization("hello", typed: "HEL") == "HELLO")
    let fallback = LatinWordSuggestionPolicy.fallbackCandidates(
      for: "recognitjon", dictionary: ["recognition", "recording", "typing"]
    )
    precondition(fallback == ["recognition"])
    precondition(LatinWordSuggestionPolicy.oneEditApart("halol", "hallo"))
    precondition(LatinWordSuggestionPolicy.oneEditApart("schriben", "schreiben"))
    precondition(!LatinWordSuggestionPolicy.oneEditApart("hello", "recognition"))
    precondition(LatinWordSuggestionPolicy.fallbackCandidates(
      for: "hello", dictionary: ["hello", "help"]
    ).isEmpty)
    precondition(LatinWordSuggestionPolicy.fallbackCandidates(
      for: "verfugbar", dictionary: ["verfügbar", "Vertrag"]
    ) == ["verfügbar"])
    precondition(LatinWordSuggestionPolicy.fallbackCandidates(
      for: "reco", dictionary: ["recognition", "recording", "recovery"]
    ).count == 3)
    let split = LatinWordSuggestionPolicy.splitPhraseCorrections(
      for: "somepeolpe", dictionary: ["some", "people", "someone", "other"]
    )
    precondition(split.contains("some people"),
                 "explicit split phrase correction should be offered: \(split)")
    precondition(LatinWordSuggestionPolicy.uniqueCorrection(["Berlin"], typed: "berln") == "Berlin")
    precondition(LatinWordSuggestionPolicy.uniqueCorrection(["form", "from"], typed: "frmo") == nil)
    precondition(LatinWordSuggestionPolicy.uniqueCorrection(["morgen", "Morgen"], typed: "morgn") == nil)
    precondition(LatinWordSuggestionPolicy.uniqueCorrection([], typed: "morgn") == nil)
    let words = ["good", "morning", "in", "Berlin", "Morgen", "gut", "house", "household"]
    precondition(LatinWordSuggestionPolicy.splitPhraseCorrections(
      for: "goodmorning", dictionary: words, limit: 1
    ) == ["good morning"])
    precondition(LatinWordSuggestionPolicy.splitPhraseCorrections(
      for: "inberlin", dictionary: words, limit: 1
    ) == ["in Berlin"])
    precondition(LatinWordSuggestionPolicy.splitPhraseCorrections(
      for: "Berlinin", dictionary: words, limit: 1
    ) == ["Berlin in"])
    precondition(LatinWordSuggestionPolicy.splitPhraseCorrections(
      for: "household", dictionary: words + ["hold"]
    ).isEmpty)
    print("Multilingual Latin suggestion safety verified")
  }
}
