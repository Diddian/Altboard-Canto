"""Regressions for the #303 host recording glyph and preview alignment feedback."""
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(name):
    path = f"Sayboard/Views/{name}.swift"
    if baseline := os.environ.get("ALTCANTO_VISUAL_BASE"):
        return subprocess.check_output(["git", "show", f"{baseline}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class VisualFeedback(unittest.TestCase):
    def test_shared_recording_symbol_is_red_without_a_colored_disc(self):
        body = read("HostChrome").split("struct HostRecordingControlLabel:", 1)[1]
        self.assertIn('self.recording ? "stop.fill" : "mic.fill"', body)
        self.assertIn(".foregroundStyle(.red)", body)
        self.assertNotIn(".background", body)
        self.assertIn("var size: CGFloat = HostChrome.recordingTarget", body)
        self.assertIn(".hostCircularControl(size: self.size)", body)
        for screen in ("MeetingRecordsView", "ConversationView"):
            self.assertIn("HostRecordingControlLabel(", read(screen))
            self.assertIn("recording:", read(screen))

    def test_preview_follows_customization_without_disclosure_row_indent(self):
        source = read("KeyboardSettingsView")
        toggle = "DisclosureGroup(isExpanded: self.$showsKeyboardCustomization)"
        full_width = "if self.showsKeyboardCustomization {"
        self.assertIn(toggle, source)
        label = source.index('Label("Keyboard Customization"')
        self.assertLess(source.index(toggle), label)
        self.assertLess(label, source.index(full_width))
        child = source.split(full_width, 1)[1].split("LearningDataSettingsView()", 1)[0]
        self.assertIn("KeyboardTestPreview(", child)
        self.assertIn("EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)", child)
        self.assertNotIn("TextField(", source)

if __name__ == "__main__":
    unittest.main()
