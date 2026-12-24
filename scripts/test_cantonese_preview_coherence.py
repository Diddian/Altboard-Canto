"""Read-only companion previews must reflect the live Cantonese keyboard mode."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SETTINGS = (ROOT / 'Sayboard/Views/KeyboardSettingsView.swift').read_text()
TUTORIAL = (ROOT / 'Sayboard/Views/Onboarding/KeyboardLayoutPreview.swift').read_text()
SHARED = ROOT / 'Sayboard/Views/KeyboardCantonesePreview.swift'


class CantonesePreviewCoherence(unittest.TestCase):
    def test_both_hosts_reuse_same_cantonese_mode_preview_state(self):
        for host in (SETTINGS, TUTORIAL):
            self.assertIn('KeyboardCantonesePreviewState.read()', host)
            self.assertIn('UserDefaults.didChangeNotification', host)
            self.assertIn('KeyboardCantonesePreviewBadge(state: self.cantonesePreview', host)

    def test_stroke_layout_and_radicals_are_visible_in_both_previews(self):
        for host in (SETTINGS, TUTORIAL):
            self.assertIn('self.cantonesePreview.mode == .stroke', host)
            self.assertIn('KeyboardStrokePreviewGrid(', host)
            self.assertIn('KeyboardPreviewRadicalHint(key:', host)

    def test_read_only_preference_snapshot_reuses_exact_live_policy(self):
        self.assertTrue(SHARED.exists())
        code = SHARED.read_text()
        for policy in ('InputMethodCatalog.isAvailable(', 'ChineseInputMode.effectiveMode(',
                       'ChineseInputMode.cycleModes(', 'settings.preferredTypingLanguages',
                       'SharedKey.keyboardChineseInputModeLocked'):
            self.assertIn(policy, code)
        self.assertNotIn('defaults.set(', code)
        self.assertNotIn('nextInCycle(', code)

    def test_visuals_reuse_shared_radicals_and_stroke_inventory(self):
        self.assertTrue(SHARED.exists())
        code = SHARED.read_text()
        self.assertIn('ChineseShapeKeys.hint(for:', code)
        self.assertIn('ChineseStrokeKeys.keys[index]', code)
        self.assertIn('ChineseStrokeKeys.alternates[index]', code)
        self.assertIn('lock.fill', code)
        self.assertIn('interactive: Bool', code)
        self.assertIn('if self.interactive', code)

    def test_cantonese_badge_reserves_space_without_dropping_other_controls(self):
        toolbar = SETTINGS.split('private var alphabetToolbar: some View', 1)[1].split('private func', 1)[0]
        self.assertIn('self.cantonesePreview.available ? 1 : 0', toolbar)
        self.assertIn('min(48, max(0, (geometry.size.width - mic - 15.34', toolbar)
        self.assertIn('self.key("globe", width: side)', toolbar)
        # Same fixed-padding control budget at representative phone widths.
        for width in (320, 375, 390, 430):
            for count in range(1, 6):
                side = min(48, max(0, (width - 86 - 15.34 - (count + 1) * 6) / count))
                self.assertLessEqual(count * side + 86 + 15.34 + (count + 1) * 6, width + 1e-8)
