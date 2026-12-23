"""Contract checks of the preview fidelity bug on the exact keyboard entry points."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SETTINGS = (ROOT / "Sayboard/Views/KeyboardSettingsView.swift").read_text()
TUTORIAL = (ROOT / "Sayboard/Views/Onboarding/KeyboardLayoutPreview.swift").read_text()
LIVE = (ROOT / "SayboardKeyboard/Views/TranslateToggleButton.swift").read_text()
POLICY = ROOT / "Shared/KeyboardPreviewPolicy.swift"
GLYPH = ROOT / "Sayboard/Views/KeyboardOutputPreviewGlyph.swift"
LABEL = ROOT / "Shared/KeyboardOutputControlLabel.swift"


class KeyboardPreviewParityTests(unittest.TestCase):
    def test_selected_output_is_not_hardcoded_and_uses_same_label_as_live_key(self):
        self.assertIn("KeyboardOutputControlLabel(", LIVE)
        self.assertTrue(GLYPH.exists())
        self.assertTrue(LABEL.exists())
        glyph = GLYPH.read_text()
        self.assertIn("KeyboardOutputControlLabel(", glyph)
        self.assertIn("SharedKey.voiceOutputTarget", glyph)
        self.assertIn("SharedKey.voiceCustomLanguage", glyph)
        self.assertIn("self.target.abbreviatedLabel(customLanguage: self.customLanguage)", LABEL.read_text())
        for consumer in (SETTINGS, TUTORIAL):
            self.assertIn("KeyboardOutputPreviewGlyph(", consumer)
            self.assertNotIn('Text("AUTO")', consumer)
        self.assertIn("PreferredVoiceLanguages.next(", LIVE)
        self.assertIn("LongPressGesture(", LIVE)

    def test_tutorial_gear_honors_saved_visibility_in_all_three_layouts(self):
        self.assertIn("SharedKey.keyboardShowSettingsKey", TUTORIAL)
        self.assertEqual(TUTORIAL.count("if self.showSettingsKey"), 3)
        self.assertEqual(TUTORIAL.count("if self.showOutputKey"), 3)
        self.assertIn(".accessibilityHidden(true)", TUTORIAL)
        self.assertNotIn("KeyboardHaptics.key(", TUTORIAL)

    def test_preview_ai_absence_distinguishes_keyboard_modes(self):
        self.assertTrue(POLICY.exists())
        for consumer in (SETTINGS, TUTORIAL):
            self.assertIn("KeyboardPreviewPolicy.showsAI(", consumer)
        self.assertIn("enabled && (hasUsableModel || kind == .alphabetic)", POLICY.read_text())


if __name__ == "__main__":
    unittest.main()
