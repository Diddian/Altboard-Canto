"""Source wiring regression: swipe replacement and whole-word undo own their caret."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parent.parent
LAYOUT = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()


def body(name):
    return LAYOUT.split("private func " + name, 1)[1].split("\n  private ", 1)[0]


class SwipeCaretOwnershipTests(unittest.TestCase):
    def test_commit_captures_proven_post_insertion_before_showing_alternatives(self):
        code = body("commitSwipe(")
        self.assertIn("let beforeInsertion = self.proxy.shapeLiteralCaret()", code)
        self.assertLess(code.index("self.proxy.insertText(payload)"), code.index("rebaseAfterOwnInsertion("))
        self.assertIn("self.swipeAlternatives = self.swipeCaret == nil ? [] : adjusted", code)

    def test_context_revision_invalidates_stale_alternatives(self):
        segment = LAYOUT.split(".onChange(of: self.keyboardState.textContextRevision)", 1)[1].split(".onDisappear", 1)[0]
        self.assertIn("!self.hasOwnedSwipeContext(self.swipeCaret)", segment)
        self.assertIn("self.clearSwipeAlternatives()", segment)

    def test_old_suggestion_closure_cannot_rewrite_another_identical_suffix(self):
        strip = LAYOUT.split("private var swipeCandidateStrip", 1)[1].split("private func", 1)[0]
        self.assertIn("let owner = self.swipeCaret", strip)
        self.assertIn("self.acceptSwipeAlternative(value, owner: owner)", strip)
        self.assertIn("owner == self.swipeCaret", body("acceptSwipeAlternative("))
        self.assertIn("self.hasOwnedSwipeContext(owner)", body("acceptSwipeAlternative("))

    def test_whole_word_undo_requires_caret_not_only_suffix(self):
        code = body("interceptAlphabeticDelete()")
        self.assertIn("self.hasOwnedSwipeContext(self.swipeCaret)", code)
        self.assertLess(code.index("self.hasOwnedSwipeContext"), code.index("self.proxy.deleteBackward()"))
        self.assertIn("return false", code)

    def test_owner_checks_full_caret_and_retains_suffix_guard(self):
        code = body("hasOwnedSwipeContext(")
        self.assertIn("at: owner, current: self.proxy.shapeLiteralCaret()", code)
        self.assertIn('owner?.before?.hasSuffix(word + " ") == true', code)
