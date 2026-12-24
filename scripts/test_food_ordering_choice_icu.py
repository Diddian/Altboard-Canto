"""Portable check of the actual ICU regex policy, not Swift or model execution."""

import os
from pathlib import Path
import re
import subprocess
import unittest
from test_cantonese_kinship_icu import ICU

ROOT = Path(__file__).resolve().parents[1]
def production():
    if base := os.environ.get("ALTCANTO_FOOD_BASE"):
        return subprocess.check_output(["git", "show", f"{base}:Sayboard/Services/CantoneseOutput.swift"], cwd=ROOT, text=True)
    return (ROOT / "Sayboard/Services/CantoneseOutput.swift").read_text()

class FoodOrderingChoiceTest(unittest.TestCase):
    def test_native_fixtures_via_icu(self):
        icu = ICU()
        src = production()
        new = "enum FoodOrderingChoice {" in src
        if new:
            section = src.split("enum FoodOrderingChoice {", 1)[1]
            def pattern(name):
                return re.search(r'let ' + name + r' = try! NSRegularExpression\(\s*pattern: #"(.*?)"#', section).group(1)
            def has_terms(text, code, is_source=False):
                return any(all(icu.matches(pattern("deSourceDineIn" if is_source and code == "de" and name == "DineIn" else code + name), clause) for name in ("DineIn", "Takeaway", "Alternative"))
                           for clause in re.split(r"[。！？!?；;\r\n.]", text))
        else:
            assert "private static func dineInChoice(" in src
            dine_words = ("hieressen", "hier essen", "vor ort essen")
            choice_words = re.findall(r'"([^"]+)"', re.search(r'let choices = \[(.*?)\]', src).group(1))
            old_choice = re.search(r'output.range\(of: #"(.*?)"#', src).group(1)
        fixtures = re.findall(r'\("([^"]*)", "([^"]*)", "([^"]*)", "([^"]*)", (true|false)\)', (ROOT/"scripts/check-cantonese-target-quality.swift").read_text())
        self.assertEqual(len(fixtures), 35)
        for source, output, source_code, target_code, expected in fixtures:
            if new:
                applies = source_code != target_code and {source_code, target_code}.issubset({"de","en","yue"}) and "yue" in {source_code,target_code} and has_terms(source, source_code, is_source=True)
                actual = not applies or (has_terms(output, target_code) and (target_code != "yue" or not any(word in output.lower() for word in ("mitnehmen","hier essen","hieressen","vor ort essen"))))
            else:
                applies = target_code == "yue" and any(w in source.lower() for w in dine_words) and "mitnehmen" in source.lower() and icu.matches(r"\boder\b", source)
                actual = not applies or ((any(w in output for w in choice_words) or icu.matches(old_choice, output)) and not any(w in output.lower() for w in dine_words) and "mitnehmen" not in output.lower())
            with self.subTest(source=source, output=output):
                self.assertEqual(actual, expected == "true")

    def test_both_shared_validation_attempts_are_gated(self):
        engine = (ROOT / "Sayboard/Services/LLMProcessingCoordinator.swift").read_text()
        self.assertIn("FoodOrderingChoice.preserves(source: input, output: candidate", engine)
        self.assertIn("FoodOrderingChoice.preserves(source: input, output: output", engine)
        source = production().split("static func usable(", 1)[1]
        self.assertLess(source.index("guard FoodOrderingChoice.preserves("), source.index("if han.isEmpty"))

if __name__ == "__main__":
    unittest.main()
