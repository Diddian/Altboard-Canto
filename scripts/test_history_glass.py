"""Contract checks for the native iOS 26 History mic surface."""
import os
from pathlib import Path
import unittest

SOURCE = Path(os.environ.get("ALTCANTO_TEST_ROOT", Path(__file__).resolve().parents[1])) / "Sayboard/Views/HistoryListView.swift"

class HistoryGlassTests(unittest.TestCase):
    def test_one_native_glass_dock_and_accessibility_fallback(self):
        text = SOURCE.read_text()
        self.assertIn("Button(action: self.microphoneTapped)", text)
        self.assertEqual(text.count("HostCompactInputDock {"), 1)
        self.assertNotIn(".hostFloatingSurface(", text)
        shared = (SOURCE.parent / "HostChrome.swift").read_text().split("struct HostCompactInputDock", 1)[1].split("private struct HostFloatingSurface", 1)[0]
        self.assertEqual(shared.count(".hostFloatingSurface("), 1)
        self.assertIn("RoundedRectangle(cornerRadius: 24)", shared)
        self.assertNotIn(".hostCircularControl", text)
        self.assertIn("inline: true, size: HostChrome.touchTarget", text)
        chrome = (SOURCE.parent / "HostChrome.swift").read_text()
        self.assertIn("#available(iOS 26.0, *), !self.reduceTransparency", chrome)
        self.assertIn(".glassEffect(self.interactive && !self.reduceMotion ? .regular.interactive() : .regular,", chrome)
        self.assertIn(".secondarySystemGroupedBackground", chrome)
        self.assertIn("touchTarget: CGFloat = 44", chrome)
        self.assertIn(".frame(width: self.size, height: self.size)", chrome)

if __name__ == "__main__":
    unittest.main()
