"""Guard the live/delivery call sites while device ASR and translation are tested separately."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def content(path):
    return (ROOT / path).read_text(encoding="utf-8")


class CantoneseVoicePathTests(unittest.TestCase):
    def test_partial_and_final_preview_share_source_policy(self):
        live = content("Sayboard/Services/SpeechRecognitionService+ExperimentalLive.swift")
        final = content("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        self.assertIn("CantoneseOutput.sourceText(", live)
        self.assertIn("CantoneseOutput.sourceText(", final)
        self.assertRegex(final, r"rawPreview: [^\n]*\? source\.text : nil")
        self.assertIn("source.text, options: options, sourceIsCantonese: source.isCantonese", final)
        self.assertIn("self.currentRawTranscription = rawText", final)
        self.assertIn("originalASR: self.currentRawTranscription.isEmpty ? nil : self.currentRawTranscription", final)

    def test_only_validated_active_token_gets_german_result(self):
        worker = content("Sayboard/Services/LLMProcessingCoordinator.swift")
        final = content("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        self.assertIn("let germanFromCantonese = sourceIsCantonese && options.target == .german", worker)
        self.assertIn("token: translatesCantonese || producesCantonese ? nil : previewToken", worker)
        self.assertEqual(worker.count("rejectsHan: germanFromCantonese"), 2)
        final_result = final.split("let styledText = ", 1)[1]
        self.assertLess(final_result.index("guard self.isCurrentDictation(requestToken)"),
                        final_result.index("self.currentTranscription = finalOutput"))
        self.assertIn("for: requestToken", final_result)


if __name__ == "__main__":
    unittest.main()
