"""Continuation suggestions must own the complete caret and visible candidate."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
LAYOUT = (ROOT / 'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()


def body(name):
    return LAYOUT.split('private func ' + name, 1)[1].split('\n  private ', 1)[0]


class ContinuationOwnership(unittest.TestCase):
    def test_chinese_candidate_creation_uses_document_and_selection_proof(self):
        code = body('prepareCantoneseContinuations(')
        self.assertIn('let owner = self.proxy.shapeLiteralCaret()', code)
        self.assertIn('owner.before?.hasSuffix(text) == true', code)
        self.assertIn('self.nextCantoneseCaret = owner', code)
        self.assertNotIn('predictionAnchor', LAYOUT)

    def test_chinese_callback_captures_visible_owner_and_candidate(self):
        strip = LAYOUT.split('private var nextCantoneseCandidateStrip', 1)[1].split('private func', 1)[0]
        self.assertIn('let owner = self.nextCantoneseCaret', strip)
        self.assertIn('self.chooseContinuation(word, owner: owner)', strip)
        code = body('chooseContinuation(')
        self.assertIn('self.nextCantoneseWords.contains(text)', code)
        self.assertIn('owner == self.nextCantoneseCaret', code)
        self.assertIn('self.matchesContinuationCaret(owner)', code)
        self.assertLess(code.index('self.matchesContinuationCaret(owner)'), code.index('self.proxy.insertText(text)'))

    def test_latin_lookup_is_bound_to_caret_and_does_not_run_again_on_tap(self):
        code = body('updateCandidates()')
        self.assertIn('let owner = self.proxy.shapeLiteralCaret()', code)
        self.assertIn('after: owner.before', code)
        self.assertIn('self.nextLatinCaret = self.nextLatinWords.isEmpty ? nil : owner', code)
        code = body('chooseLatinContinuation(')
        self.assertNotIn('nextWords(', code)
        for guard in ('owner == self.nextLatinCaret', 'self.matchesContinuationCaret(owner)',
                      'self.nextLatinWords.contains(where:', 'self.canSelectSuggestion(choice.text)'):
            self.assertIn(guard, code)

    def test_both_languages_clear_on_caret_change_or_cursor_tracking(self):
        change = LAYOUT.split('.onChange(of: self.keyboardState.textContextRevision)', 1)[1].split('.onDisappear', 1)[0]
        self.assertIn('self.matchesContinuationCaret(self.nextCantoneseCaret)', change)
        self.assertIn('self.clearCantoneseContinuations()', change)
        cursor = body('beginCursorTracking()')
        self.assertIn('self.clearCantoneseContinuations()', cursor)
        self.assertIn('self.clearLatinContinuations()', cursor)

    def test_ownership_check_has_no_suffix_only_fallback(self):
        code = body('matchesContinuationCaret(')
        self.assertIn('at: owner, current: self.proxy.shapeLiteralCaret()', code)
        self.assertNotIn('hasSuffix', code)
