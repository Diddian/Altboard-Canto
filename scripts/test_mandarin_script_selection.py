"""Source integration gates for native-language labels and Mandarin script IDs."""
from pathlib import Path
import re
import subprocess
import unittest
import os

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    if baseline := os.environ.get("ALTCANTO_SCRIPT_BASE"):
        return subprocess.check_output(
            ["git", "show", f"{baseline}:{path}"], cwd=ROOT, text=True
        )
    return (ROOT / path).read_text(encoding="utf-8")

class MandarinScriptTests(unittest.TestCase):
    def test_pickers_expose_two_choices_using_shared_endonyms(self):
        names = read("Shared/SpeechLanguages.swift")
        options = dict(re.findall(r'"([a-z-]+)": "([^"]+)"', names))
        self.assertEqual(options.get("zh-hant"), "中文（繁體）")
        self.assertEqual(options.get("zh-hans"), "中文（簡體）")
        self.assertEqual(options.get("yue"), "粵語（香港繁體）")
        codes = re.findall(r'"([a-z]+)"', names.split("static let parakeetV3")[0])
        self.assertTrue(set(codes).issubset(options))
        for code, name in {"en":"English", "de":"Deutsch", "ja":"日本語",
                           "ko":"한국어", "th":"ไทย", "ar":"العربية", "uk":"Українська"}.items():
            self.assertEqual(options[code], name)
        for file in ("LanguagePickerView.swift","VoiceOutputSettingsView.swift",
                     "SpeechLanguagesSettingsView.swift","AppLanguageListView.swift",
                     "SettingsView.swift","ConversationView.swift"):
            self.assertIn("SpeechLanguageNames.name", read(f"Sayboard/Views/{file}"))
        picker = read("Sayboard/Views/LanguagePickerView.swift")
        self.assertIn("SpeechLanguages.selectable", picker)
        self.assertIn("SpeechLanguageNames.matches($0, query: query, locale: self.locale)", picker)
        self.assertIn('SpeechLanguages.selectable.union(LLMModelVariant.allSupportedLanguages.subtracting(["zh"]))',
                      read("Sayboard/Views/VoiceOutputSettingsView.swift"))

    def test_distinct_preferences_shared_model_code_unchanged_legacy_settings(self):
        languages = read("Shared/SpeechLanguages.swift")
        self.assertIn('supported.subtracting(["zh"])', languages)
        self.assertIn('explicitMandarinScript(code) == nil ? code : "zh"', languages)
        self.assertIn('static let traditionalMandarin = "zh-hant"', languages)
        self.assertIn('static let simplifiedMandarin = "zh-hans"', languages)
        routing = read("Shared/PreferredVoiceLanguages.swift")
        self.assertIn("SpeechLanguages.explicitMandarinScript($0) ?? LanguagePriority.code($0)", routing)
        self.assertIn('static let legacyChoices = ["yue", "en", "de"]', routing)
        self.assertIn('case .traditionalChinese: "zh-hant"', routing)
        recommendation = read("Shared/SpeechModelRecommendation.swift")
        self.assertIn("languages.map(SpeechLanguages.recognitionCode(for:))", recommendation)
        self.assertIn("requested.map(SpeechLanguages.recognitionCode(for:))", recommendation)
        self.assertIn("ModelLanguageCoverage(requested: languages).codes", recommendation)
        self.assertIn("LanguagePriority.typingIdentifiers(self.preferredSpokenLanguages)",
                      read("Shared/SharedSettings.swift"))

    def test_explicit_mandarin_script_survives_corrections_to_keyboard_host(self):
        converter = read("Sayboard/Services/CantoneseOutput.swift")
        self.assertIn('case "zh-hant": return (traditionalize(text), false)', converter)
        self.assertIn('case "zh-hans":', converter)
        self.assertIn('case "zh-hans": return (VoiceOutputScriptPolicy.simplify(text), false)', converter)
        self.assertIn('return containsHan && !containsJapaneseKana', converter)
        voice = read("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        correction = voice.split('afterChineseConversion: true', 1)[1]
        self.assertIn("switch options.effectiveTarget", voice.split(
            "let styledText = ", 1
        )[1].split('afterChineseConversion: true', 1)[0])
        self.assertIn("CantoneseOutput.originalMandarinScript(", correction)
        self.assertIn("preferredLanguages: self.recordingSpokenLanguages", correction)
        self.assertRegex(correction,
                         r"if options\.effectiveTarget == \.traditionalChinese\s*"
                         r"\|\| \(options\.effectiveTarget == \.original && mandarin != nil\)")
        self.assertNotIn("self.recordingSpokenLanguages.first.flatMap", correction)
        self.assertLess(correction.index("CantoneseOutput.originalMandarinScript("),
                        correction.index("CantoneseOutput.normalizeDictation("))
        self.assertIn("bridgeText = options.isSimplifiedChinese", correction)
        self.assertIn("VoiceOutputScriptPolicy.simplify(styledText)", correction)
        self.assertIn("CantoneseOutput.normalizeDictation(\n              finalCorrection.text", correction)
        self.assertIn("bridgeText = finalCorrection.text", correction)
        self.assertIn('CantoneseOutput.sourceForDictation(', read(
            "Sayboard/Services/SpeechRecognitionService+ExperimentalLive.swift"))
        self.assertIn("if target == .original", read("Sayboard/Services/CantoneseOutput.swift"))
        self.assertIn("PreferredVoiceLanguages.next(", read(
            "SayboardKeyboard/Views/TranslateToggleButton.swift"))
