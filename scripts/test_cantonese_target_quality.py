"""Both retry/accept paths gate generated Cantonese before delivery."""
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    if base := os.environ.get("ALTCANTO_TARGET_BASE"):
        return subprocess.check_output(["git", "show", f"{base}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class CantoneseTargetQualityTests(unittest.TestCase):
    def test_scoped_budget_and_prompt(self):
        path = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertIn("producesCantonese = CantoneseTranslationQuality.applies(to: options)", path)
        self.assertIn("CantoneseTranslationQuality.hint(source: input, retry: attempt > 1)", path)
        self.assertIn("maxOutputTokens: producesCantonese ? min(320", path)
        self.assertIn("token: translatesCantonese || producesCantonese ? nil : previewToken", path)

    def test_validate_in_loop_and_final(self):
        path = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertIn("CantoneseTranslationQuality.usable(candidate, source: input, enabled: producesCantonese)", path)
        self.assertIn("CantoneseTranslationQuality.usable(output, source: input, enabled: producesCantonese)", path)
        self.assertIn("failureReason: .invalidCantoneseTranslation", path)
        self.assertIn("CantoneseGermanMeaning.preservesKinship", path)

if __name__ == "__main__":
    unittest.main()
