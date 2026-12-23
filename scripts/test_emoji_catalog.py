import importlib.util
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("emoji_builder", ROOT / "scripts" / "build-emoji-catalog.py")
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class EmojiCatalogTests(unittest.TestCase):
    def test_keyword_index_combines_locale_and_selector_variants(self):
        english = """<ldml><annotations>
          <annotation cp="😄">smile | grin</annotation>
          <annotation cp="☺">friendly</annotation>
        </annotations></ldml>""".encode()
        cantonese = """<ldml><annotations>
          <annotation cp="😄">哈哈 | 笑臉</annotation>
          <annotation cp="☺️" type="tts">微笑</annotation>
          <annotation cp="😀">↑↑↑</annotation>
        </annotations></ldml>""".encode()
        results = MOD.keyword_index([english, cantonese])
        self.assertEqual(results["😄"], {"smile", "grin", "哈哈", "笑臉"})
        self.assertEqual(results["☺"], {"friendly", "微笑"})
        self.assertNotIn("😀", results)

    def test_cantonese_and_simplified_chinese_data_are_pinned(self):
        for locale in ("en", "de", "zh", "zh_Hant", "zh_Hant_HK", "yue"):
            self.assertRegex(MOD.CLDR_CHECKSUMS.get(locale, ""), r"^[0-9a-f]{64}$")
        self.assertIn("release-48-2", MOD.CLDR_SOURCE)

    def test_localized_typing_uses_bounded_catalog_matches_and_safe_host_selection(self):
        catalog = (ROOT / "SayboardKeyboard/EmojiCatalog.swift").read_text(encoding="utf-8")
        index = (ROOT / "SayboardKeyboard/EmojiTypingIndex.swift").read_text(encoding="utf-8")
        self.assertIn("typingIndex.match(before: before)", catalog)
        self.assertIn("typingIndex.canReplace(match, before: before, after: after, selection: selection)", catalog)
        self.assertIn("before.suffix(49)", index)
        self.assertIn("selection?.isEmpty != false", index)
        self.assertIn("self.match(before: before) == match", index)
        self.assertIn("case 0x3400...0x4DBF", index)
        self.assertIn("結他 | 吉他 | Gitarre", catalog)

    def test_bundled_unicode_17_data_and_license(self):
        source = (ROOT / "scripts" / "data" / "emoji-test-17.0.txt").read_text(
            encoding="utf-8"
        )
        self.assertIn(MOD.VERSION, source)
        entries = MOD.parse_catalog(source)
        self.assertGreaterEqual(len(entries), 3000)
        self.assertIn(("Smileys & Emotion", "grinning face", "😀"), entries)
        self.assertIn(("Objects", "guitar", "🎸"), entries)
        self.assertIn(("Smileys & Emotion", "black heart", "🖤"), entries)
        notice = (ROOT / "scripts" / "data" / "UnicodeLicense.txt").read_text(
            encoding="utf-8"
        )
        self.assertTrue(notice.startswith("UNICODE LICENSE V3"))

    def test_recent_one_page_is_bounded_and_reorders_only_after_selection(self):
        catalog = (ROOT / "SayboardKeyboard" / "EmojiCatalog.swift").read_text(
            encoding="utf-8"
        )
        view = (ROOT / "SayboardKeyboard" / "Views" / "EmojiKeyboardView.swift").read_text(
            encoding="utf-8"
        )
        store = (ROOT / "SayboardKeyboard" / "EmojiRecentsStore.swift").read_text(
            encoding="utf-8"
        )
        self.assertIn("static let pageSize = 24", store)
        self.assertIn("Array(values.prefix(Self.pageSize))", store)
        self.assertIn("if saved.count > Self.pageSize", store)
        self.assertIn("self.defaults?.set(bounded, forKey: Self.key)", store)
        self.assertIn("Self.recentsStore.remember(emoji)", catalog)
        self.assertIn(".onAppear { self.recent = EmojiCatalog.recent() }", view)
        self.assertEqual(view.count("self.recent = EmojiCatalog.remember(choice)"), 1)
        pick = view.split("private func selectEmoji", 1)[1].split("private var searchToolbar", 1)[0]
        self.assertLess(pick.index("self.onInsertEmoji(choice)"), pick.index("self.recent ="))
        hold = view.split("private func begin(at", 1)[1].split("private func trackTouch", 1)[0]
        self.assertNotIn("remember(", hold)
        self.assertIn("HStack(spacing: 4.kbScaled)", view)
        self.assertIn(".frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)", view)
        self.assertIn("count: 8", view)
        self.assertIn("by: 24", view)

    def test_recent_removed_last_item_stays_empty_without_touching_other_glyphs(self):
        view = (ROOT / "SayboardKeyboard" / "Views" / "EmojiKeyboardView.swift").read_text(
            encoding="utf-8"
        )
        self.assertIn('[("Recent", recentEntries)]', view)
        self.assertIn('Text("No recent emoji", tableName: "EmojiRecents")', view)
        store = (ROOT / "SayboardKeyboard" / "EmojiRecentsStore.swift").read_text(
            encoding="utf-8"
        )
        self.assertIn('private static let key = "canto.emoji.recent.v1"', store)
        self.assertIn("guard let saved = self.defaults?.stringArray(forKey: Self.key)", store)
        self.assertNotIn("saved.isEmpty", store)
        self.assertIn("let after = before.filter { $0 != emoji }", store)
        self.assertIn("self.defaults?.set(after, forKey: Self.key)", store)

    @unittest.skipUnless(shutil.which("swiftc"), "Swift compiler is unavailable")
    def test_recent_swift_storage_does_not_restore_removed_emoji(self):
        with tempfile.TemporaryDirectory() as temp:
            binary = str(pathlib.Path(temp) / "emoji-recents-tests")
            subprocess.run(
                ["swiftc", "-swift-version", "6", "SayboardKeyboard/EmojiRecentsStore.swift",
                 "scripts/verify-emoji-recents.swift", "-o", binary],
                cwd=ROOT, check=True,
            )
            subprocess.run([binary], check=True)

    def test_typing_emoji_is_an_explicit_offline_candidate(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text(
            encoding="utf-8"
        )
        catalog = (ROOT / "SayboardKeyboard/EmojiCatalog.swift").read_text(encoding="utf-8")
        strip = layout.split("private func candidateStrip(", 1)[1].split(
            "private var expandedLatinCandidateGrid:", 1
        )[0]
        self.assertIn("EmojiCatalog.typingMatch(before: context)", strip)
        self.assertLess(strip.index("self.currentLiteral"), strip.index("self.typingEmojiCell("))
        self.assertIn("self.committedTypingEmoji", layout)
        self.assertIn("self.typingEmojiCell(emoji, context: context)", layout.split(
            "private var nextCantoneseCandidateStrip", 1
        )[1])
        self.assertIn("!prioritizesChinese", strip)
        self.assertIn("!self.usesShapeMode", strip)
        self.assertIn("!self.isCursorTracking", strip)
        self.assertIn("!self.keyboardState.hostInputTraits.disallowsAutoCorrection", strip)
        self.assertIn("EmojiTypingIndex(entries: Self.baseEntries.map", catalog)
        self.assertNotIn("EmojiCatalog.search(", strip)

    def test_typing_emoji_cannot_replace_stale_or_learn_as_a_latin_word(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text(
            encoding="utf-8"
        )
        controller = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text(
            encoding="utf-8"
        )
        self.assertIn("private func chooseTypingEmoji(", layout)
        action = layout.split("private func chooseTypingEmoji(", 1)[1].split(
            "private func choose(", 1
        )[0]
        self.assertLess(action.index("documentEpoch == expectedEpoch"),
                        action.index("self.proxy.replaceTrailingLatinWord("))
        self.assertIn("let selection = document.selectedText", controller)
        self.assertIn("before: before, after: after, selection: selection", controller)
        self.assertIn("EmojiCatalog.canReplaceTypingMatch(", controller)
        self.assertIn("EmojiTypingIndex.Match(source: typed, emoji: replacement)", controller)
        self.assertIn("let after = document.documentContextAfterInput", controller)
        self.assertIn("guard before == expectedContext", controller)
        self.assertIn("EmojiCatalog.remember(emoji)", action)
        self.assertNotIn("LatinWordSuggestions.shared.remember", action)
        self.assertNotIn("self.proxy.deleteBackward", action)

    def test_fully_qualified_order_search_metadata(self):
        fixture = """# Version: 18.0
# group: Smileys & Emotion
1F600 ; fully-qualified # 😀 E1.0 grinning face
1F600 ; unqualified # 😀 E1.0 grinning face
1F469 200D 1F4BB ; fully-qualified # 👩‍💻 E4.0 woman technologist
# group: Flags
1F1ED 1F1F0 ; fully-qualified # 🇭🇰 E2.0 flag: Hong Kong SAR China
"""
        entries = MOD.parse_catalog(fixture)
        self.assertEqual(len(entries), 3)
        self.assertEqual(entries[0], ("Smileys & Emotion", "grinning face", "😀"))
        self.assertEqual(entries[1][2], "👩‍💻")
        self.assertEqual(entries[2][1], "flag: Hong Kong SAR China")


if __name__ == "__main__":
    unittest.main()
