"""Portable integration contracts for host menus and exact retry provenance."""
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[1]
def read(path):return (ROOT/path).read_text()

class HostTranslationLanguageCoherence(unittest.TestCase):
    def test_both_host_surfaces_use_shared_code_choices_and_native_names(self):
        live=read("Sayboard/Views/ConversationView.swift")
        meeting=read("Sayboard/Views/MeetingRecordsView.swift")
        policy=read("Shared/PreferredVoiceLanguages.swift")
        self.assertIn("HostVoiceLanguageSelection",policy)
        self.assertIn("PreferredVoiceLanguages.choices(from: preferredLanguages, saved:",policy)
        self.assertIn("HostVoiceLanguageMenu(",live)
        self.assertIn("HostVoiceLanguageMenu(",meeting)
        menu=read("Sayboard/Views/HostVoiceLanguageMenu.swift")
        self.assertIn("SpeechLanguageNames.name(for: choice.languageCode)",menu)
        self.assertIn("choice.languageCode == self.selection",menu)
        self.assertIn("HostVoiceLanguageSelection.other",menu)
        self.assertIn("preferredLanguages: SharedSettings().preferredSpokenLanguages",menu)
        self.assertIn("HostVoiceLanguageSelection.restore(",meeting)

    def test_live_sides_keep_distinct_custom_codes_and_native_script_copy(self):
        live=read("Sayboard/Views/ConversationView.swift")
        self.assertIn("selection: side == .other ? self.visitorSelection : self.mySelection",live)
        self.assertIn("otherCode: side == .other ? self.visitorCode : self.myCode",live)
        self.assertIn("self.choice(for: speaker == .me ? .other : .me)",live)
        self.assertIn("private func localeText(_ key: String, choice: PreferredVoiceLanguages.Choice)",live)
        self.assertNotIn("self.visitorOutput == .custom ? self.visitorCode : self.myCode",live)
        self.assertIn("case \"zh\":",live)
        self.assertIn("VoiceOutputScriptPolicy.simplify(written)",live)

    def test_retry_uses_captured_configuration_and_legacy_shared_choice(self):
        turn=read("Shared/ConversationTurn.swift")
        options=read("Shared/VoiceOutputOptions.swift")
        coordinator=read("Sayboard/Services/ConversationCoordinator.swift")
        self.assertIn("struct VoiceOutputConfiguration: Codable, Equatable, Sendable",options)
        self.assertIn("var outputConfiguration: VoiceOutputConfiguration? = nil",turn)
        self.assertIn("outputConfiguration: options",coordinator)
        self.assertIn("turn.outputConfiguration ?? Self.output(for: turn.targetCode)",coordinator)
        self.assertIn("let choice = PreferredVoiceLanguages.choice(for: code)",coordinator)

if __name__=="__main__":
    unittest.main()
