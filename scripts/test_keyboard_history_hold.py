from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class HistoryAndHold(unittest.TestCase):
    def test_history_mounts_inline_keyboard_practice_without_intercepting_record_taps(self):
        src = read("Sayboard/Views/HistoryListView.swift")
        records, field = src.split("private struct HistoryKeyboardPracticeField", 1)
        self.assertIn("HistoryKeyboardPracticeField()", records)
        self.assertIn('TextField("Try your keyboard here"', field)
        self.assertNotIn('Label("Keyboard"', field)
        self.assertIn(".safeAreaInset(edge: .bottom, spacing: 0)", records)
        self.assertIn("if self.editingRecordID == nil", records)
        self.assertNotIn("HistoryKeyboardPracticeField()", records.split("private var recordsList:", 1)[1])
        self.assertIn("ForEach(self.records)", records)
        self.assertIn("self.loadRecordsIfChanged()", records)
        self.assertIn("saveCorrectedTranscript(", records)
        self.assertIn("HistoryKeyboardTestSession.setFocused(false)", field)
        self.assertIn("self.isKeyboardTestFocused && phase == .active", field)

    def test_preview_is_rendered_under_customization_without_a_test_field(self):
        src = read("Sayboard/Views/KeyboardSettingsView.swift")
        self.assertIn("DisclosureGroup(isExpanded: self.$showsKeyboardCustomization)", src)
        customization_controls, group = src.split("      if self.showsKeyboardCustomization {", 1)
        group = group.split("        LearningDataSettingsView()", 1)[0]
        self.assertIn("KeyboardCustomizationView(", customization_controls)
        self.assertIn("KeyboardTestPreview(", group)
        self.assertNotIn('Label("Keyboard Preview"', src)
        self.assertNotIn("TextField(", src)
        self.assertGreater(src.index("LearningDataSettingsView()"), src.index('Label("Keyboard Customization"'))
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
