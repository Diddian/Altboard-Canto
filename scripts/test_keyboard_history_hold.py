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
        for f in ("KeyButton.swift", "EmojiKeyboardView.swift"):
            self.assertIn("SharedSettings().keyboardHoldMilliseconds", read("SayboardKeyboard/Views/" + f))
        for f in ("AIButton.swift", "TranslateToggleButton.swift", "KeyButton.swift"):
            self.assertIn(".keyboardTapOrHold(holding:", read("SayboardKeyboard/Views/" + f))
        self.assertIn("holdMilliseconds(newValue)", read("Shared/SharedSettings.swift"))

    def test_a_hold_never_suppresses_the_next_independent_tap(self):
        keyboard = read("SayboardKeyboard/Views/KeyButton.swift")
        output = read("SayboardKeyboard/Views/TranslateToggleButton.swift")
        ai = read("SayboardKeyboard/Views/AIButton.swift")
        self.assertIn("func keyboardTapOrHold(", keyboard)
        shared = keyboard.split("func keyboardTapOrHold(", 1)[1].split(
            "struct ChineseInputModeKey", 1
        )[0]
        self.assertIn(".exclusively(before: TapGesture())", shared)
        self.assertIn("case .first: onHold()", shared)
        self.assertIn("case .second: onTap()", shared)
        self.assertNotIn("lastSettingsHold", output)
        self.assertNotIn("0.65", output)
        self.assertNotIn(".simultaneousGesture(", output)
        self.assertNotIn("longPressFired", ai)
        self.assertIn("PreferredVoiceLanguages.next(", output)
        self.assertIn("Button(action: self.advanceOutput)", output)
        self.assertIn("Button(action: self.onTap)", ai)

    def test_timed_actions_are_explicitly_accessible_without_changing_preferences(self):
        import json
        ai = read("SayboardKeyboard/Views/AIButton.swift")
        output = read("SayboardKeyboard/Views/TranslateToggleButton.swift")
        self.assertIn(".accessibilityAction { self.tapWithFeedback() }", ai)
        self.assertIn('Text("Run assigned AI action", tableName: "AIControls")', ai)
        self.assertIn(".accessibilityAction { self.advanceWithFeedback() }", output)
        self.assertIn('.accessibilityAction(named: Text("Open Settings"))', output)
        self.assertIn('Text("Same as spoken (auto)")', output)
        shortcut = output.split("private func openHiddenSettings()", 1)[1].split(
            "private func advanceOutput()", 1
        )[0]
        self.assertNotRegex(shortcut, r"targetRawValue|customLanguage|savedOutput")
        self.assertIn("openSettings()", shortcut)
        catalog = json.loads(read("SayboardKeyboard/AIControls.xcstrings"))
        for key in ("Close AI actions", "Run assigned AI action"):
            self.assertTrue({"de", "yue", "zh-Hans", "zh-Hant"}.issubset(catalog["strings"][key]["localizations"]))

if __name__ == "__main__":
    unittest.main()
