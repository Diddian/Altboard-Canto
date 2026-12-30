"""Source ownership guard; executable Swift fixtures live in verify-keyboard-core."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class HostCapitalization(unittest.TestCase):
    def setUp(self):
        self.policy = read("Shared/SentenceCapitalization.swift")
        self.controller = read("SayboardKeyboard/KeyboardViewController.swift")
        self.layout = read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        self.proxy = read("SayboardKeyboard/Views/KeyboardView.swift")

    def test_denied_or_missing_context_is_not_sentence_start(self):
        self.assertIn("guard contextAllowed else { return false }", self.policy)
        self.assertEqual(self.policy.count("guard let before = context() else {"), 2)
        self.assertEqual(self.policy.count("return hostHasText == false && !otherContextHasText()"), 2)
        self.assertIn("case .none: return false", self.policy)
        self.assertIn("case .allCharacters: return true", self.policy)
        self.assertIn("case .words:", self.policy)
        self.assertIn("return shouldUseUppercase(after: before)", self.policy)

    def test_live_access_before_context_read(self):
        block = self.controller.split("private func shouldUseHostAutomaticShift(", 1)[1].split("\n  private func", 1)[0]
        self.assertIn("live.secure == false", block)
        self.assertIn("cached == live.traits.suggestionAccess", block)
        self.assertIn("cached.canProbeContext", block)
        self.assertIn("!cached.taggedField", block)
        self.assertIn("!live.traits.prefersLowercase", block)
        self.assertIn("context: { proxy.documentContextBeforeInput }", block)
        self.assertIn("shouldUseHostAutomaticShift(in:", self.controller)

    def test_ordinary_host_uses_documented_default_mode_not_second_optional_read(self):
        block = self.controller.split("private func shouldUseHostAutomaticShift(", 1)[1].split("\n  private func", 1)[0]
        self.assertIn("switch live.traits.autocapitalizationType", block)
        self.assertNotIn("proxy.autocapitalizationType", block)
        self.assertIn("autocapitalizationType: proxy.autocapitalizationType ?? .sentences", self.controller)
        self.assertIn("case .none: mode = .none", block)
        self.assertIn("case .words: mode = .words", block)
        self.assertIn("case .sentences: mode = .sentences", block)
        self.assertIn("case .allCharacters: mode = .allCharacters", block)

    def test_missing_before_requires_explicit_empty_document_and_no_contradiction(self):
        block = self.controller.split("private func shouldUseHostAutomaticShift(", 1)[1].split("\n  private func", 1)[0]
        self.assertIn("hostHasText: live.traits.hasText", block)
        self.assertIn("proxy.documentContextAfterInput", block)
        self.assertIn("proxy.selectedText", block)
        self.assertIn("hostHasText == false && !otherContextHasText()", self.policy)
        self.assertLess(self.policy.index("guard contextAllowed else"), self.policy.index("otherContextHasText()"))
        self.assertIn("case .sentences:", self.policy)
        self.assertIn("case .words:", self.policy)

    def test_layout_uses_host_owner_not_ambiguous_nil(self):
        block = self.layout.split("private func refreshAutomaticShift()", 1)[1].split("\n  private func", 1)[0]
        self.assertIn("self.proxy.shouldUseAutomaticShift()", block)
        self.assertNotIn("SentenceCapitalization.shouldUseUppercase", block)
        self.assertIn("var shouldUseAutomaticShift: () -> Bool = { false }", self.proxy)
        self.assertIn("self.keyboardState.hostInputTraits.autocapitalizationType == .allCharacters", self.layout)

if __name__ == "__main__":
    unittest.main()
