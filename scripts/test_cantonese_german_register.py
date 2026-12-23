"""Contract checks plus pure Swift fixture for contextual Cantonese-to-German register."""
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[1]

class CantoneseGermanRegister(unittest.TestCase):
    def test_bad_calque_is_not_delivered_on_initial_or_final_attempt(self):
        path = (root / "Sayboard/Services/LLMProcessingCoordinator.swift").read_text()
        engine = path.split("private func processVoiceChunk(", 1)[1]
        self.assertIn("avoidsLiteralCalque(source: input, output: candidate, enabled: germanFromCantonese)", engine)
        final = engine.split("if !CantoneseGermanMeaning.avoidsLiteralCalque", 1)[1]
        self.assertIn("failureReason: .literalCantoneseCalque", final.split("return nil", 1)[0])
        self.assertIn("original transcript was preserved", final.split("return nil", 1)[0])

if __name__ == "__main__":
    unittest.main()
