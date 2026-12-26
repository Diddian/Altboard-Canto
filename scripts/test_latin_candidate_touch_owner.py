"""Source ownership regression; device touch delivery requires native QA."""
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[1]
LAYOUT=(ROOT/"SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
TOUCH=(ROOT/"SayboardKeyboard/Views/CantoneseSpellingInteraction.swift").read_text()
MODEL=(ROOT/"Shared/CantonesePersonalSpelling.swift").read_text()
HOST=(ROOT/"SayboardKeyboard/KeyboardViewController.swift").read_text()

class LatinCandidateTouchOwner(unittest.TestCase):
    def section(self, name, end):
        return LAYOUT.split(name,1)[1].split(end,1)[0]
    def test_compact_candidates_share_physical_owner(self):
        for marker in ("self.shapeLatinBuffer, width: width, showDivider: true, nativeTap: true",
                       "?? presentedLiteral, width: width, showDivider: true, nativeTap: true",
                       "phrase.replacement, width: width, showDivider: true, nativeTap: true",
                       "visibleCase, width: width, showDivider: true, nativeTap: explicitAnchor != nil",
                       "suggestion.text, width: width, showDivider: true, nativeTap: self.usesShapeMode || explicitAnchor != nil"):
            self.assertIn(marker,LAYOUT)
    def test_continuation_and_swipe_share_owner(self):
        for start,end in (("private var nextLatinCandidateStrip", "private func chooseLatinContinuation"),
                          ("private var swipeCandidateStrip", "private func clearSwipeAlternatives")):
            self.assertIn("nativeTap: true",self.section(start,end))
    def test_expanded_and_compact_share_single_action(self):
        grid=self.section("private var expandedLatinCandidateGrid","private var expandedShapeCandidateGrid")
        cell=self.section("private func suggestionCell","private func candidateTapIdentity")
        for source in (grid,cell):
            self.assertIn("Button(action: select)",source)
            self.assertIn("select: select",source)
            self.assertIn(".modifier(CandidateTap(",source)
    def test_tap_only_no_competing_pronunciation_timers(self):
        self.assertIn("mode: .tapOnly",TOUCH)
        self.assertIn("if mode == .tapOnly { tapReceiveAtStart = receive; return }",TOUCH)
        self.assertIn("guard mode == .spelling, active",MODEL)
        self.assertIn("if event == .select { self.select() }",TOUCH)
    def test_reuse_and_scroll_cancel(self):
        self.assertIn("!recognizer.accepts(identity, mode: mode)",TOUCH)
        self.assertIn("(touchIdentity ?? identity)?.matchesTouch(next)", TOUCH)
        self.assertIn("tapReceiveAtStart ?? receive", TOUCH)
        self.assertIn("model.move(distance:",TOUCH)
        self.assertIn("model.cancel()",TOUCH)
        self.assertIn("caret: enabled && explicitLatinAnchor == nil ? self.proxy.shapeLiteralCaret() : nil",LAYOUT)
        self.assertIn("self.keyboardState.documentEpoch.uuidString",LAYOUT)
    def test_cantonese_unchanged_and_not_double_wrapped(self):
        self.assertEqual(LAYOUT.count(".modifier(self.spellingHold(for:"),2)
        self.assertEqual(LAYOUT.count(".modifier(self.shapeSpellingHold(for:"),2)
        self.assertIn('code: "continuation"',LAYOUT)
        self.assertIn("nativeTap: Bool = false",LAYOUT)
        self.assertIn("readingTime: TimeInterval = 0.5",MODEL)
        self.assertIn("editTime: TimeInterval = 1.0",MODEL)
        for start,end in (("ForEach(Array(self.shapeCandidates.enumerated())","ForEach(Array(self.candidates.enumerated())"),
                          ("ForEach(Array(self.candidates.enumerated())","if (!prioritizesChinese")):
            self.assertNotIn("nativeTap: true",self.section(start,end))
    def test_host_replacement_gate_retained(self):
        owner=HOST.split("replaceExplicitLatinWord: {",1)[1].split("hongKongShorthand:",1)[0]
        self.assertLess(owner.index("expected.matches(current)"),owner.index("applyTrailingTextReplacement"))
        self.assertIn("self.keyboardState.documentEpoch == expected.epoch",owner)
        self.assertIn("self.refreshHostInputTraits()",owner)
        self.assertIn("allowsExplicitLatinTextSuggestions",owner)
        snapshot=HOST.split("private func currentExplicitLatinAnchor(",1)[1].split("private func makeKeyboardProxy",1)[0]
        self.assertIn("selection: document.selectedText",snapshot)
        self.assertIn("LatinWordSuggestionPolicy.canReplaceExplicitWord",snapshot)
        self.assertIn("document.isSecureTextEntry != true",snapshot)

if __name__=="__main__": unittest.main()
