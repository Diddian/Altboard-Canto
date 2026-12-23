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
        self.assertIn("CantoneseOutput.sourceForDictation(", live)
        self.assertIn("CantoneseOutput.sourceForDictation(", final)
        self.assertIn(").previewText", live)
        self.assertRegex(final, r"rawPreview: [^\n]*\? source\.previewText : nil")
        self.assertIn("source.text, options: options, sourceIsCantonese: source.knownCantonese", final)
        self.assertIn("self.currentRawTranscription = rawText", final)
        self.assertIn("originalASR: self.currentRawTranscription.isEmpty ? nil : self.currentRawTranscription", final)

    def test_final_corrections_share_alias_and_first_han_script_policy(self):
        final = content("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        bridge = final.split("let styledText = ", 1)[1].split(
            "self.settings.synchronize()", 1
        )[0]
        self.assertIn("switch options.effectiveTarget", bridge)
        self.assertIn("case .original, .cantonese, .traditionalChinese:", bridge)
        self.assertIn("CantoneseOutput.originalMandarinScript(", bridge)
        self.assertNotIn("self.recordingSpokenLanguages.first.flatMap", bridge)
        self.assertLess(bridge.index("CantoneseCorrections.applyDetailed("),
                        bridge.index("bridgeText = CantoneseOutput.normalizeDictation("))
        shared = content("Sayboard/Services/CantoneseOutput.swift")
        self.assertIn("if let firstHanLanguage = Self.firstHanLanguage(in: preferredLanguages)", shared)
        self.assertIn("Self.firstHanLanguage(in: preferredLanguages).flatMap(SpeechLanguages.explicitMandarinScript)", shared)

    def test_only_validated_active_token_gets_german_result(self):
        worker = content("Sayboard/Services/LLMProcessingCoordinator.swift")
        final = content("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        self.assertIn("let germanFromCantonese = sourceIsCantonese && effectiveTarget == .german", worker)
        self.assertIn("token: translatesCantonese || producesCantonese ? nil : previewToken", worker)
        self.assertEqual(worker.count("rejectsHan: germanFromCantonese"), 2)
        final_result = final.split("let styledText = ", 1)[1]
        self.assertLess(final_result.index("guard self.isCurrentDictation(requestToken)"),
                        final_result.index("self.currentTranscription = finalOutput"))
        self.assertIn("for: requestToken", final_result)


if __name__ == "__main__":
    unittest.main()
