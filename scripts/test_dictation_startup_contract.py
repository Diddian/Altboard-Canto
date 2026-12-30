"""Guard cancellation ownership at the UI/controller boundary."""
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parent.parent


class DictationStartupContractTests(unittest.TestCase):
    def test_views_and_readiness_probes_cannot_end_capture_requests(self):
        mic = (ROOT / "SayboardKeyboard/Views/Layouts/MicAnimatedButton.swift").read_text()
        probe = (ROOT / "SayboardKeyboard/PingValidator.swift").read_text()
        self.assertNotIn("dictationOutcome = .activationFailed", mic)
        self.assertNotIn("keyboardState.isStartingRecording = false", probe)
        self.assertNotIn("keyboardState.isRecording = false", probe)

    def test_failed_start_cancels_but_confirmed_frames_are_finalized(self):
        owner = (ROOT / "SayboardKeyboard/KeyboardViewController+Startup.swift").read_text()
        expired = owner.split("case .expired:", 1)[1].split("case .waiting:", 1)[0]
        recorded = owner.split("case .finishCapturedSpeech:", 1)[1].split("case .expired:", 1)[0]
        self.assertLess(expired.index("self.cancelDictationViaDarwin()"),
                        expired.index(".activationFailed"))
        self.assertIn("self.stopDictationViaDarwin()", recorded)
        self.assertNotIn("self.cancelDictationViaDarwin()", recorded)

    def test_live_notice_renders_received_text_in_each_layout(self):
        layouts = ROOT / "SayboardKeyboard/Views/Layouts"
        chrome = (layouts / "KeyboardChrome.swift").read_text()
        notice = chrome.split("struct LiveDictationNoticeView", 1)[1].split(
            "private struct AnimatedDictationNoticeLine", 1)[0]
        self.assertIn("self.liveEnabled && self.keyboardState.hasLiveSourcePreview", notice)
        self.assertIn("KeyboardStatusStrip(keyboardState: self.keyboardState)", notice)
        self.assertIn("else if self.liveEnabled", notice)
        for name in ("Alphabetic", "Extended", "Standard"):
            layout = (layouts / (name + "KeyboardLayout.swift")).read_text()
            self.assertIn("LiveDictationNoticeView(keyboardState: self.keyboardState)", layout)
            self.assertIn("self.keyboardState.hasLiveSourcePreview", layout)

    def test_live_preview_can_restore_same_revision_after_reentry(self):
        owner = (ROOT / "SayboardKeyboard/KeyboardViewController+ExperimentalLive.swift").read_text()
        controller = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text()
        visible = controller.split("override func viewDidAppear(", 1)[1].split(
            "override func viewDidDisappear", 1)[0]
        self.assertLess(visible.index("self.dictationStartupVisible = true"),
                        visible.index("self.applyExperimentalLiveUpdate()"))
        self.assertIn("update.sessionToken == self.dictationRequestToken", owner)
        self.assertIn("update.sessionToken == settings.dictationSessionToken", owner)
        self.assertIn("update.sessionToken != TranscriptionBridge.cancellationToken()", owner)
        self.assertIn("update.revision == self.liveTranscriptionRevision", owner)
        self.assertIn("self.keyboardState.liveSourcePreview == nil", owner)
        token_change = controller.split("if self.dictationRequestToken != token {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("self.liveTranscriptionRevision = 0", token_change)
        self.assertIn("self.keyboardState.liveSourcePreview = nil", token_change)
        self.assertIn("if !restoring, update.stableSegmentPrefix == true", owner)

    def test_view_reentry_resumes_the_persisted_deadline(self):
        controller = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text()
        hidden = controller.split("override func viewWillDisappear(", 1)[1].split(
            "override func didReceiveMemoryWarning", 1)[0]
        visible = controller.split("override func viewDidAppear(", 1)[1].split(
            "override func viewDidDisappear", 1)[0]
        self.assertIn("self.pauseDictationStartup()", hidden)
        self.assertNotIn("self.finishDictationStartup(", hidden)
        self.assertIn("self.resumeDictationStartupIfNeeded()", visible)


if __name__ == "__main__":
    unittest.main()
