"""Regression: presentation cannot depend on a transient host commit snapshot."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
def read(p): return (ROOT/p).read_text()
class LatinPresentation(unittest.TestCase):
    def test_strip_visibility_does_not_depend_on_anchor(self):
        layout=read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        strip=layout.split("private func candidateStrip(",1)[1].split("private var expandedLatinCandidateGrid",1)[0]
        self.assertIn("if let visibleCase {",strip)
        self.assertIn("self.usesShapeMode || self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions",strip)
        self.assertNotIn("prioritizesChinese || explicitAnchor == nil",strip)
        self.assertIn(".disabled(!self.usesShapeMode && explicitAnchor == nil)",strip)
    def test_grid_remains_visible_and_gates_mutation(self):
        layout=read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        grid=layout.split("private var expandedLatinCandidateGrid",1)[1].split("private var expandedShapeCandidateGrid",1)[0]
        self.assertIn("allowsExplicitLatinTextSuggestions ? self.expandedLatinSuggestions : []",grid)
        self.assertIn("guard let explicitAnchor else { return }",grid)
        self.assertIn(".disabled(explicitAnchor == nil)",grid)
    def test_capture_is_not_mic_state_and_commit_requires_active_window(self):
        host=read("SayboardKeyboard/KeyboardViewController.swift")
        capture=host.split("private func currentExplicitLatinAnchor(",1)[1].split("private func makeKeyboardProxy",1)[0]
        self.assertNotIn("dictationStartupVisible",capture)
        self.assertNotIn("window != nil",capture)
        mutation=host.split("replaceExplicitLatinWord:",1)[1].split("hongKongShorthand:",1)[0]
        self.assertIn("self.viewIfLoaded?.window != nil",mutation)
        self.assertLess(mutation.index("expected.matches(current)"),mutation.index("applyTrailingTextReplacement"))
    def test_explicit_default_composer_only_without_credential_hint(self):
        p=read("Shared/KeyboardInteractionPolicy.swift")
        h=read("Shared/KeyboardHostInputTraits.swift")
        self.assertIn("defaultReturn: self.returnKeyType == .default",h)
        self.assertIn("case .username:\n      return sendsMessage && ordinaryComposerKeyboard && ordinaryComposerContent",p)
        self.assertIn("case .protected, .oneTimeCode: return false",p)
        self.assertIn("manualAllowed || ((sendsMessage || defaultReturn)",p)
if __name__=="__main__": unittest.main()
