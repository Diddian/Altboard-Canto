"""Integrate acceptance at fca05b0: matcher/boundaries 25, opt-in and locale 15,
tap-only/no learning 20, fresh context and protected fields 20, unrelated flows 10;
iPhone appearance/tap integration 10 (device gate not run by this suite)."""

import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


def source(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


class HKShorthandTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("swiftc"), "Swift compiler required")
    def test_native_matcher_and_live_request_invariants(self):
        with tempfile.TemporaryDirectory() as output:
            exe = str(Path(output) / "hk-shorthand")
            subprocess.run(
                ["swiftc", "-swift-version", "6", "Shared/HongKongShorthand.swift",
                 "scripts/verify-hong-kong-shorthand.swift", "-o", exe],
                cwd=ROOT, check=True,
            )
            subprocess.run([exe], cwd=ROOT, check=True)

    def test_setting_defaults_off_in_both_processes_and_is_localized(self):
        settings = source("Sayboard/Views/LearningDataSettingsView.swift")
        keyboard = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        for code in (settings, keyboard):
            self.assertIn("HongKongShorthand.enabledKey", code)
            self.assertIn("hongKongShorthandEnabled = false", code)
            self.assertIn("HongKongShorthand.ambiguousEnabledKey", code)
            self.assertIn("hongKongAmbiguousShorthandEnabled = false", code)
        self.assertIn("if self.hongKongShorthandEnabled {", settings)
        catalog = json.loads(source("Shared/HongKongShorthand.xcstrings"))
        for key in ("Hong Kong shorthand", "Tap to expand Hong Kong chat shorthand. Includes profanity."):
            translations = catalog["strings"][key]["localizations"]
            self.assertTrue({"yue", "zh-Hant", "zh-Hans", "de"} <= set(translations))

    def test_history_qwertz_routes_exact_candidates_beside_saved_dictation(self):
        field = source("Sayboard/Views/HistoryListView.swift").split(
            "private struct HistoryKeyboardPracticeField", 1
        )[1]
        qwertz = source("SayboardKeyboard/Views/KeyboardView.swift")
        keyboard = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        self.assertIn('TextField("Try your keyboard here"', field)
        self.assertIn(".textInputAutocapitalization(.sentences)", field)
        self.assertIn("AlphabeticKeyboardLayout(proxy:", qwertz)
        toolbar = keyboard.split("private var toolbar:", 1)[1].split(
            "private func toggleCandidateGrid", 1
        )[0]
        self.assertLess(toolbar.index("KeyboardAutoFillBar("), toolbar.index("let shorthand ="))
        fallback = toolbar.split("let shorthand = self.visibleHongKongShorthand", 1)[1].split(
            "} else if self.keyboardState.recoverableDictationPreview", 1
        )[0]
        self.assertIn("self.hongKongShorthandCell(shorthand)", fallback)
        self.assertIn("SavedDictationRecoveryButton", fallback)
        self.assertIn("!self.keyboardState.showLLMActions", fallback)

    def test_digit_key_match_survives_abc_without_reviving_dismissed_aliases(self):
        keyboard = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        lookup = keyboard.split("private var currentHongKongShorthand:", 1)[1].split(
            "private func hongKongShorthandCell", 1
        )[0]
        self.assertIn("let pending = self.numericHongKongShorthand", lookup)
        self.assertIn("pending.before == before", lookup)
        self.assertIn("pending.epoch == self.keyboardState.documentEpoch", lookup)
        self.assertIn("request == self.numericHongKongShorthand", lookup)
        tap = keyboard.split("private func handleCharacter(", 1)[1].split(
            "private func didInsertLiteral(", 1
        )[0]
        self.assertIn("character.first?.isNumber == true", tap)
        self.assertIn("self.numericHongKongShorthand = .init(", tap)
        switch_page = keyboard.split("private func toggleNumberPage()", 1)[1].split(
            "private func applyHostKeyboardLayout()", 1
        )[0]
        explicit_reset = "if self.page != .numbers { self.numericHongKongShorthand = nil }"
        self.assertIn(explicit_reset, switch_page)
        self.assertIn("self.numericHongKongShorthand = nil", keyboard.split(
            "private func dismissCandidates()", 1
        )[1].split("private var learnableLatinWord:", 1)[0])

    def test_expansion_has_only_one_ui_commit_path_and_no_learning(self):
        keyboard = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        section = keyboard.split("private func hongKongShorthandCell(", 1)[1].split(
            "private var toolbar:", 1
        )[0]
        self.assertIn("self.suggestionCell", section)
        self.assertIn("self.proxy.hongKongShorthand(request, .commit)", section)
        self.assertEqual(keyboard.count(".hongKongShorthand(request, .commit)"), 1)
        for word in ("remember", "FeatureDiagnostics", "KeyboardInputTrace", "chooseLatinSuggestion"):
            self.assertNotIn(word, section)
        for fn in ("handleSpace", "handleReturn", "applyAutomaticLatinCorrection", "commitShapeBoundary"):
            other = keyboard.split(f"private func {fn}(", 1)[1].split("\n  private func", 1)[0]
            self.assertNotIn("hongKongShorthand", other)

    def test_host_authorizes_same_request_at_presentation_and_commit(self):
        controller = source("SayboardKeyboard/KeyboardViewController.swift")
        section = controller.split("hongKongShorthand: {", 1)[1].split(
            "canDeleteBackward:", 1
        )[0]
        for requirement in (
            "hostInputTraits.disallowsAutoCorrection", "SharedSettings().preferredTypingLanguages.contains(\"yue\")",
            "HongKongShorthand.enabledKey", "request.epoch == self.keyboardState.documentEpoch",
            "request.validates(", "document.documentContextBeforeInput",
            "document.documentContextAfterInput", "document.selectedText",
            "HongKongShorthand.ambiguousEnabledKey", "includeAmbiguous: includeAmbiguous",
        ):
            self.assertIn(requirement, section)
        self.assertLess(section.index("guard intent == .commit"), section.index("document.deleteBackward()"))
        self.assertLess(section.index("request.validates("), section.index("document.insertText("))


if __name__ == "__main__":
    unittest.main()
