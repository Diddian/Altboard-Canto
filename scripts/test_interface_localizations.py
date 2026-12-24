"""Regression checks for supported interface locale catalogs."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

def catalog(path):
    return json.loads((ROOT / path).read_text(encoding="utf-8"))

def string_units(entry):
    if "stringUnit" in entry:
        yield entry["stringUnit"]
    for cases in entry.get("variations", {}).values():
        for case in cases.values():
            yield from string_units(case)

class InterfaceLocalizationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        selector = (ROOT / "Sayboard/Views/AppLanguageListView.swift").read_text(encoding="utf-8")
        cls.app_codes = set(re.findall(r'InterfaceLanguage\(code: "([^"]+)"', selector))
        cls.locales = (cls.app_codes - {"en", "no"}) | {"nb"}
        cls.catalogs = [
            catalog("Sayboard/Localizable.xcstrings"),
            catalog("SayboardKeyboard/Localizable.xcstrings"),
            catalog("Sayboard/InfoPlist.xcstrings"),
            catalog("SayboardKeyboard/InfoPlist.xcstrings"),
        ]

    def test_every_advertised_language_has_a_catalog(self):
        self.assertIn("zh-Hant", self.app_codes)
        self.assertIn("zh-Hans", self.app_codes)
        self.assertNotIn("zh", self.app_codes)
        self.assertIn("no", self.app_codes)
        self.assertEqual(len(self.locales), 30)
        for bundle in self.catalogs:
            self.assertEqual(bundle["sourceLanguage"], "en")
            self.assertTrue(bundle["strings"])
            for key, entry in bundle["strings"].items():
                locales = set(entry.get("localizations", {})) - {"en"}
                self.assertEqual(locales, self.locales, f"Missing locale for {key!r}")
                for locale, translation in entry["localizations"].items():
                    if locale == "en":
                        continue
                    units = list(string_units(translation))
                    self.assertTrue(units, f"No translation units for {locale} {key}")
                    for unit in units:
                        self.assertEqual(unit.get("state"), "translated", f"{locale} {key}")
                        self.assertNotEqual(unit.get("value"), "", f"{locale} {key}")

    def test_main_catalog_retains_existing_strings(self):
        self.assertGreaterEqual(len(self.catalogs[0]["strings"]), 380)
        self.assertIn("%lld words left", self.catalogs[0]["strings"])
        self.assertIn(" ", self.catalogs[0]["strings"])
        self.assertIn("Full Access", self.catalogs[0]["strings"])

    def test_chinese_scripts_have_distinct_real_translations(self):
        for bundle, key in [
            (self.catalogs[0], "Settings"),
            (self.catalogs[0], "Keyboard"),
            (self.catalogs[1], "Add punctuation"),
            (self.catalogs[1], "No speech recognized. Try speaking again"),
            (self.catalogs[2], "NSMicrophoneUsageDescription"),
        ]:
            self.assertIn(key, bundle["strings"])
            entries = bundle["strings"][key]["localizations"]
            self.assertNotEqual(
                entries["zh-Hant"]["stringUnit"]["value"],
                entries["zh-Hans"]["stringUnit"]["value"],
                f"Expected different Chinese wording for {key}",
            )

    def test_simplified_chinese_setup_and_storage_have_complete_translations(self):
        def signature(value):
            # Localized %@ substitutions can reorder via %1$@, %2$@, etc.
            args = []
            for i, match in enumerate(re.finditer(r"%(?:(\d+)\$)?(@|lld|ld|d|f|s)", value), 1):
                args.append((int(match.group(1) or i), match.group(2)))
            return sorted(args)
        for path, minimum in (("Sayboard/Storage.xcstrings", 32), ("Shared/KeyboardSetup.xcstrings", 45)):
            entries = catalog(path)["strings"]
            self.assertGreaterEqual(len(entries), minimum)
            for key, entry in entries.items():
                with self.subTest(path=path, key=key):
                    localizations = entry["localizations"]
                    hans = localizations.get("zh-Hans", {}).get("stringUnit", {})
                    self.assertEqual(hans.get("state"), "translated")
                    value = hans.get("value", "")
                    self.assertRegex(value, r"[\u3400-\u9fff]", "Expected a Chinese translation, not English fallback")
                    self.assertEqual(signature(value), signature(localizations["en"]["stringUnit"]["value"]))
                    self.assertTrue(localizations["zh-Hant"]["stringUnit"]["value"])

    def test_all_catalogs_cover_their_declared_locale_set(self):
        for folder in ("Sayboard", "SayboardKeyboard", "Shared"):
            for path in sorted((ROOT / folder).rglob("*.xcstrings")):
                data = json.loads(path.read_text(encoding="utf-8"))
                entries = data["strings"]
                languages = {language for entry in entries.values()
                             for language in entry.get("localizations", {})
                             if language != data.get("sourceLanguage", "en")}
                missing = [(key, language) for key, entry in entries.items()
                           for language in sorted(languages)
                           if language not in entry.get("localizations", {})]
                with self.subTest(path=path.relative_to(ROOT)):
                    self.assertEqual(missing, [], f"{path.relative_to(ROOT)} has missing translations")

    def test_cantonese_setup_and_storage_preserve_placeholders_and_hk_wording(self):
        def signature(value):
            return sorted((int(m.group(1) or i), m.group(2)) for i, m in enumerate(
                re.finditer(r"%(?:(\d+)\$)?(@|lld|ld|d|f|s)", value), 1))
        for path in ("Shared/KeyboardSetup.xcstrings", "Sayboard/Storage.xcstrings"):
            for key, entry in catalog(path)["strings"].items():
                with self.subTest(path=path, key=key):
                    localizations = entry["localizations"]
                    unit = localizations.get("yue", {}).get("stringUnit", {})
                    self.assertEqual(unit.get("state"), "translated")
                    value = unit.get("value", "")
                    self.assertRegex(value, r"[\u3400-\u9fff]", "Expected Traditional HK Cantonese copy")
                    self.assertEqual(signature(value), signature(localizations["en"]["stringUnit"]["value"]))
        setup = catalog("Shared/KeyboardSetup.xcstrings")["strings"]
        storage = catalog("Sayboard/Storage.xcstrings")["strings"]
        def yue(entries, key):
            return entries[key]["localizations"].get("yue", {}).get("stringUnit", {}).get("value", "")
        self.assertIn("唔", yue(setup, "Choose the languages you speak. Your typing languages stay separate. Voice needs a speech model; typing does not."))
        self.assertIn("撳", yue(storage, "Storage could not be measured. Tap refresh to try again."))
        self.assertIn("唔", yue(storage, "Some files could not be measured. This total is incomplete."))

    def test_locale_routing_and_legacy_migration(self):
        code = (ROOT / "Shared/Constants.swift").read_text(encoding="utf-8")
        root = (ROOT / "Sayboard/SayboardApp.swift").read_text(encoding="utf-8")
        self.assertIn('static func migratedStoredLanguage(_ code: String)', code)
        self.assertIn('if code == "zh" { return "zh-Hans" }', code)
        self.assertIn('if components.contains("hans") { return "zh-Hans" }', code)
        self.assertIn('if components.contains("hant") { return "zh-Hant" }', code)
        self.assertIn('if components.first == "yue" { return "zh-Hant" }', code)
        self.assertIn("AppLanguageConfig.migratedStoredLanguage(current)", root)
        self.assertIn('self.appLanguage == "no" ? "nb" : self.appLanguage', root)

    def test_core_navigation_is_localized_but_diagnostics_remains_english(self):
        strings = self.catalogs[0]["strings"]
        for key in (
            "Settings", "History", "Meetings", "App Language",
            "Keyboard", "Speech & AI", "Speech Model", "Text Model",
            "Dictation", "AI Actions", "Rewrite & Translate", "Writing Modes",
            "Word Corrections", "Speech Corrections", "Phrase Replacements",
            "Include Punctuation", "Keyboard Customization", "Per-App Style",
            "Tap the keys to test haptic feedback.", "Edit Language Priority",
            "French", "Chinese (Simplified)", "Other language",
            "Same as spoken (auto)", "Hong Kong Cantonese (繁體)",
            "Deutsch", "Written Chinese (繁體)",
            "As spoken", "Casual / natural", "Formal / professional",
            "History & Storage",
            "Setup & Permissions", "Haptic Feedback", "Output Language",
            "Language Priority", "Free Dictation", "No recordings yet",
        ):
            self.assertIn(key, strings)
        self.assertNotIn("Diagnostics", strings)
        for key in (
            "Mandarin", "Preferred Languages", "Voice Notes", "Corrections & Suggestions",
            "Export All Data", "Preparing Export…", "Priority",
            "Drag to reorder. Higher languages take priority; all selected languages remain available.",
            "Exports include recordings, transcripts and vocabulary. Models and app settings are kept.",
        ):
            self.assertIn(key, strings)
            self.assertNotEqual(
                strings[key]["localizations"]["zh-Hant"]["stringUnit"]["value"], key
            )
        self.assertEqual(
            strings["Mandarin"]["localizations"]["zh-Hant"]["stringUnit"]["value"], "普通話"
        )
        language_picker = (ROOT / "Sayboard/Views/LanguagePickerView.swift").read_text()
        language_settings = (ROOT / "Sayboard/Views/SpeechLanguagesSettingsView.swift").read_text()
        self.assertIn("SpeechLanguageNames.name(for: code)", language_picker)
        self.assertIn("SpeechLanguageNames.name(for: code)", language_settings)

if __name__ == "__main__":
    unittest.main()
