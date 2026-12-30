"""Real call-site checks for mixed evidence and explicit casing; portable UI source gate."""
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]
class MixedLanguagePriorityTests(unittest.TestCase):
    def setUp(self):
        self.layout = (ROOT / 'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
        self.engine = (ROOT / 'SayboardKeyboard/LatinWordSuggestions.swift').read_text()
    def test_selected_language_rank_uses_exact_evidence(self):
        self.assertIn('LanguagePriority.latinIdentifiersForMixedEvidence(', self.layout)
        self.assertIn('exactChinese: exactChinese', self.layout)
        self.assertIn('languageSpecific: exactChinese', self.layout)
        self.assertIn('includeUnspecified: !languageSpecific', self.engine)
    def test_visible_case_and_flag_remain_independent_with_chinese_candidates(self):
        self.assertIn('suggestion(before: context, caseOnly: true)', self.layout)
        self.assertIn('!prioritizesChinese || isCanonicalCase ? proposedPhrase : nil', self.layout)
        self.assertIn('!prioritizesChinese || self.candidates.isEmpty || isCanonicalCase', self.layout)
        self.assertIn('prioritizesChinese, !isCanonicalCase, let emoji', self.layout)
    def test_explicit_safe_route_and_no_auto_edit(self):
        section = self.layout.split('private var currentLatinPhrase:', 1)[1].split('private func candidateStrip(', 1)[0]
        self.assertIn('hostInputTraits.allowsManualTextSuggestions', section)
        self.assertNotIn('disallowsAutoCorrection', section)
        self.assertIn('self.currentLatinPhrase == match', section)
        self.assertIn('self.proxy.explicitLatinAnchor(word)', section)
        self.assertIn('after: anchor.after, selection: nil', section)
        self.assertIn('epoch == self.keyboardState.documentEpoch', section)
        self.assertIn('replaceExplicitSuggestion', section)
        auto = self.layout.split('private func applyAutomaticLatinCorrection', 1)[1].split('private func handleReturn',1)[0]
        self.assertNotIn('caseOnly:', auto)
if __name__ == '__main__': unittest.main()
