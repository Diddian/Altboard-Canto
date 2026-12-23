from pathlib import Path
import json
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
        self.assertIn("CantoneseOutput.sourceForDictationTranslation(", row)
        self.assertIn("source, preferredLanguages: self.record.recognitionLanguages", row)
        self.assertIn(").previewText", row)
        self.assertNotIn("self.record.originalASR =", row)
        self.assertIn("Text(verbatim: source)", row)
        self.assertIn("if self.record.isTranslation, let target = self.record.outputLanguageCode", row)
        self.assertIn("if let source = self.originalLanguageText, !source.isEmpty, source != self.displayedText", row)
        label_lines = [line for line in row.splitlines() if 'Text("Original Language")' in line
                       or 'Text("Translation · ' in line]
        self.assertEqual(len(label_lines), 2)
        self.assertGreater(len(label_lines[0]) - len(label_lines[0].lstrip()),
                           len(label_lines[1]) - len(label_lines[1].lstrip()))
    def test_history_attribution_uses_the_accepted_picker_snapshot(self):
        service = read("Sayboard/Services/SpeechRecognitionService.swift")
        final = read("Sayboard/Services/SpeechRecognitionService+Transcription.swift")
        self.assertEqual(service.count("self.currentAcceptedTranslationCode = nil"), 2)
        accepted, save = final.split("func saveHistoryRecord(", 1)
        self.assertIn("self.currentAcceptedTranslationCode = PreferredVoiceLanguages.acceptedTranslationCode(", accepted)
        self.assertIn("for: options, receivedModelOutput: !modelOutputMissing", accepted)
        self.assertIn("outputLanguageCode: self.currentAcceptedTranslationCode", save)
        self.assertNotIn("voiceOutputConfiguration", save)
        self.assertIn("originalASR: self.currentRawTranscription", save)

    def test_translated_edits_save_without_entering_original_speech_learning(self):
        row = read("Sayboard/Views/HistoryRowView.swift")
        store = read("Shared/HistoryStore.swift")
        self.assertIn('if self.record.isTranslation { Text("Save") } else { Text("Save & Learn") }', row)
        self.assertIn('Text("Edit Translation", tableName: "Storage")', row)
        self.assertIn('Text("Translation edits are saved without learning speech corrections.", tableName: "Storage")', row)
        self.assertLess(store.index("guard self.writeRecords(records)"),
                        store.index("guard !original.isTranslation else { return true }"))
        self.assertLess(store.index("guard !original.isTranslation else { return true }"),
                        store.index("let edited = [records[index]]"))
        for path in ("Shared/SpeechCorrectionLearning.swift", "Shared/LatinSpeechCorrectionLearning.swift"):
            self.assertIn("guard !record.isTranslation,", read(path))
        entries = json.loads(read("Sayboard/Storage.xcstrings"))["strings"]
        for key in ("Edit Translation", "Translation edits are saved without learning speech corrections."):
            for locale in ("en", "de", "yue", "zh-Hant", "zh-Hans"):
                self.assertEqual(entries[key]["localizations"][locale]["stringUnit"]["state"], "translated")

    def test_settings_distinguishes_models_from_subsections(self):
        settings = read("Sayboard/Views/SettingsView.swift")
        self.assertIn('Label("AI Models", systemImage: "internaldrive")', settings)
        self.assertIn('Label("Speech Model", systemImage: "cpu")', settings)
        self.assertIn('Label("Text Model", systemImage: "text.bubble")', settings)
        self.assertIn('LabeledContent("AI Model"', read("Sayboard/Views/CustomQwenModelView.swift"))

if __name__ == "__main__":
    unittest.main()
