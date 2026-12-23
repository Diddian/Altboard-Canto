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
        self.assertIn(".keyboardTapOrHold(holding:", LIVE)
        self.assertIn("onHold: self.openHiddenSettings", LIVE)
        self.assertIn('.accessibilityAction(named: Text("Open Settings"))', LIVE)
        shared = (ROOT / "SayboardKeyboard/Views/KeyButton.swift").read_text().split(
            "func keyboardTapOrHold(", 1
        )[1].split("struct ChineseInputModeKey", 1)[0]
        self.assertIn("LongPressGesture(", shared)
        self.assertIn(".exclusively(before: TapGesture())", shared)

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

    def test_onboarding_compact_mic_follows_same_preference_and_shared_geometry(self):
        switch = (ROOT / "Sayboard/Views/Onboarding/KeyboardSwitchTutorialView.swift").read_text()
        phone = (ROOT / "Sayboard/Views/Onboarding/KeyboardPhonePreview.swift").read_text()
        self.assertIn("usesCompactMicrophone(kind:", TUTORIAL)
        self.assertIn("usesCompactMicrophone(kind:", SETTINGS)
        for consumer in (TUTORIAL, SETTINGS):
            self.assertIn("KeyboardCompactMicPreview(", consumer)
            self.assertIn("compactMicControlWidths(", consumer)
        for consumer in (switch, phone):
            self.assertIn("SharedKey.microphoneKeyboardLayout", consumer)
            self.assertIn("microphoneLayout: self.microphoneLayout", consumer)
        self.assertIn("height(kind: kind, microphoneLayout: microphoneLayout)", TUTORIAL)

    def test_symbols_output_background_matches_live_while_unavailable_stays_neutral(self):
        self.assertIn("KeyboardOutputControlSurface(", LIVE)
        self.assertIn("KeyboardOutputControlSurface(", GLYPH.read_text())
        self.assertIn("isActive: self.available && self.target != .original", GLYPH.read_text())
        self.assertIn("self.kind == .extended", LABEL.read_text())
        self.assertIn("Capsule(style: .continuous).fill(fill)", LABEL.read_text())
        self.assertIn("pressed ? 0.2 : 0.12", LABEL.read_text())
        symbols = (ROOT / "SayboardKeyboard/Views/Layouts/ExtendedKeyboardLayout.swift").read_text()
        self.assertIn("kind: .extended", symbols)

    def test_optional_keys_update_in_a_mounted_keyboard_without_resetting_dictation(self):
        controller = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text()
        state = (ROOT / "SayboardKeyboard/KeyboardState.swift").read_text()
        live = (ROOT / "SayboardKeyboard/Views/Layouts/KeyboardChrome.swift").read_text()
        self.assertIn(".onChange(of: self.chromePreferences)", SETTINGS)
        outbound = SETTINGS.split(".onChange(of: self.chromePreferences)", 1)[1].split(
            "@ViewBuilder", 1
        )[0]
        self.assertIn("keyboardChromePreferencesChanged", outbound)
        self.assertLess(outbound.index("SharedSettings().synchronize()"), outbound.index("postDarwinNotification("))
        self.assertIn("self.setupChromePreferencesObserver()", controller)
        inbound = controller.split("private func setupChromePreferencesObserver()", 1)[1].split(
            "private func setupInputModeObserver()", 1
        )[0]
        self.assertIn("?.stopObserving()", inbound)
        self.assertIn("DispatchQueue.main.async", inbound)
        self.assertIn("vc.viewIfLoaded?.window != nil", inbound)
        self.assertIn("vc.keyboardState.syncChromePreferences()", inbound)
        self.assertNotIn(".refresh()", inbound)
        mirror = state.split("func syncChromePreferences(", 1)[1].split("func refresh()", 1)[0]
        for preference in ("keyboardShowSettingsKey", "keyboardShowGlobeKey",
                           "keyboardShowOutputLanguageButton", "keyboardShowAIButton"):
            self.assertIn(preference, mirror)
        self.assertIn("if self.showAIButton != showsAI { self.showAIButton = showsAI }", mirror)
        self.assertIn("self.showLLMActions = false", mirror)
        self.assertNotRegex(mirror, r"isRecording\s*=|isProcessing\s*=|clearLLMHistory|cancel")
        self.assertIn("self.showAIButton &&", live)
        self.assertIn("self.needsInputModeSwitchKey && !self.showGlobeKey", live)
    def test_live_compact_microphone_reserves_the_same_clear_lanes_as_previews(self):
        live = (ROOT / "SayboardKeyboard/Views/Layouts/StandardKeyboardLayout.swift").read_text()
        geom = (ROOT / "Shared/KeyboardLayoutGeometry.swift").read_text()
        self.assertIn("KeyboardLayoutGeometry.compactMicControlWidths(", live)
        self.assertIn("availableWidth: max(0, geometry.size.width - 8.kbScaled)", live)
        self.assertIn("rightCount: (self.keyboardState.showsAIButton ? 1 : 0) + 1", live)
        self.assertIn("self.controlsRow(sideWidth: controlWidth)", live)
        self.assertIn("MicSizing.compact(controlWidth: widths.mic)", live)
        self.assertNotIn("spaceBarWidth(", live)
        self.assertIn("x: geometry.size.width / 2", live)
        self.assertIn("KeyboardBottomRow(", live)
        self.assertIn("minimumMicWidth = 44 * scale", geom)
        self.assertIn("clearance = 14 * scale", geom)
        for consumer in (SETTINGS, TUTORIAL):
            self.assertIn("KeyboardLayoutGeometry.auxiliaryKeyWidth(", consumer)

    def test_compact_mic_never_covers_modal_ai_actions_or_auto_fill(self):
        live = (ROOT / "SayboardKeyboard/Views/Layouts/StandardKeyboardLayout.swift").read_text()
        self.assertIn("let hidesMic = self.keyboardState.hostInputTraits.showsAutoFillBar", live)
        self.assertIn("compact && self.keyboardState.showLLMActions && !self.keyboardState.showsVoiceStatus", live)
        self.assertIn("KeyboardLLMActionsToolbar(", live)
        self.assertIn(".opacity(hidesMic ? 0 : 1)", live)
        self.assertIn(".allowsHitTesting(!hidesMic)", live)
        self.assertIn(".accessibilityHidden(hidesMic)", live)

if __name__ == "__main__":
    unittest.main()
