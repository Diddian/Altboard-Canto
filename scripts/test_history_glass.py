"""Contract checks for the native iOS 26 History mic surface."""
import os
from pathlib import Path
import unittest

SOURCE = Path(os.environ.get("ALTCANTO_TEST_ROOT", Path(__file__).resolve().parents[1])) / "Sayboard/Views/HistoryListView.swift"

class HistoryGlassTests(unittest.TestCase):
    def test_native_interactive_glass_and_accessibility_fallback(self):
        text = SOURCE.read_text()
        self.assertIn("Button(action: self.microphoneTapped)", text)
        self.assertIn("#available(iOS 26.0, *), !self.reduceTransparency", text)
        self.assertIn(".glassEffect(self.reduceMotion ? .regular : .regular.interactive(), in: .circle)", text)
        self.assertIn(".tertiarySystemGroupedBackground", text)
        self.assertIn(".frame(width: 44, height: 44)", text)

if __name__ == "__main__":
    unittest.main()
