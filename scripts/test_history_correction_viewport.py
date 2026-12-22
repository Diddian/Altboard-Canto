from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class HistoryCorrectionViewport(unittest.TestCase):
    def test_existing_inline_editor_has_stable_scroll_target_and_reports_lifecycle(self):
        row = read("Sayboard/Views/HistoryRowView.swift")
        self.assertIn("struct HistoryCorrectionAnchor: Hashable", row)
        self.assertIn(".id(HistoryCorrectionAnchor(recordID: self.record.id))", row)
        self.assertIn("self.onEditingChanged(true)", row)
        self.assertIn("self.onEditingChanged(false)", row)
        self.assertIn("guard !self.isEditing else { return }", row)
        self.assertIn("ViewThatFits(in: .horizontal)", row)
        self.assertNotIn(".sheet(isPresented: self.$isEditing)", row)
    def test_saved_raw_asr_is_rendered_separately_and_never_edited_in_place(self):
        row = read("Sayboard/Views/HistoryRowView.swift")
        self.assertIn("CantoneseOutput.sourceText(source, preferredLanguages: self.record.recognitionLanguages)", row)
        self.assertNotIn("self.record.originalASR =", row)
        self.assertIn("Text(verbatim: source)", row)
    def test_settings_distinguishes_models_from_subsections(self):
        settings = read("Sayboard/Views/SettingsView.swift")
        self.assertIn('Label("AI Models", systemImage: "internaldrive")', settings)
        self.assertIn('Label("Speech Model", systemImage: "cpu")', settings)
        self.assertIn('Label("Text Model", systemImage: "text.bubble")', settings)
        self.assertIn('LabeledContent("AI Model"', read("Sayboard/Views/CustomQwenModelView.swift"))

if __name__ == "__main__":
    unittest.main()
