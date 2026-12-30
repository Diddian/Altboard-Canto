"""Regression contracts for the user-facing phrase route and document safety."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


class PhraseSuggestionsTest(unittest.TestCase):
    def test_phrase_is_an_explicit_candidate_not_automatic_correction(self):
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        strip = layout.split("private func candidateStrip(", 1)[1].split(
            "private var expandedLatinCandidateGrid:", 1
        )[0]
        self.assertIn("!prioritizesChinese || isCanonicalCase ? proposedPhrase : nil", strip)
        self.assertIn("self.suggestionCell(phrase.replacement", strip)
        self.assertIn("self.chooseLatinPhrase(phrase, context: phraseContext, owner: suggestionOwner)", strip)
        self.assertIn("LatinPhraseSuggestionPolicy.isDistinctCompletion(", strip)
        self.assertIn("[visiblePhrase?.replacement, visibleCase].compactMap", strip)
        self.assertNotIn("LatinPhraseSuggestionPolicy", layout.split(
            "private func applyAutomaticLatinCorrection", 1
        )[1].split("private func handleReturn", 1)[0])

    def test_exact_emoji_stays_visible_beside_text_or_first_cantonese_candidate(self):
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        strip = layout.split("private func candidateStrip(", 1)[1].split(
            "private var expandedLatinCandidateGrid:", 1
        )[0]
        self.assertIn("geometry.size.width / 3", strip)
        self.assertIn("self.typingEmojiCell(emoji, context: typedContext", strip)
        self.assertLess(strip.index("self.suggestionCell(phrase.replacement"),
                        strip.index("self.typingEmojiCell(emoji, context: typedContext"))
        self.assertLess(strip.index("self.typingEmojiCell(emoji, context: typedContext"),
                        strip.index("self.suggestionCell(visibleCase"))
        self.assertIn("if candidate.id == self.candidates.first?.id, prioritizesChinese, !isCanonicalCase, let emoji, let typedContext", strip)
        self.assertIn("!prioritizesChinese || self.candidates.isEmpty || isCanonicalCase", strip)
        self.assertIn("distinctCaseCorrection(", strip)

    def test_candidate_context_is_only_requested_for_an_eligible_proposal(self):
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        strip = layout.split("private func candidateStrip(", 1)[1].split(
            "private var expandedLatinCandidateGrid:", 1
        )[0]
        self.assertIn("let typedContext = phrase != nil || canOfferExactEmoji", strip)
        gate = strip.split("let canOfferExactEmoji =", 1)[1].split("let typedContext", 1)[0]
        self.assertIn("!self.usesShapeMode", gate)
        self.assertIn("!self.isCursorTracking", gate)
        self.assertIn("self.keyboardState.hostInputTraits.allowsManualTextSuggestions", gate)
        self.assertNotIn("disallowsAutoCorrection", gate)
        self.assertIn("? self.proxy.shapeLiteralCaret() : nil", strip)

    def test_stale_host_cursor_and_selection_are_checked_before_writes(self):
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        chooser = layout.split("private func chooseLatinPhrase", 1)[1].split(
            "private func candidateStrip(", 1
        )[0]
        self.assertIn("epoch == self.keyboardState.documentEpoch", chooser)
        self.assertIn("self.currentLatinPhrase == match", chooser)
        self.assertIn("self.canSelectSuggestion(match.replacement)", chooser)
        self.assertIn("self.proxy.replaceExplicitSuggestion(match.source, match.replacement, owner, .phrase)", chooser)
        controller = source("SayboardKeyboard/KeyboardViewController.swift").split(
            "replaceExplicitSuggestion:", 1
        )[1].split("canDeleteBackward:", 1)[0]
        self.assertIn("current == expected", controller)
        self.assertIn("before: current.before, after: current.after, selection: selection", controller)
        self.assertLess(controller.index("LatinPhraseSuggestionPolicy.canReplace"),
                        controller.index("self.applyTrailingTextReplacement"))

    def test_general_contextual_candidates_use_selected_offline_language_resources(self):
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        chooser = layout.split("private var currentLatinPhrase:", 1)[1].split(
            "private func candidateStrip(", 1
        )[0]
        self.assertIn("self.contextualPhraseAnchor == context", chooser)
        self.assertIn("suggestion(before: context, caseOnly: true)", chooser)
        self.assertIn("hostInputTraits.allowsManualTextSuggestions", chooser)
        self.assertIn("self.contextualPhraseEpoch == self.keyboardState.documentEpoch", chooser)
        self.assertNotIn(".contextualPhrase(before:", chooser)
        self.assertIn("contextualPhrase(before: context, preferred: preferred)", layout)
        latin = source("SayboardKeyboard/LatinWordSuggestions.swift")
        provider = latin.split("func contextualPhrase(", 1)[1].split("func recognizesWholeWord(", 1)[0]
        self.assertIn("available: UITextChecker.availableLanguages", provider)
        self.assertIn("contextWeights(", provider)
        self.assertIn("guesses(forWordRange: range, in: context", provider)
        policy = source("Shared/LatinPhraseSuggestionPolicy.swift")
        self.assertIn("variants(typed, Array(tokens.prefix(index))", policy)
        self.assertIn("best.score - $0.score >= 4", policy)

    def test_reviewed_vocabulary_contains_requested_two_and_three_word_cases(self):
        policy = source("Shared/LatinPhraseSuggestionPolicy.swift")
        for phrase in ("black heart", "Hong Kong", "New York City"):
            self.assertIn(f'"{phrase}"', policy)
        self.assertIn("LatinWordSuggestionPolicy.oneEditApart", policy)
        self.assertIn("before.suffix(48)", policy)
        self.assertIn("changes.count == 1", policy)

    def test_exact_place_spelling_and_flag_aliases_work_without_english_preference(self):
        phrase = source("Shared/LatinPhraseSuggestionPolicy.swift")
        index = source("SayboardKeyboard/EmojiTypingIndex.swift")
        catalog = source("SayboardKeyboard/EmojiCatalog.swift")
        layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        controller = source("SayboardKeyboard/KeyboardViewController.swift")
        self.assertIn("entries.first(where: { $0.words == normalized })", phrase)
        self.assertIn("exact.isProperName, source != exact.surface", phrase)
        self.assertIn("entry.isProperName || allowsEnglishPhrases", phrase)
        self.assertNotIn("if changes.isEmpty", phrase)
        self.assertIn("Self.flagRegionCode(entry.emoji)", index)
        self.assertIn("Self.unambiguousFlagCodes.contains(code)", index)
        self.assertIn("self.flagCodes[word]", index)
        self.assertIn("shortenedCLDRRegionSuffixes", index)
        self.assertIn(".merging(regionNames) { first, _ in first }", index)
        self.assertIn('name: "flag: Hong Kong SAR China", emoji: "🇭🇰", keywords: "香港"', catalog)
        self.assertIn('allowsEnglishPhrases: LatinWordSuggestionPolicy.preferredCodes(preferred).contains("en")', layout)
        self.assertIn("allowsEnglishPhrases: allowsEnglish", controller)
        choose_emoji = layout.split("private func chooseTypingEmoji", 1)[1].split(
            "private func choose(_ candidate:", 1
        )[0]
        self.assertIn("self.keyboardState.documentEpoch == owner.epoch", choose_emoji)
        self.assertIn("self.proxy.replaceExplicitSuggestion(word, emoji, owner, .emoji)", choose_emoji)
