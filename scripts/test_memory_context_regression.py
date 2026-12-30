from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
class MemoryContextTests(unittest.TestCase):
    def test_preference_evidence_is_explicit_only_and_ordinary_usage_is_retained(self):
        source=(ROOT/'SayboardKeyboard/JyutpingDictionary.swift').read_text()
        body=source.split('func remember(_ candidate: JyutpingCandidate',1)[1].split('private func loadShortPrefixCoverage',1)[0]
        self.assertIn('if explicitSelection, let typed',body)
        self.assertIn('else if explicitSelection, let typed',body)
        self.assertIn('CantoneseSchemePreference.recordingSelection(',body)
        self.assertIn('ConfirmedChoiceLearning.rememberConfirmedChinese(',body)
    def test_personal_phrase_cache_includes_order_that_drives_sql(self):
        source=(ROOT/'SayboardKeyboard/JyutpingDictionary.swift').read_text()
        body=source.split('private func personalPhraseCandidates',1)[1].split('func ',1)[0]
        self.assertLess(body.index('CantoneseSchemePreference.lookupOrder'),body.index('cache.columns == columns'))
        self.assertIn('self.personalPhraseCache = (input, columns, result)',body)
    def test_punctuation_keeps_pending_expressive_input_not_only_long_input(self):
        layout=(ROOT/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
        self.assertIn('literal.count > 96 || CantoneseExpressiveTyping.hasExpressiveShape(literal)',layout)
        self.assertIn('self.longPunctuationInput == input',layout)
        self.assertIn('self.proxy.shapeLiteralCaret() == owner',layout)
    def test_expanded_long_candidates_have_full_width_multiline_rows(self):
        layout=(ROOT/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
        body=layout.split('private var expandedCandidateGrid:',1)[1].split('private var canAddVocabulary:',1)[0]
        self.assertIn('self.expandedPhraseRow', body)
        phrase=body.split('private func expandedPhraseRow',1)[1]
        self.assertIn('.fixedSize(horizontal: false, vertical: true)',phrase)
        self.assertIn('candidate.isPartialLongPhrase ? "≈ "',phrase)
        self.assertIn('minHeight: 44',phrase)
    def test_late_sentence_candidates_do_not_prepend_to_current_word_candidates(self):
        layout=(ROOT/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
        strip=layout.split('private func candidateStrip(',1)[1].split('private var expandedLatinCandidateGrid:',1)[0]
        self.assertLess(strip.index('ForEach(self.candidates)'),strip.index('ForEach(self.spacedOffers'))
        self.assertIn('self.choose(candidate, expectedOwner: renderedOwner)',strip)
    def test_explicit_cantonese_has_distinct_post_host_receipt(self):
        controller=(ROOT/'SayboardKeyboard/KeyboardViewController.swift').read_text()
        action=controller.split('replaceExplicitSuggestion:',1)[1].split('explicitLatinAnchor:',1)[0]
        self.assertLess(action.index('self.applyTrailingTextReplacement'),action.index('confirmsTrailingReplacement'))
        self.assertIn('current: self.currentShapeLiteralCaret()',action)
    def test_candidate_touch_identity_includes_canonical_candidate_not_just_glyph(self):
        layout=(ROOT/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
        self.assertIn('code: spelling + "|" + candidate.id',layout)
        self.assertIn('code: self.shapeBuffer + "|" + candidate.id',layout)
