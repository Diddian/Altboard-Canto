"""Source integration gates for the in-app microphone test; no capture/device claims."""
from pathlib import Path
import os
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    if baseline := os.environ.get("ALTCANTO_HISTORY_BASE"):
        return subprocess.check_output(
            ["git", "show", f"{baseline}:{path}"], cwd=ROOT, text=True
        )
    return (ROOT / path).read_text(encoding="utf-8")

class HistoryMicrophoneTests(unittest.TestCase):
    def test_history_field_has_a_real_mic_without_moving_preview_into_history(self):
        history = read("Sayboard/Views/HistoryListView.swift")
        self.assertIn("HistoryKeyboardPracticeField()", history)
        self.assertNotIn("KeyboardTestPreview(", history)
        field = history.split("private struct HistoryKeyboardPracticeField:", 1)[1]
        self.assertNotIn('Label("Keyboard"', field)
        self.assertNotIn("strokeBorder(", field)
        self.assertIn('Button(action: self.microphoneTapped)', field)
        self.assertIn('Text("Test AltCanto microphone")', field)
        self.assertIn("self.speechService.startHistoryPractice()", field)
        self.assertIn("self.permissionService.requestMicrophonePermission()", field)
        self.assertIn("guard self.isWaitingForPermission, self.scenePhase == .active", field)
        self.assertIn("self.speechService.stopHistoryPractice(token: token)", field)
        self.assertIn("self.speechService.cancelHistoryPractice(token: token)", field)
        self.assertIn("guard let result, result.token == self.practiceToken", field)

    def test_settings_customization_embeds_one_preview_and_no_practice_input(self):
        settings = read("Sayboard/Views/KeyboardSettingsView.swift")
        self.assertIn("DisclosureGroup(isExpanded: self.$showsKeyboardCustomization)", settings)
        customization_controls, group = settings.split("      if self.showsKeyboardCustomization {", 1)
        group = group.split("        LearningDataSettingsView()", 1)[0]
        self.assertIn("KeyboardTestPreview(", group)
        self.assertNotIn("TextField(", settings)
        self.assertEqual(settings.count("KeyboardTestPreview("), 1)
        self.assertIn("LearningDataSettingsView()", settings)

    def test_active_correction_reveals_exact_editor_after_keyboard_resizes(self):
        history = read("Sayboard/Views/HistoryListView.swift")
        self.assertIn("ScrollViewReader { proxy in", history)
        self.assertIn("onEditingChanged: { editing in", history)
        self.assertIn("if self.editingRecordID == nil {", history)
        self.assertIn(".task(id: self.editingRecordID)", history)
        self.assertIn("UIResponder.keyboardDidShowNotification", history)
        self.assertIn("UIResponder.keyboardDidChangeFrameNotification", history)
        self.assertIn("proxy.scrollTo(HistoryCorrectionAnchor(recordID: id), anchor: .bottom)", history)
        self.assertNotIn(".ignoresSafeArea(.keyboard", history)

    def test_practice_reuses_speech_service_and_guards_local_start(self):
        source = read("Sayboard/Services/SpeechRecognitionService.swift")
        self.assertIn("func startHistoryPractice()", source)
        start = source.split("func startHistoryPractice()", 1)[1].split("func stopHistoryPractice", 1)[0]
        for guard in ("UIApplication.shared.applicationState == .active", "self.settings.isMicrophoneAuthorized",
                      "!self.settings.isDictationLocked", "self.activeDictationToken == nil",
                      "self.settings.dictationSessionToken == nil", "self.session.captureOwner == nil",
                      "!self.isModelInUse", "!LocalUserDataStore.isExporting",
                      "ModelStorageManager.isDownloaded(self.settings.selectedVariant)"):
            self.assertIn(guard, start)
        self.assertIn("self.startCapture()", start)
        self.assertNotIn("startDownload", start)
        scoped = source.split("func stopHistoryPractice", 1)[1].split("func ownsHistoryPractice", 1)[0]
        self.assertEqual(scoped.count("self.activeDictationToken == token"), 2)
        self.assertIn("await self.stopRecording()", scoped)
        self.assertIn("self.cancelRecording()", scoped)
        self.assertIn("if endSession, self.session.captureOwner == nil, self.session.isSessionActive", source)

    def test_test_text_skips_cross_app_bridge_and_persisting_audio(self):
        source = read("Sayboard/Services/SpeechRecognitionService.swift")
        final = source.split("private func finishRecording", 1)[1].split("func cancelRecording", 1)[0]
        self.assertIn("self.currentAudioFileName = HistoryCapturePolicy.allowsAudioRecording(", source)
        self.assertIn("isPractice: isHistoryPractice", source)
        self.assertIn("if !isHistoryPractice, self.settings.lastDictationOutcome == nil", final)
        self.assertIn("practiceTranscript = self.currentTranscription", final)
        self.assertIn("self.settings.chargeFreeWords(", final)
        self.assertIn("self.completeHistoryPractice(token: finalizationToken, transcription: practiceTranscript)", final)
        self.assertIn("if !isHistoryPractice { self.startExperimentalLiveIfNeeded() }", source)
        transcript = read("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        self.assertIn("let isHistoryPractice = self.ownsHistoryPractice(requestToken)", transcript)
        self.assertIn("experimentalLiveDictationEnabled && !isHistoryPractice", transcript)
        self.assertEqual(transcript.count("if !isHistoryPractice {\n" + "          TranscriptionBridge.writeVoiceProgress("), 2)
        self.assertIn("previewToken: sharesLivePreview ? requestToken : nil", transcript)
        self.assertIn('guard let fileName = self.currentAudioFileName else { return }', transcript)
