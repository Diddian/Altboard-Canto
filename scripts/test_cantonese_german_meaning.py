"""The production path must give contextual hints, then reject kinship inversions."""
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    if base := os.environ.get("ALTCANTO_MEANING_BASE"):
        return subprocess.check_output(["git", "show", f"{base}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class CantoneseGermanMeaningIntegration(unittest.TestCase):
    def test_scoped_hint_and_bounded_retry_precede_delivery(self):
        path = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        engine = path.split("private func processVoiceChunk(", 1)[1]
        self.assertIn("let germanFromCantonese = sourceIsCantonese && effectiveTarget == .german", engine)
        self.assertIn("CantoneseGermanMeaning.promptHint(", engine)
        self.assertIn("source: input, enabled: germanFromCantonese, retry: attempt > 1", engine)
        self.assertIn("CantoneseGermanMeaning.preservesKinship(source: input, output: candidate", engine)
        self.assertIn("CantoneseGermanMeaning.preservesKinship(source: input, output: output", engine)
        self.assertIn("sourceIsCantonese: sourceLanguage.map { LanguagePriority.code($0) ==", path)
        self.assertIn("failureReason: .changedKinship", engine)

if __name__ == "__main__":
    unittest.main()
