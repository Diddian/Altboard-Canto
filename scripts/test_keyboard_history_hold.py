from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class HistoryAndHold(unittest.TestCase):
    def test_history_does_not_mount_keyboard_practice_or_intercept_taps(self):
        src = read("Sayboard/Views/HistoryListView.swift")
        for legacy in ("keyboardTestingField", "Try your keyboard here", "isKeyboardTestFocused", "safeAreaInset"):
            self.assertNotIn(legacy, src)
        self.assertIn("ForEach(self.records)", src)
        self.assertIn("self.loadRecordsIfChanged()", src)
        self.assertIn("saveCorrectedTranscript(", src)
    def test_optional_keyboard_test_only_inside_collapsible_settings(self):
        src = read("Sayboard/Views/KeyboardSettingsView.swift")
        group = src.split("KeyboardTestPreview(", 1)[1].split('Label("Keyboard Preview"', 1)[0]
        self.assertIn("SettingsKeyboardPracticeField()", group)
        self.assertIn("HistoryKeyboardTestSession.setFocused(false)", src)
        self.assertIn("self.isKeyboardTestFocused && phase == .active", src)
        self.assertIn('"Close test keyboard and clear test text"', src)
    def test_faster_hold_shared_across_keys_and_emoji(self):
        policy = read("Shared/KeyboardInteractionPolicy.swift")
        self.assertIn("defaultHoldMilliseconds = 250", policy)
        self.assertIn("holdRange = 150...800", policy)
        self.assertIn("holdStep = 25", policy)
        for f in ("AIButton.swift", "KeyButton.swift", "TranslateToggleButton.swift", "EmojiKeyboardView.swift"):
            self.assertIn("SharedSettings().keyboardHoldMilliseconds", read("SayboardKeyboard/Views/" + f))
        self.assertIn("holdMilliseconds(newValue)", read("Shared/SharedSettings.swift"))

if __name__ == "__main__":
    unittest.main()
