"""Portable entry-point contracts for stop, interruption, recovery and export.
Native verify-conversation-turns.swift runs the actual pure policy on macOS.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class ConversationCaptureRecovery(unittest.TestCase):
    def test_file_failure_cannot_discard_recoverable_pcm_or_leave_processing(self):
        stop = read("Sayboard/Services/ConversationCoordinator.swift").split("func stop(using",1)[1].split("private func completeTurn",1)[0]
        self.assertNotIn("guard let saved, !saved.writeFailed", stop)
        self.assertTrue("ConversationTurnPolicy.captureResolution(" in stop)
        self.assertTrue("Self.readAudio(at: saved.url)" in stop)
        self.assertTrue("self.turns[index].status = resolution.canRecognize ? .processing : .interrupted" in stop)
        self.assertTrue("await self.completeTurn(at: index, samples: samples" in stop)
        self.assertTrue("self.captureOptions = nil" in stop)

    def test_all_interruption_callbacks_use_recovery_and_leave_user_cancel_distinct(self):
        source = read("Sayboard/Services/SpeechRecognitionService.swift")
        callbacks = source.split("func setupSessionCallbacks()",1)[1].split("func forwardSessionState()",1)[0]
        self.assertEqual(callbacks.count("ConversationCoordinator.shared.stop(using: self, interrupted: true)"), 2)
        self.assertIn("MeetingRecordingCoordinator.shared.stop(interrupted: true)", callbacks)
        self.assertIn("await self?.stopRecording()", callbacks)
        self.assertNotIn("cancelRecording()", callbacks)
        cancel = source.split("func cancelRecording()",1)[1].split("func transcribeSamples",1)[0]
        self.assertIn("self.audioRecorder.stopRecording()", cancel)

    def test_export_preserves_text_valid_audio_and_reports_missing_parts(self):
        meeting = read("Sayboard/Services/MeetingRecordingCoordinator.swift")
        export = meeting.split("func saveConversation(",1)[1].split("func delete",1)[0]
        self.assertTrue("guard fm.fileExists(atPath: original.path)" in export)
        self.assertTrue("hasIncompleteAudio = true" in export)
        self.assertIn("try fm.copyItem(at: original, to: copy)", export)
        self.assertTrue("state: hasIncompleteAudio ? .partialAudio" in export)
        self.assertTrue("record.conversationTurns = turns" in export)
        view = read("Sayboard/Views/MeetingRecordsView.swift")
        self.assertIn("No recoverable audio or transcript.", view)
        self.assertIn("turn.audioIncomplete == true", view)

    def test_no_idle_recognizing_and_real_audio_status(self):
        view = read("Sayboard/Views/ConversationView.swift")
        self.assertTrue("recent.audioIncomplete == true" in view)
        self.assertTrue('self.conversation.processing ? "recognizing" : "recognitionFailed"' in view)
        self.assertTrue('case "noSpeech"' in view)
        self.assertTrue("self.conversation.draftNeedsSave" in view)
        self.assertIn("Retry Saving Conversation", view)

if __name__ == "__main__":
    unittest.main()
