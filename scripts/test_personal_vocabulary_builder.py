"""Entry-point regression: keyboard candidate + uses the existing local alias owner."""
import os, subprocess, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
def source(path):
    base = os.environ.get("ALTCANTO_VOCAB_BASE")
    return subprocess.check_output(["git","show",f"{base}:{path}"],cwd=ROOT,text=True) if base else (ROOT/path).read_text()

class VocabularyBuilderTests(unittest.TestCase):
    def setUp(self):
        self.layout=source("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        self.pad=source("SayboardKeyboard/Views/CantoneseSpellingInteraction.swift")
    def test_candidate_strip_and_expanded_grids_append_action(self):
        for start,end,grid in [("private func candidateStrip(","private var expandedLatinCandidateGrid","false"),("private var expandedLatinCandidateGrid","private var expandedShapeCandidateGrid","true"),("private var expandedCandidateGrid","private var canAddVocabulary","true")]:
            section=self.layout.split(start,1)[1].split(end,1)[0]
            self.assertIn(f"if self.canAddVocabulary {{ self.addVocabularyButton(grid: {grid}) }}",section)
            self.assertGreater(section.rindex("self.addVocabularyButton"),section.rindex("ForEach"))
        self.assertNotIn("addVocabularyButton",self.layout.split("private var expandedShapeCandidateGrid",1)[1].split("private var expandedCandidateGrid",1)[0])
    def test_local_editor_does_not_insert_or_replace_host(self):
        self.assertIn("struct CantoneseVocabularyPad",self.pad)
        editor=self.pad.split("struct CantoneseVocabularyPad",1)[1]
        self.assertNotIn("proxy.",editor)
        self.assertIn("self.draft.append(text: candidate.text, canonical: candidate.romanization)",editor)
        self.assertIn("self.failed = !self.onSave(entry)",editor)
        self.assertIn("candidates(for: self.code, limit: 200)",editor)
    def test_explicit_caret_owned_save_and_secure_guard(self):
        section=self.layout.split("private var canAddVocabulary",1)[1].split("private func shapeSpellingHold",1)[0]
        self.assertIn("!self.usesShapeMode",section)
        self.assertIn("hostInputTraits.allowsManualTextSuggestions",section)
        self.assertIn("self.trackedTextMatches",section)
        self.assertIn("request.caret == self.proxy.shapeLiteralCaret()",section)
        self.assertIn("request == self.vocabularyRequest",section)
        self.assertIn("CantonesePersonalSpelling.save(entry, defaults: AppGroup.sharedDefaults)",section)
        self.assertIn("self.updateCandidates()",section)
        self.assertIn("request.caret != self.proxy.shapeLiteralCaret()",self.layout)
        self.assertNotIn("insertText",section)
    def test_accessibility_and_existing_gesture_owners(self):
        self.assertIn("self.editingSpelling || self.vocabularyRequest != nil",self.layout)
        self.assertIn("add-personal-vocabulary-grid",self.layout)
        self.assertIn("add-personal-vocabulary-strip",self.layout)
        self.assertIn("personal-vocabulary-editor",self.pad)
        self.assertEqual(self.layout.count(".modifier(self.spellingHold(for:"),2)
        self.assertEqual(self.layout.count(".modifier(self.shapeSpellingHold(for:"),2)
        self.assertIn("self.vocabularyRequest = nil",self.layout)

if __name__=="__main__": unittest.main()
