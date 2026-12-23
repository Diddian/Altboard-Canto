"""Compile the real Swift Cantonese source and output policy on macOS."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class CantoneseColloquialSpellingIntegration(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin" and shutil.which("swiftc"),
                         "Apple NaturalLanguage / Swift SDK required")
    def test_colloquial_spelling_does_not_change_other_language_or_literal_words(self):
        names = (
            "VoiceOutputOptions", "VoiceOutputScriptPolicy", "SpeechLanguages", "LanguagePriority",
            "HistoryRecord", "LatinSpeechCorrectionLearning", "CantoneseCorrections",
            "ConversationTurn",
        )
        with tempfile.TemporaryDirectory() as output:
            executable = str(Path(output) / "colloquial-spelling")
            subprocess.run(
                ["swiftc", "-swift-version", "6", *(f"Shared/{name}.swift" for name in names),
                 "Sayboard/Services/CantoneseOutput.swift", "scripts/check-cantonese-colloquial-spelling.swift",
                 "-o", executable],
                cwd=ROOT, check=True,
            )
            subprocess.run([executable], cwd=ROOT, check=True)


if __name__ == "__main__":
    unittest.main()
