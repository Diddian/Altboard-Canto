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
    def test_full_unicode_catalog_has_one_neutral_base_per_tone_family(self):
        rows = MOD.parse_catalog((ROOT / "scripts/data/emoji-test-17.0.txt").read_text())
        bases = MOD.canonical_tone_bases(rows)
        tones = lambda glyph: [ord(c) - 0x1F3FA for c in glyph if 0x1F3FB <= ord(c) <= 0x1F3FF]
        neutral = {glyph for _, _, glyph in rows if not tones(glyph)}
        self.assertEqual(len(bases), 3944)
        self.assertEqual(set(bases.values()), neutral)
        self.assertEqual(len(neutral), 1914)
        self.assertEqual(list(dict.fromkeys(bases.values())), [g for _, _, g in rows if g in neutral])
        self.assertTrue(all(bases[glyph] == glyph for glyph in neutral))
        families = {}
        for glyph, base in bases.items():
            families.setdefault(base, []).append(glyph)
        self.assertEqual(sum(len(items) == 26 for items in families.values()), 19)
        self.assertEqual(max(map(len, families.values())), 26)
        for base, glyphs in families.items():
            if len(glyphs) == 1:
                continue
            for tone in range(1, 6):
                uniform = [g for g in glyphs if tones(g) and set(tones(g)) == {tone}]
                self.assertEqual(len(uniform), 1, (base, tone))
            self.assertEqual(len({tuple(tones(g)) for g in glyphs}), len(glyphs))
        for toned, base in [("✌🏻", "✌️"), ("🖐🏽", "🖐️"), ("🕵🏿‍♀️", "🕵️‍♀️"),
                            ("🫱🏻‍🫲🏿", "🤝"), ("👩🏻‍🤝‍👩🏿", "👭"),
                            ("🧑🏻‍❤️‍💋‍🧑🏿", "💏"), ("🧑🏻‍❤️‍🧑🏿", "💑"),
                            ("🧑🏻‍🐰‍🧑🏿", "👯"), ("🧑🏻‍🫯‍🧑🏿", "🤼")]:
            self.assertEqual(bases[toned], base)

    def test_tone_base_builder_fails_closed_for_unpaired_or_ambiguous_neutral(self):
        with self.assertRaisesRegex(ValueError, "No unique neutral"):
            MOD.canonical_tone_bases([("People", "person: light skin tone", "🧑🏻")])
        with self.assertRaisesRegex(ValueError, "Ambiguous neutral"):
            MOD.canonical_tone_bases([("People", "person", "🧑"), ("People", "person", "👨")])

    def test_tone_metadata_is_emitted_and_used_by_actual_catalog(self):
        with tempfile.TemporaryDirectory() as temp:
            path = pathlib.Path(temp)
            source = path / "emoji-test.txt"
            source.write_text("# group: People & Body\n270C FE0F ; fully-qualified # ✌️ E0.6 victory hand\n270C 1F3FB ; fully-qualified # ✌🏻 E1.0 victory hand: light skin tone\n")
            output = path / "catalog.tsv"
            subprocess.run(["python3", str(ROOT / "scripts/build-emoji-catalog.py"),
                            "--input", str(source), "--output", str(output)], check=True)
            rows = output.read_text().splitlines()
            self.assertEqual(rows[0], "group\tname\temoji\tkeywords\tbase")
            self.assertEqual(rows[2].split("\t")[-1], "✌️")
        catalog = (ROOT / "SayboardKeyboard/EmojiCatalog.swift").read_text()
        self.assertIn("fields.count == 5", catalog)
        self.assertIn("canonicalBaseByGlyph", catalog)
        self.assertIn("EmojiToneIdentity.uniformPreference", catalog)
        self.assertIn("EmojiToneIdentity.preferredToneChoices", catalog)
        self.assertIn("EmojiToneIdentity", (ROOT / "scripts/verify-emoji-tone-identity.swift").read_text())

    def test_localized_region_aliases_use_official_short_names_and_ignore_inheritance(self):
        rows = [("Flags", "flag: Hong Kong SAR China", "🇭🇰"),
                ("Flags", "flag: Germany", "🇩🇪"),
                ("Flags", "flag: Japan", "🇯🇵"),
                ("People", "handshake", "🤝"),
                ("People", "handshake: light skin tone", "🤝🏻")]
        primary = "<ldml><annotations><annotation cp='🤝'>handshake</annotation></annotations></ldml>".encode()
        derived = "<ldml><annotations><annotation cp='🇭🇰' type='tts'>旗: 中國香港特別行政區</annotation><annotation cp='🇩🇪'>Flagge</annotation><annotation cp='🤝'>握手</annotation><annotation cp='🤝🏻'>tone label</annotation></annotations></ldml>".encode()
        territories = """<ldml><localeDisplayNames><territories>
            <territory type='HK'>中國香港特別行政區</territory><territory type='HK' alt='short'>香港</territory>
            <territory type='HK' alt='variant'>not a short label</territory>
            <territory type='DE'>德國</territory><territory type='DE' alt='short'>↑↑↑</territory>
            <territory type='JP'>日本</territory><territory type='JP' alt='short'>Japan</territory>
        </territories></localeDisplayNames></ldml>""".encode()
        result = MOD.localized_keyword_index([primary], [derived], [territories], rows)
        self.assertIn("香港", result["🇭🇰"])
        self.assertIn("中國香港特別行政區", result["🇭🇰"])
        self.assertNotIn("not a short label", result["🇭🇰"])
        self.assertEqual(result["🇩🇪"], {"德國", "Flagge"})
        self.assertEqual(result["🇯🇵"], {"日本", "Japan"})
        self.assertEqual(result["🤝"], {"handshake", "握手"})
        self.assertNotIn("🤝🏻", result, "derived labels for toned variants do not bloat neutral search")

    def test_every_cldr_input_family_is_pinned_and_typing_prefers_unambiguous_flag_aliases(self):
        for family in (MOD.CLDR_CHECKSUMS, MOD.CLDR_DERIVED_CHECKSUMS, MOD.CLDR_TERRITORY_CHECKSUMS):
            self.assertEqual(set(family), {"en", "de", "yue", "zh", "zh_Hant", "zh_Hant_HK"})
            self.assertTrue(all(len(digest) == 64 for digest in family.values()))
        index = (ROOT / "SayboardKeyboard/EmojiTypingIndex.swift").read_text()
        catalog = (ROOT / "SayboardKeyboard/EmojiCatalog.swift").read_text()
        self.assertIn("localizedRegionMatches", index)
        self.assertIn("ambiguousRegionKeywords", index)
        self.assertLess(index.index(".merging(regionNames)"), index.index(".merging(keywordMatches)"))
        self.assertIn("preferredSearchEntry", catalog)
        self.assertIn("typingIndex.suggestion(for: rawQuery)", catalog)
        self.assertIn("row.entry.emoji != preferred?.emoji", catalog)

    def test_local_pinned_cldr_read_requires_all_three_verified_input_families(self):
        import hashlib
        from unittest.mock import patch
        rows = [("Flags", "flag: Hong Kong SAR China", "🇭🇰")]
        primary = "<ldml><annotations/></ldml>".encode()
        derived = "<ldml><annotations><annotation cp='🇭🇰'>旗</annotation></annotations></ldml>".encode()
        territory = "<ldml><localeDisplayNames><territories><territory type='HK' alt='short'>香港</territory></territories></localeDisplayNames></ldml>".encode()
        with tempfile.TemporaryDirectory() as temp:
            path = pathlib.Path(temp)
            (path / "derived").mkdir()
            (path / "territories").mkdir()
            for subdir, data in [("", primary), ("derived", derived), ("territories", territory)]:
                (path / subdir / "en.xml").write_bytes(data)
            checksums = lambda data: {"en": hashlib.sha256(data).hexdigest()}
            with patch.object(MOD, "CLDR_CHECKSUMS", checksums(primary)), \
                 patch.object(MOD, "CLDR_DERIVED_CHECKSUMS", checksums(derived)), \
                 patch.object(MOD, "CLDR_TERRITORY_CHECKSUMS", checksums(territory)):
                self.assertEqual(MOD.load_keywords(path, rows)["🇭🇰"], {"旗", "香港"})
                (path / "territories/en.xml").write_bytes(territory + b" ")
                with self.assertRaisesRegex(ValueError, "territories checksum"):
                    MOD.load_keywords(path, rows)
        self.assertEqual(MOD.regional_indicator_code("🇩🇪"), "DE")
        self.assertIsNone(MOD.regional_indicator_code("🏴"))
        self.assertIsNone(MOD.regional_indicator_code("🎸"))

    def test_remote_cldr_retries_partial_read_but_not_forbidden_and_stops_after_three(self):
        import http.client
        import urllib.error
        from unittest.mock import patch, MagicMock
        partial = MagicMock()
        partial.__enter__.return_value.read.side_effect = http.client.IncompleteRead(b"partial", 7)
        complete = MagicMock()
        complete.__enter__.return_value.read.return_value = b"complete"
        url = "https://example.invalid/fixture.xml"
        with patch.object(MOD.urllib.request, "urlopen", side_effect=[partial, complete]) as read, \
             patch.object(MOD.time, "sleep"):
            self.assertEqual(MOD.read_cldr_remote(url), b"complete")
            self.assertEqual(read.call_count, 2)
        with patch.object(MOD.urllib.request, "urlopen", return_value=partial) as read, \
             patch.object(MOD.time, "sleep"):
            with self.assertRaises(http.client.IncompleteRead):
                MOD.read_cldr_remote(url)
            self.assertEqual(read.call_count, 3)
        denied = urllib.error.HTTPError(url, 403, "denied", {}, None)
        with patch.object(MOD.urllib.request, "urlopen", side_effect=denied) as read:
            with self.assertRaises(urllib.error.HTTPError):
                MOD.read_cldr_remote(url)
            self.assertEqual(read.call_count, 1)

    def test_remote_cldr_family_urls_are_explicit_and_checksum_verified(self):
        import hashlib
        from unittest.mock import patch, MagicMock
        primary = "<ldml><annotations/></ldml>".encode()
        derived = "<ldml><annotations><annotation cp='🇭🇰'>旗</annotation></annotations></ldml>".encode()
        territory = "<ldml><localeDisplayNames><territories><territory type='HK' alt='short'>香港</territory></territories></localeDisplayNames></ldml>".encode()
        payloads = {f"{MOD.CLDR_SOURCE}/en.xml": primary,
                    f"{MOD.CLDR_DERIVED_SOURCE}/en.xml": derived,
                    f"{MOD.CLDR_TERRITORY_SOURCE}/en.xml": territory}
        checksums = lambda data: {"en": hashlib.sha256(data).hexdigest()}
        def response(url, timeout):
            result = MagicMock()
            result.__enter__.return_value.read.return_value = payloads[url]
            return result
        with patch.object(MOD, "CLDR_CHECKSUMS", checksums(primary)), \
             patch.object(MOD, "CLDR_DERIVED_CHECKSUMS", checksums(derived)), \
             patch.object(MOD, "CLDR_TERRITORY_CHECKSUMS", checksums(territory)), \
             patch.object(MOD.urllib.request, "urlopen", side_effect=response) as read:
            self.assertEqual(MOD.load_keywords(None, [("Flags", "flag: Hong Kong", "🇭🇰")])["🇭🇰"],
                             {"香港", "旗"})
            self.assertCountEqual([c.args[0] for c in read.call_args_list], payloads.keys())

    def test_preferred_tone_cache_matches_every_pinned_rgi_family_and_hot_path_does_not_scan(self):
        rows = MOD.parse_catalog((ROOT / "scripts/data/emoji-test-17.0.txt").read_text())
        groups = {}
        bases = MOD.canonical_tone_bases(rows)
        for _, _, glyph in rows:
            groups.setdefault(bases[glyph], []).append(glyph)
        def uniform(glyph):
            tones = {ord(c) - 0x1F3FA for c in glyph if 0x1F3FB <= ord(c) <= 0x1F3FF}
            return 0 if not tones else next(iter(tones)) if len(tones) == 1 else None
        for base, variants in groups.items():
            cache = {}
            for glyph in variants:
                tone = uniform(glyph)
                if tone is not None and tone > 0:
                    cache.setdefault(tone, glyph)
            for tone in range(6):
                expected = next((g for g in variants if tone > 0 and uniform(g) == tone), base)
                self.assertEqual(cache.get(tone, base), expected, (base, tone))
        catalog = (ROOT / "SayboardKeyboard/EmojiCatalog.swift").read_text()
        hot = catalog.split("static func emoji(_ base:", 1)[1].split("static func selectedTone", 1)[0]
        self.assertIn("preferredTonesByBase[canonical]?[tone]", hot)
        self.assertNotIn("variants.map", hot)
        self.assertNotIn(".first(where:", hot)
        self.assertIn("EmojiToneIdentity.preferredToneChoices", catalog)
        self.assertIn("if Self.preferredTone > 0", catalog)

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

    def test_recent_one_page_is_bounded_and_remains_spatially_stable_until_reopened(self):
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
        self.assertIn("@State private var recent = EmojiRecentsStore.MountedPage(EmojiCatalog.recent())", view)
        self.assertNotIn("self.recent = EmojiCatalog.remember(choice)", view)
        pick = view.split("private func selectEmoji", 1)[1].split("private var searchToolbar", 1)[0]
        self.assertLess(pick.index("self.onInsertEmoji(choice)"), pick.index("_ = EmojiCatalog.remember(choice)"))
        self.assertNotIn("self.recent =", pick)
        self.assertIn("self.recent.remove(emoji)", view)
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
        self.assertIn("self.keyboardState.hostInputTraits.allowsManualTextSuggestions", strip)
        self.assertNotIn("disallowsAutoCorrection", strip)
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
        self.assertLess(action.index("documentEpoch == owner.epoch"),
                        action.index("self.proxy.replaceExplicitSuggestion("))
        self.assertIn("let selection = document.selectedText", controller)
        self.assertIn("before: current.before, after: current.after, selection: selection", controller)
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
