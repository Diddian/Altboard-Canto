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
        self.assertIn("source: input, retry: attempt > 1, sourceLanguage: dayContext.sourceLanguage", path)
        self.assertIn("maxOutputTokens: producesCantonese ? min(320", path)
        self.assertIn("token: translatesCantonese || producesCantonese ? nil : previewToken", path)

    def test_custom_aliases_share_native_translation_policy(self):
        options = read("Shared/VoiceOutputOptions.swift")
        output = read("Sayboard/Services/CantoneseOutput.swift")
        engine = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertIn("func resolvedAlias(customLanguage: String)", options)
        self.assertIn('case "yue", "yue-hk", "yue-hant": return .cantonese', options)
        self.assertIn('case "de", "de-de": return .german', options)
        self.assertIn('resolved.targetInstruction(customLanguage: "")', options)
        self.assertIn("switch options.effectiveTarget", output)
        self.assertIn("options.effectiveTarget == .cantonese", output)
        self.assertIn("let germanFromCantonese = sourceIsCantonese && effectiveTarget == .german", engine)
        self.assertIn("let translatesCantonese = sourceIsCantonese && effectiveTarget != .original && effectiveTarget != .cantonese", engine)

    def test_validate_in_loop_and_final(self):
        path = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertIn("candidate, source: input, enabled: producesCantonese, register: options.register", path)
        self.assertIn("output, source: input, enabled: producesCantonese, register: options.register", path)
        self.assertIn("failureReason: .invalidCantoneseTranslation", path)
        self.assertIn("CantoneseGermanMeaning.preservesKinship", path)

    def test_spoken_target_is_not_just_traditional_han(self):
        output = read("Sayboard/Services/CantoneseOutput.swift")
        engine = read("Sayboard/Services/LLMProcessingCoordinator.swift")
        self.assertIn("register != .formal && !hasSpokenRegister(output, source: source)", output)
        self.assertIn("Self.writtenGrammarGroups.lazy.filter", output)
        self.assertIn("Self.spokenGrammar.contains", output)
        self.assertIn(".prefix(2).count == 2", output)
        self.assertLess(output.index("guard hasUnmarkedWrittenSentence(output)"),
                        output.index("let sourceQuotes"))
        self.assertIn("preservedQuotes.contains(String(output[content]))", output)
        self.assertIn('sourceLanguage.map(LanguagePriority.code) == "de"', output)
        chunk = engine.split("private func processVoiceChunk(", 1)[1].split(
            "private func canContinueTranslation", 1
        )[0]
        self.assertIn("sourceLanguage: dayContext.sourceLanguage", chunk)
        self.assertGreaterEqual(chunk.count("register: options.register"), 3)
        self.assertEqual(chunk.count("CantoneseTranslationQuality.usable("), 2)

if __name__ == "__main__":
    unittest.main()
