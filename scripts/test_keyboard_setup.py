"""Offline contracts for keyboard setup examples and language ownership."""
import importlib.util
import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "keyboard_setup_shapes", ROOT / "scripts/build-chinese-shapes.py"
)
SHAPES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SHAPES)


class KeyboardSetupTests(unittest.TestCase):
    def test_tutorial_shape_codes_exist_in_both_generations(self):
        source = ROOT / "scripts/data/chinese-shapes"
        for method, code in [("quick", "of"), ("cangjie", "onf")]:
            for generation in (3, 5):
                name = f"{method}{generation}"
                rows = SHAPES.parse_table(SHAPES.download(name, source_directory=source), name)
                self.assertIn((code, "你"), {(key, word) for key, word, _ in rows})
        rows = SHAPES.parse_table(SHAPES.download("stroke5", source_directory=source), "stroke5")
        self.assertIn((",/,n/", "你"), {(key, word) for key, word, _ in rows})

    def test_typing_consumers_do_not_follow_speech_language_changes(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        self.assertNotIn("SharedSettings().preferredSpokenLanguages", layout)
        self.assertIn("InputMethodCatalog.isAvailable(", layout)
        self.assertIn("for: SharedSettings().preferredTypingLanguages", layout)
        self.assertIn("let preferred = SharedSettings().preferredTypingLanguageIdentifiers", layout)
        self.assertIn(".onChange(of: SharedSettings().preferredTypingLanguageIdentifiers)", layout)
        swipe = (ROOT / "SayboardKeyboard/Views/AlphabeticTouchRow.swift").read_text()
        self.assertIn("SharedSettings().preferredTypingLanguageIdentifiers", swipe)
        self.assertNotIn("SharedSettings().preferredSpokenLanguages", swipe)
        voice = (ROOT / "Sayboard/Views/Onboarding/OnboardingLanguagesView.swift").read_text()
        self.assertIn("settings.preferredSpokenLanguages = self.draft.languages", voice)
        self.assertNotIn("settings.preferredTypingLanguages = self.draft.languages", voice)

    def test_chinese_input_mode_lock_is_persisted_and_guards_switching(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        keys = (ROOT / "SayboardKeyboard/Views/KeyButton.swift").read_text()
        constants = (ROOT / "Shared/Constants.swift").read_text()
        self.assertIn('keyboardChineseInputModeLocked = "canto.keyboard.chineseInputModeLocked.v1"', constants)
        self.assertIn("@AppStorage(SharedKey.keyboardChineseInputModeLocked", layout)
        self.assertIn("private var chineseModeLocked = false", layout)
        self.assertIn("self.chineseModeLocked.toggle()", layout)
        cycle = layout.split("private func cycleChineseMode()", 1)[1].split("private func", 1)[0]
        locked = cycle.split("if self.chineseModeLocked {", 1)[1].split("}", 1)[0]
        self.assertIn("self.chineseModeLocked = false", locked)
        self.assertIn("return", locked)
        self.assertNotIn("self.clearComposition()", locked)
        self.assertLess(cycle.index("if self.chineseModeLocked"), cycle.index("self.clearComposition()"))
        self.assertIn("self.chineseModeRaw = next.rawValue", cycle)
        owner, mode_key = keys.split("struct ChineseInputModeKey", 1)
        shared = owner.split("func keyboardTapOrHold(", 1)[1]
        self.assertIn(".exclusively(before: TapGesture())", shared)
        self.assertIn("case .first: onHold()", shared)
        self.assertIn("case .second: onTap()", shared)
        self.assertIn(".keyboardTapOrHold(holding: self.$isHolding, onTap: self.performTap,", mode_key)
        self.assertIn("onHold: self.performToggleLock", mode_key)
        self.assertNotIn(".simultaneousGesture(", mode_key)
        self.assertIn('Image(systemName: "lock.fill")', mode_key)
        self.assertIn(".overlay(alignment: .bottomTrailing)", mode_key)
        self.assertIn(".accessibilityAction(named:", mode_key)

    def test_live_cantonese_controls_respect_host_eligibility_without_writing_preferences(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        availability = layout.split("private var offersCantonese:", 1)[1].split(
            "private var chineseMode:", 1
        )[0]
        self.assertIn("InputMethodCatalog.isAvailable(", availability)
        self.assertIn("asciiOnly: self.keyboardState.hostInputTraits.usesASCIITypingOnly", availability)
        self.assertIn("guard self.offersCantonese else { return .phonetic }", layout)
        self.assertRegex(layout, r"if self\.offersCantonese \{\s+self\.cantoneseModeKey")
        self.assertIn("cantoneseAvailable: self.offersCantonese", layout)
        self.assertEqual(layout.count("ChineseInputModeKey("), 1)
        for action, write in (("toggleChineseModeLock", "self.chineseModeLocked.toggle()"),
                              ("cycleChineseMode", "self.chineseModeRaw = next.rawValue")):
            function = layout.split(f"private func {action}()", 1)[1].split("private func", 1)[0]
            self.assertLess(function.index("guard self.offersCantonese else { return }"),
                            function.index(write))

    def test_unrelated_typing_preferences_refresh_candidates_without_abandoning_preedit(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        changed = layout.split(".onChange(of: SharedSettings().preferredTypingLanguageIdentifiers)", 1)[1].split(
            ".onChange(of:", 1
        )[0]
        self.assertIn("{ previous, current in", changed)
        self.assertRegex(changed, r"InputMethodCatalog\.shouldResetComposition\([\s\S]+?"
                                 r"\) \{\s+self\.clearComposition\(\)\s+"
                                 r"self\.clearShapeComposition\(\)\s+\}")
        self.assertEqual(changed.count("self.clearComposition()"), 1)
        self.assertEqual(changed.count("self.clearShapeComposition()"), 1)
        self.assertIn("self.updateCandidates()", changed)
        epoch = layout.split(".onChange(of: self.keyboardState.documentEpoch)", 1)[1].split(
            ".onChange(of:", 1
        )[0]
        for clear in ("self.clearComposition()", "self.clearShapeComposition()"):
            self.assertIn(clear, epoch)

    def test_committed_suggestions_keep_the_existing_mode_control_reachable(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        toolbar = layout.split("private var toolbar:", 1)[1].split(
            "private var cantoneseModeKey:", 1
        )[0]
        self.assertEqual(toolbar.count("self.idleCantoneseModeKey"), 5)
        for surface in ("self.swipeCandidateStrip", "self.nextCantoneseCandidateStrip",
                        "self.nextLatinCandidateStrip", "self.typingEmojiCell(emoji, context: context)"):
            self.assertRegex(toolbar, r"self\.idleCantoneseModeKey\s+" + re.escape(surface))
        self.assertRegex(toolbar, r"recoverableDictationPreview == nil \{\s+"
                                  r"self\.idleCantoneseModeKey\s+\}\s+self\.hongKongShorthandCell")
        active = toolbar.split("self.candidateStrip(shorthand: shorthand)", 1)[1].split(
            "self.swipeAlternatives.isEmpty {", 1
        )[0]
        self.assertNotIn("self.idleCantoneseModeKey", active)
        self.assertIn("self.dismissCandidates()", active)
        helper = layout.split("private var idleCantoneseModeKey:", 1)[1].split(
            "private func toggleCandidateGrid", 1
        )[0]
        for gate in ("self.isCursorTracking", "self.keyboardState.showsVoiceStatus"):
            self.assertIn(gate, helper)
        # Reconstruct the verified #354 contract: composing must not hide the
        # only Cantonese input method toggle; voice/cursor interaction still gates it.
        self.assertNotIn("self.hasActiveLetterComposition", helper)
        self.assertNotIn("self.showsCandidateGrid", helper)
        self.assertIn("self.cantoneseModeKey }\n        self.candidateStrip", toolbar)
        self.assertIn("self.cantoneseModeKey", helper)
        self.assertIn("onTap: self.cycleChineseMode, onToggleLock: self.toggleChineseModeLock", layout)
        self.assertIn("self.swipeAlternatives.prefix(3)", layout)
        self.assertIn("let width = geometry.size.width / 3", layout)

    def test_unmatched_shape_letters_are_not_erased_by_explicit_space_or_return(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        ctrl = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text()
        boundary = layout.split("private func commitShapeBoundary(", 1)[1].split(
            "private func handleSpace()", 1
        )[0]
        self.assertIn("ChineseShapeBoundaryPolicy.unmatchedLiteral(", boundary)
        self.assertIn("hasShapeCandidate: first != nil", boundary)
        self.assertLess(boundary.index("requiresVerifiedCaret: true"), boundary.index("self.clearShapeComposition()"))
        self.assertIn("self.chooseShape(first)", boundary)
        self.assertIn("guard !first.requiresSelection", boundary)
        self.assertIn("_ = self.commitShapeBoundary(addSpace: true)", layout)
        self.assertIn("!self.commitShapeBoundary(addSpace: false) { return }", layout)
        self.assertEqual(layout.count("requiresVerifiedCaret: true"), 1)
        capture = layout.split("private func appendShapeCode(", 1)[1].split(
            "private func deleteShapeStroke()", 1
        )[0]
        self.assertIn("let caret = self.proxy.shapeLiteralCaret()", capture)
        self.assertIn("self.unmatchedShapeLiteralCaret = caret", capture)
        commit = layout.split("private func commitShapeLatin(", 1)[1].split(
            "private func insertShapePunctuation(", 1
        )[0]
        verify = commit.split("if requiresVerifiedCaret", 1)[1].split("guard self.usesShapeMode", 1)[0]
        self.assertIn("at: self.unmatchedShapeLiteralCaret, current: self.proxy.shapeLiteralCaret()", verify)
        self.assertIn("return false", verify)
        self.assertNotIn("clearShapeComposition", verify)
        self.assertLess(commit.index("canCommitUnmatchedLiteral"), commit.index("self.proxy.insertText"))
        self.assertEqual(commit.count("self.proxy.insertText"), 1)
        current_field = ctrl.split("private func currentShapeLiteralCaret()", 1)[1].split(
            "private func makeKeyboardProxy", 1
        )[0]
        for requirement in ("self.keyboardState.hostInputTraits.allowsManualTextSuggestions",
                            "proxy.isSecureTextEntry != true", "contentType != .password",
                            "proxy.selectedText?.isEmpty != false", "self.availableDocumentIdentifier()",
                            "before != nil || after != nil || !proxy.hasText",
                            "before: before, after: after"):
            self.assertIn(requirement, current_field)

    def test_emoji_preserving_shape_preedit_revalidates_both_caret_snapshots(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        policy = (ROOT / "Shared/ChineseInputMode.swift").read_text()
        action = layout.split("private func insertEmoji(", 1)[1].split(
            "private func closeEmojiPage(", 1
        )[0]
        self.assertIn("let beforeInsertion = preserveShape && self.unmatchedShapeLiteralCaret != nil", action)
        self.assertLess(action.index("beforeInsertion"), action.index("self.proxy.insertText(emoji)"))
        self.assertIn("original: self.unmatchedShapeLiteralCaret, beforeInsertion: beforeInsertion", action)
        self.assertIn("afterInsertion: beforeInsertion == nil ? nil : self.proxy.shapeLiteralCaret(), inserted: emoji", action)
        self.assertLess(action.index("self.proxy.insertText(emoji)"),
                        action.index("self.unmatchedShapeLiteralCaret ="))
        self.assertEqual(action.count("self.proxy.insertText(emoji)"), 1)
        self.assertIn("self.shapeHostAnchor = self.proxy.documentContextBeforeInput()", action)
        self.assertIn("self.clearShapeComposition()", action)
        self.assertNotIn("commitShapeLatin(", action)
        helper = policy.split("static func rebaseAfterOwnInsertion(", 1)[1].split(
            "static func literalPayload(", 1
        )[0]
        for requirement in ("canCommitUnmatchedLiteral(at: original, current: beforeInsertion)",
                            "afterInsertion.document == beforeInsertion.document",
                            "afterInsertion.epoch == beforeInsertion.epoch",
                            "afterInsertion.after == beforeInsertion.after",
                            'afterInsertion.before == (beforeInsertion.before ?? "") + inserted'):
            self.assertIn(requirement, helper)
        self.assertIn("return nil", helper)
        self.assertIn("return afterInsertion", helper)

    def test_setup_messages_have_real_core_language_translations(self):
        catalog = json.loads((ROOT / "Shared/KeyboardSetup.xcstrings").read_text())
        self.assertEqual(catalog["sourceLanguage"], "en")
        for key, entry in catalog["strings"].items():
            for language in ("en", "zh-Hant", "de"):
                unit = entry["localizations"][language]["stringUnit"]
                self.assertEqual(unit["state"], "translated")
                self.assertTrue(unit["value"], (key, language))
        for key in ("Start typing without a download", "Use this method", "Typing languages"):
            self.assertNotEqual(catalog["strings"][key]["localizations"]["zh-Hant"]["stringUnit"]["value"], key)

    def test_probe_is_bounded_and_diagnostics_never_receive_its_text(self):
        view = (ROOT / "Sayboard/Views/Onboarding/OnboardingInputMethodView.swift").read_text()
        self.assertIn("String(self.response.prefix(32))", view)
        for line in view.splitlines():
            if "FeatureDiagnostics.record" in line:
                self.assertNotIn("response", line)
        self.assertNotIn("forKey: self.response", view)
        self.assertNotIn("set(self.response", view)

    def test_jyutping_key_keeps_its_badge_and_explains_the_phonetic_method(self):
        names = (ROOT / "Shared/ChineseInputMode.swift").read_text()
        setup = (ROOT / "Sayboard/Views/Onboarding/OnboardingInputMethodView.swift").read_text()
        keyboard = (ROOT / "SayboardKeyboard/Views/KeyButton.swift").read_text()
        catalog = json.loads((ROOT / "Shared/KeyboardSetup.xcstrings").read_text())["strings"]
        self.assertIn('case .phonetic: "拼"', names)
        self.assertIn('case .phonetic: "粵語拼音（Jyutping）"', names)
        self.assertIn('case .phonetic: "Jyutping · 粵語拼音"', setup)
        self.assertIn("self.mode.title", keyboard)
        self.assertIn("InputMethodCatalog.available(for: LanguagePriority.typingCodes(self.selection.languages))", setup)
        for key in ("Jyutping · 粵語拼音", "Lock Cantonese input method",
                    "Hold the input method key on the keyboard to unlock it."):
            self.assertTrue({"en", "de", "yue", "zh-Hant", "zh-Hans"}.issubset(catalog[key]["localizations"]))

    def test_live_method_and_lock_are_not_overwritten_by_unrelated_settings(self):
        setup = (ROOT / "Sayboard/Views/Onboarding/OnboardingInputMethodView.swift").read_text()
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        ctrl = (ROOT / "SayboardKeyboard/KeyboardViewController.swift").read_text()
        interactive = setup.split("struct KeyboardInputSetupView:", 1)[1].split(
            "private struct KeyboardInputSetupSelection:", 1
        )[0]
        self.assertIn("@AppStorage(SharedKey.keyboardChineseInputMode,", interactive)
        self.assertIn("@AppStorage(SharedKey.keyboardChineseInputModeLocked,", interactive)
        self.assertIn("methodLocked: self.$methodLocked", interactive)
        self.assertIn("mode: self.selectedMethod", interactive)
        self.assertIn("self.modeRaw = mode.rawValue", interactive)
        self.assertIn("guard settings.defaults.string(forKey: SharedKey.keyboardChineseInputMode) != mode.rawValue", interactive)
        self.assertIn("self.selection.saveForOnboarding(writeMethod: self.choseMethod)", setup)
        self.assertIn("if writeMethod { settings.defaults.set(self.mode.rawValue", setup)
        self.assertIn("func saveNonMethodChanges(", setup)
        update = setup.split("func saveNonMethodChanges(", 1)[1].split("private struct KeyboardInputSetupOptions", 1)[0]
        self.assertIn("if self.languages != previous.languages", update)
        self.assertIn("if self.arrangement != previous.arrangement", update)
        self.assertNotRegex(update, r"keyboardChineseInputMode|preferredSpokenLanguages|voiceOutputTarget")
        self.assertIn("store: UserDefaults(suiteName: AppGroup.identifier)", layout)
        self.assertIn("ChineseInputMode.effectiveMode(stored: self.chineseModeRaw, enabled: self.chineseModeCycle)", layout)
        self.assertIn("self.keyboardState.bootstrapLayoutSettings()", ctrl)
        self.assertIn("self.keyboardState.refresh()", ctrl)

    def test_action_bar_cycle_uses_the_settings_subset_with_live_active_mode(self):
        layout = (ROOT / "SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift").read_text()
        setup = (ROOT / "Sayboard/Views/Onboarding/OnboardingInputMethodView.swift").read_text()
        constants = (ROOT / "Shared/Constants.swift").read_text()
        catalog = json.loads((ROOT / "Shared/KeyboardSetup.xcstrings").read_text())
        self.assertIn('keyboardChineseInputModeCycle = "canto.keyboard.chineseInputModeCycle.v1"', constants)
        for source in (setup, layout):
            self.assertIn("@AppStorage(SharedKey.keyboardChineseInputModeCycle", source)
            self.assertIn("ChineseInputMode.defaultCycleRaw", source)
        self.assertIn("ChineseInputMode.cycleAfterChanging(mode, enabled: enabled, raw: self.modeCycleRaw)", setup)
        self.assertIn(".disabled(self.enabledModes == [mode])", setup)
        self.assertIn("ForEach(self.enabledModes, id:", setup)
        self.assertIn("self.enabledModes.contains(mode)", setup)
        self.assertIn('joined(separator: " → ")', setup)
        self.assertIn("self.modeRaw = effective.rawValue", setup)
        self.assertIn("self.modeCycleRaw = raw", setup)
        self.assertIn(".onChange(of: self.chineseMode)", layout)
        cycle = layout.split("private func cycleChineseMode()", 1)[1].split("private func", 1)[0]
        self.assertIn("after: self.chineseMode, enabled: self.chineseModeCycle, locked: self.chineseModeLocked", cycle)
        self.assertLess(cycle.index("guard next != self.chineseMode"), cycle.index("self.clearComposition()"))
        self.assertTrue({"en", "de", "yue", "zh-Hant", "zh-Hans"}.issubset(
            catalog["strings"]["Action bar input methods"]["localizations"]))


if __name__ == "__main__":
    unittest.main()
