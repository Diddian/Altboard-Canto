"""Source contracts for local Emoji navigation and native keyboard switching."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parent.parent


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


def function(text, name):
    body = text.split(f"private func {name}(", 1)[1]
    return re.split(r"\n  (?:private |@discardableResult)", body, maxsplit=1)[0]


class EmojiNavigationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.chrome = source("SayboardKeyboard/Views/Layouts/KeyboardChrome.swift")
        cls.layout = source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        cls.emoji = source("SayboardKeyboard/Views/EmojiKeyboardView.swift")

    def test_smiley_routes_to_local_page_without_system_switch(self):
        bottom = self.chrome.split("struct KeyboardBottomRow:", 1)[1]
        self.assertIn("if let openEmoji = self.onEmojiAction", bottom)
        emoji = bottom.split("if let openEmoji = self.onEmojiAction", 1)[1].split(
            "} else if self.keyboardState.showsGlobeButton", 1
        )[0]
        self.assertIn("content: .nativeEmojiGlyph", emoji)
        self.assertEqual(emoji.count("openEmoji()"), 1)
        self.assertNotIn("NativeInputModeSwitchKey", emoji)
        self.assertNotIn("advanceToNextInputMode", emoji)
        self.assertIn('.accessibilityLabel("Emoji")', emoji)
        self.assertIn("onEmojiAction: { self.openEmojiPage() }", self.layout)
        self.assertIn("self.showsEmojiPage = true", function(self.layout, "openEmojiPage"))
        self.assertIn("if self.showsEmojiPage {\n        EmojiKeyboardView(", self.layout)

    def test_abc_numbers_and_close_have_explicit_destinations(self):
        self.assertIn("onAlphabet: { self.closeEmojiPage(returningTo: .letters) }", self.layout)
        self.assertIn("onNumbers: { self.closeEmojiPage(returningTo: .numbers) }", self.layout)
        self.assertIn("onClose: { self.closeEmojiPage(returningTo: self.emojiReturnPage) }", self.layout)
        close = function(self.layout, "closeEmojiPage")
        self.assertIn("self.showsEmojiPage = false", close)
        self.assertIn("self.page = page", close)
        self.assertIn("self.updateCandidates()", close)

    def test_opening_emoji_preserves_pending_composition(self):
        opening = function(self.layout, "openEmojiPage")
        self.assertNotIn("self.clearComposition()", opening)
        self.assertNotIn("self.clearShapeComposition()", opening)
        self.assertNotIn("self.proxy.insertText", opening)
        self.assertNotIn("self.proxy.deleteBackward", opening)
        self.assertIn("self.cantoneseRefreshTask?.cancel()", opening)
        self.assertIn("self.latinRefreshTask?.cancel()", opening)

    def test_selection_has_one_insertion_owner_and_no_implicit_candidate(self):
        self.assertIn("onInsertEmoji: { self.insertEmoji($0) }", self.layout)
        self.assertEqual(self.emoji.count("self.onInsertEmoji(choice)"), 1)
        self.assertNotIn("self.proxy.insertText(choice)", self.emoji)
        insertion = function(self.layout, "insertEmoji")
        self.assertEqual(insertion.count("self.proxy.insertText(emoji)"), 1)
        self.assertNotIn("self.proxy.deleteBackward", insertion)
        self.assertNotIn("self.choose(", insertion)
        self.assertNotIn("self.chooseShape(", insertion)
        self.assertIn("epoch == self.keyboardState.documentEpoch", insertion)
        self.assertIn("self.shapeHostAnchor = self.proxy.documentContextBeforeInput()", insertion)

    def test_native_globe_remains_available_inside_emoji(self):
        toolbar = self.emoji.split("private var searchToolbar:", 1)[1].split(
            "private var searchKeypad:", 1
        )[0]
        self.assertIn("self.keyboardState.needsInputModeSwitchKey || self.keyboardState.showGlobeKey", toolbar)
        self.assertEqual(toolbar.count("NativeInputModeSwitchKey("), 1)
        self.assertIn('iconName: "globe"', toolbar)
        self.assertIn("configure: self.keyboardState.configureInputModeListButton", toolbar)
        controller = source("SayboardKeyboard/KeyboardViewController.swift")
        self.assertIn("#selector(handleInputModeList(from:with:))", controller)
        self.assertIn("for: .allTouchEvents", controller)

    def test_search_space_and_delete_stay_out_of_host_text(self):
        self.assertIn('KeyButton(content: .text("Space"), sound: .modifier)', self.emoji)
        space = self.emoji.split('KeyButton(content: .text("Space"), sound: .modifier)', 1)[1].split(
            "} else {", 1
        )[0]
        self.assertIn('self.search += " "', space)
        self.assertNotIn("self.proxy", space)
        bottom = self.emoji.split("private var bottomRow:", 1)[1].split("private struct EmojiTouchCell", 1)[0]
        self.assertIn("if !self.searchActive {\n        KeyButton", bottom)
        keypad = self.emoji.split("private var searchKeypad:", 1)[1].split(
            "private var bottomRow:", 1
        )[0]
        self.assertIn("onDeleteIntercept: self.deleteSearchCharacter", keypad)
        self.assertIn("onTapDeleteIntercept: self.deleteSearchCharacter", keypad)
        self.assertIn("return true", function(self.emoji, "deleteSearchCharacter"))
        self.assertIn('Text("No Emoji found")', self.emoji)
        self.assertIn('self.searchActive ? "Show Emoji results" : "Return"', bottom)

    def test_search_shares_typing_rows_and_shows_inline_results(self):
        self.assertIn("AlphabeticTouchRow(", function(self.emoji, "searchRow"))
        toolbar = self.emoji.split("private var searchToolbar:", 1)[1].split(
            "private var searchSuggestions:", 1
        )[0]
        self.assertIn("self.searchSuggestions", toolbar)
        self.assertIn("? 116.kbScaled : .infinity", toolbar)
        self.assertIn("self.refreshSearchShift()", toolbar)
        self.assertIn("SentenceCapitalization.shouldUseUppercase(after: self.search)", self.emoji)
        self.assertIn("EmojiCatalog.pickerSearch(", self.emoji)
        self.assertIn("JyutpingDictionary.shared.candidates(for: query, limit: limit)", self.emoji)
        suggestions = self.emoji.split("private var searchSuggestions:", 1)[1].split(
            "private var searchKeypad:", 1
        )[0]
        self.assertIn("self.searchResults.prefix(12)", suggestions)
        self.assertIn("self.selectEmoji(emoji)", suggestions)

    def test_romanized_search_preserves_direct_results_and_bounds_the_fallback(self):
        picker = source("SayboardKeyboard/EmojiCatalog.swift")
        self.assertIn("static func pickerSearch(", picker)
        method = picker.split("static func pickerSearch(", 1)[1].split(
            "private static func normalizedRomanizedQuery", 1
        )[0]
        self.assertIn("direct.isEmpty, cantoneseEnabled", method)
        self.assertIn("normalizedRomanizedQuery(query)", method)
        self.assertIn("romanizedWords(normalized, 6).prefix(6)", method)
        self.assertIn("if matches.count == pickerLimit { return matches }", method)
        self.assertNotIn(".flatMap", method)
        self.assertIn("self.searchResults = self.results(for: query)", self.emoji)
        result = function(self.emoji, "results")
        self.assertIn("preferredTypingLanguages.contains(\"yue\")", result)
        self.assertNotIn("self.proxy", result)

    def test_touch_accessibility_and_diagnostics_use_existing_owners(self):
        cell = self.emoji.split("private struct EmojiTouchCell:", 1)[1]
        self.assertEqual(cell.count("ImmediateKeyTouchSurface("), 1)
        self.assertIn("onCancelled: { self.cancel() }", cell)
        self.assertIn(".accessibilityAction {", cell)
        self.assertNotIn(".onTapGesture", cell)
        self.assertIn("FeatureDiagnostics.record(.keyboardEmoji, .selected)", self.emoji)
        self.assertIn("FeatureDiagnostics.record(.keyboardEmoji, .started)", self.layout)
        self.assertIn("FeatureDiagnostics.record(.keyboardEmoji, .completed)", self.layout)
        self.assertNotRegex(self.emoji, r"FeatureDiagnostics\.record\([^\n]*(?:choice|self\.search)")
        self.assertIn("let pages = self.pages", self.emoji)
        self.assertNotIn("self.pages[index].entries", self.emoji)

    def test_tone_drag_uses_rendered_geometry_and_keeps_all_variants(self):
        cell = self.emoji.split("private struct EmojiTouchCell:", 1)[1]
        self.assertIn("self.pickerGeometry.selection(", cell)
        self.assertIn("atX: Double(self.latestTouch.x), y: Double(self.latestTouch.y)", cell)
        self.assertNotIn("initialX", cell)
        self.assertNotIn("40.kbScaled -", cell)
        self.assertIn("pagerSize: size", self.emoji)
        self.assertIn("self.emojiPage(pages[index], index: index, size: geometry.size)", self.emoji)
        self.assertIn(".offset(x: CGFloat(self.pickerGeometry.centerOffsetX)", cell)
        self.assertIn("y: CGFloat(self.pickerGeometry.originY)", cell)
        self.assertIn("ForEach(0..<geometry.rows", cell)
        self.assertIn("variants.count", cell)
        self.assertNotIn("self.variants.prefix", cell)
        self.assertIn(".accessibilityActions {", cell)
        self.assertIn("ForEach(self.variants)", cell)

    def test_recent_hold_is_scoped_and_consumed_without_inserting_on_release(self):
        self.assertIn('let isRecentPage = page.group == "Recent"', self.emoji)
        self.assertIn("onHoldRecent: isRecentPage ? { self.showRecentRemoval(entry) } : nil", self.emoji)
        self.assertNotIn("onRemoveRecent:", self.emoji)
        begin = function(self.emoji, "begin")
        hold = begin.split("if let showRemoval", 1)[1].split("self.setChoosing(true)", 1)[0]
        self.assertLess(hold.index("self.cancel()"), hold.index("showRemoval()"))
        self.assertIn("return", hold)
        self.assertNotIn("self.onChoose(", hold)
        self.assertIn("guard self.pressed else { return }", function(self.emoji, "end"))
        self.assertIn("self.cancel()", function(self.emoji, "trackTouch"))

    def test_recent_removal_uses_native_cancel_and_voiceover_remove_actions(self):
        self.assertIn("private func removeRecent(", self.emoji)
        remove = function(self.emoji, "removeRecent")
        self.assertIn("EmojiCatalog.removeRecent(emoji)", remove)
        self.assertIn("self.recent.remove(emoji)", remove)
        self.assertNotRegex(remove, r"insert|onChoose|preferredTone")
        self.assertIn('.accessibilityAddTraits(.isModal)', self.emoji)
        self.assertIn('.allowsHitTesting(self.pendingRecentRemoval == nil)', self.emoji)
        prompt = function(self.emoji, "recentRemovalActions")
        self.assertIn("Button(role: .cancel)", prompt)
        self.assertIn("Button(role: .destructive)", prompt)
        self.assertIn("self.removeRecent(entry.emoji)", prompt)
        actions = self.emoji.split(".accessibilityActions {", 1)[1].split(".onDisappear", 1)[0]
        self.assertIn("if let showRemoval = self.onHoldRecent", actions)
        self.assertIn("showRemoval()", actions)
        self.assertNotIn("self.removeRecent(", actions)
        self.assertIn("ForEach(self.variants)", actions)


    def test_recent_glyph_and_voiceover_follow_exact_saved_tone(self):
        store = source("SayboardKeyboard/EmojiRecentsStore.swift")
        self.assertIn("isRecent ? stored : applyPreferredTone(stored)", store)
        cell = self.emoji.split("private struct EmojiTouchCell:", 1)[1]
        self.assertIn("EmojiRecentsStore.presentationGlyph(self.entry.emoji, isRecent: self.onHoldRecent != nil)", cell)
        self.assertIn("Text(verbatim: self.displayedEmoji)", cell)
        self.assertIn(".accessibilityLabel(self.onHoldRecent != nil ? self.displayedEmoji : self.entry.name)", cell)
        self.assertIn(".accessibilityAction { self.onChoose(self.displayedEmoji, nil) }", cell)
        self.assertIn(": self.displayedEmoji", function(cell, "end"))
        self.assertIn("EmojiCatalog.emoji($0, withTone: EmojiCatalog.preferredTone)", cell)

    def test_remove_confirmation_depicts_same_exact_glyph_and_localizes_hint(self):
        self.assertIn("Text(verbatim: entry.emoji)", function(self.emoji, "recentRemovalPrompt"))
        self.assertIn("self.removeRecent(entry.emoji)", function(self.emoji, "recentRemovalActions"))
        hint = "Use Actions to remove this emoji from Recents."
        self.assertIn('Text("' + hint + '", tableName: "EmojiRecents")', self.emoji)
        import json
        catalog = json.loads(source("SayboardKeyboard/EmojiRecents.xcstrings"))
        self.assertTrue({"de", "yue", "zh-Hans", "zh-Hant"}.issubset(catalog["strings"][hint]["localizations"]))

    def test_tapping_an_emoji_persists_recents_without_reordering_mounted_grid(self):
        pick = function(self.emoji, "selectEmoji")
        self.assertIn("_ = EmojiCatalog.remember(choice)", pick)
        self.assertNotIn("self.recent =", pick)
        self.assertNotIn(".onAppear { self.recent =", self.emoji)
        self.assertIn("EmojiRecentsStore.MountedPage(EmojiCatalog.recent())", self.emoji)
        self.assertIn("id: \\.element.id", self.emoji)
        self.assertIn("!self.recent.contains(entry.emoji)", self.emoji)
        self.assertIn("self.onInsertEmoji(choice)", pick)
        self.assertNotIn("self.removeRecent(", pick)
        self.assertNotIn("self.onClose(", pick)

    def test_tone_picker_releases_scroll_on_end_cancel_and_disappearance(self):
        self.assertIn("tonePickerCells = Set<String>()", self.emoji)
        self.assertIn('let id = "\\(index):\\(entry.id)"', self.emoji)
        self.assertIn("self.tonePickerCells.insert(id)", self.emoji)
        self.assertIn("self.tonePickerCells.remove(id)", self.emoji)
        self.assertIn(".scrollDisabled(!self.tonePickerCells.isEmpty)", self.emoji)
        self.assertIn(".scrollClipDisabled()", self.emoji)
        cell = self.emoji.split("private struct EmojiTouchCell:", 1)[1]
        self.assertIn(".onDisappear { self.cancel() }", cell)
        self.assertIn("guard self.choosing != value else { return }", function(cell, "setChoosing"))
        self.assertIn("self.onChoosingChanged(value)", function(cell, "setChoosing"))
        self.assertIn("self.setChoosing(false)", function(cell, "cancel"))
        self.assertIn("self.cancel()", function(cell, "end"))
        begin = function(cell, "begin")
        self.assertLess(begin.index("Task.sleep"), begin.index("self.setChoosing(true)"))

    def test_drag_cancels_both_hold_and_later_tap_in_every_emoji_page(self):
        cell = self.emoji.split("private struct EmojiTouchCell:", 1)[1]
        gesture = source("Shared/EmojiTonePickerGeometry.swift")
        self.assertIn("self.touchOrigin = point", function(cell, "begin"))
        move = function(cell, "trackTouch")
        release = function(cell, "end")
        cancel = function(cell, "cancel")
        self.assertIn("guard self.acceptsTravel(to: point) else", move)
        self.assertIn("guard self.acceptsTravel(to: point) else", release)
        self.assertLess(move.index("self.cancel()"), move.index("self.move(to: point)"))
        self.assertLess(release.index("self.acceptsTravel(to: point)"), release.index("self.onChoose"))
        self.assertIn("self.touchOrigin = nil", cancel)
        self.assertIn("self.pressed = false", cancel)
        self.assertIn("self.holdTask?.cancel()", cancel)
        self.assertNotIn("onHoldRecent", move)
        self.assertIn("isChoosingTone: self.choosing", function(cell, "acceptsTravel"))
        self.assertIn("isChoosingTone || hypot(deltaX, deltaY) <= tapSlop", gesture)

if __name__ == "__main__":
    unittest.main()
