"""Entry-point contracts for completed/draft provenance and Live displayed language.
These are portable source checks; native Swift fixtures exercise the pure policies.
"""
from pathlib import Path
import os
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    if base := os.environ.get("ALTCANTO_PROVENANCE_BASE"):
        return subprocess.check_output(["git", "show", f"{base}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class TranslationProvenance(unittest.TestCase):
    def test_completed_identity_is_persisted_atomically_and_shared(self):
        coordinator = read("Sayboard/Services/MeetingRecordingCoordinator.swift")
        policy = read("Shared/MeetingTranslationPolicy.swift")
        view = read("Sayboard/Views/MeetingRecordsView.swift")
        self.assertTrue("savedFingerprint == sourceFingerprint" in policy.split("static func hasMatchingSavedOutput", 1)[1])
        self.assertTrue("savedConfigurationKey == configurationKey" in policy.split("static func hasMatchingSavedOutput", 1)[1])
        self.assertTrue("var translatedFingerprint: String? = nil" in coordinator)
        self.assertTrue("var translatedConfiguration: String? = nil" in coordinator)
        self.assertTrue("finished.translatedFingerprint = fingerprint" in coordinator)
        self.assertTrue("finished.translatedConfiguration = configuration" in coordinator)
        self.assertTrue("self.records[index].matchesSavedTranslation(" in coordinator)
        self.assertTrue("self.latest.matchesSavedTranslation(" in view)
        self.assertTrue("self.latest.matchesTranslationDraft(" in view)
        self.assertTrue("updated.translationDraftNextChunk == next - 1" in coordinator)
        self.assertTrue("finished.translationDraftNextChunk == chunks.count" in coordinator)

    def test_live_badge_and_source_follow_record_not_next_target(self):
        view = read("Sayboard/Views/ConversationView.swift")
        policy = read("Shared/ConversationTurn.swift")
        self.assertTrue("ConversationTurnPolicy.presentationLanguage(" in view)
        self.assertTrue("return PresentationLanguage(code: turn.targetCode, isTranslation: true)" in policy)
        self.assertTrue("CantoneseOutput.translationSource(" in view.split("private func visibleSource",1)[1])
        self.assertFalse("let selected = speaker == .other ? self.visitorOutput" in view.split("private func visibleSource",1)[1])
        self.assertTrue("HostVoiceLanguageMenu(selection: binding" in view)
        self.assertTrue('label: "Translate next"' in view)
        coordinator = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertTrue('sourceIsCantonese: sourceLanguage.map { LanguagePriority.code($0) == "yue" }' in coordinator)
        self.assertTrue("sourceLanguage: sourceLanguage\n    )" in coordinator)

    def test_stale_output_is_retained_and_labeled(self):
        view = read("Sayboard/Views/MeetingRecordsView.swift")
        coordinator = read("Sayboard/Services/MeetingRecordingCoordinator.swift")
        self.assertTrue("Saved translation · Previous settings or source" in view)
        self.assertTrue("Saved sections belong to different settings or earlier text" in view)
        self.assertTrue("Previous translation retained" in view)
        self.assertTrue("if self.writeManifest(finished, includeTranscript: false)" in coordinator)
        live = read("Sayboard/Services/ConversationCoordinator.swift")
        self.assertTrue('self.status = "Previous translation retained. " + detail' in live)
        self.assertTrue("self.turns[index].status = .translationFailed" in live)

if __name__ == "__main__":
    unittest.main()
