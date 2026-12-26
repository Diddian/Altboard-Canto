"""Both personal editors must fill the same host proposal without adding rows on error."""
import os, subprocess, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]

def source(path):
    base = os.environ.get('ALTCANTO_GEOMETRY_BASE')
    return subprocess.check_output(['git', 'show', f'{base}:{path}'], cwd=ROOT, text=True) if base else (ROOT / path).read_text()

class CantoneseEditorGeometryTests(unittest.TestCase):
    def setUp(self):
        self.pad = source('SayboardKeyboard/Views/CantoneseSpellingInteraction.swift')
        self.geom = source('Shared/KeyboardLayoutGeometry.swift')
        self.layout = source('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
    def test_real_both_editors_share_proposal_geometry(self):
        self.assertIn('CantoneseEditorPadFrame(hasComponents: false)', self.pad)
        self.assertIn('CantoneseEditorPadFrame(hasComponents: true)', self.pad)
        self.assertIn('let geometry = KeyboardLayoutGeometry.cantoneseEditorPad(', self.pad)
        self.assertIn('availableHeight: bounds.size.height', self.pad)
        self.assertEqual(self.pad.count('height: geometry.keyHeight'), 2)
        self.assertEqual(self.pad.count('height: geometry.headerHeight'), 2)
        self.assertEqual(self.pad.count('height: geometry.draftHeight'), 2)
        self.assertEqual(self.pad.count('height: geometry.componentsHeight'), 1)
    def test_error_does_not_insert_an_extra_row(self):
        self.assertEqual(self.pad.count('CantoneseEditorTitle(failed: self.failed)'), 2)
        self.assertNotIn('if self.failed {\n        Text(', self.pad)
    def test_host_height_and_original_state_owner_unchanged(self):
        self.assertIn('static let fullTypingHeight: CGFloat = 277', self.geom)
        self.assertIn('.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)', self.layout)
        self.assertIn('self.vocabularyRequest = nil', self.layout)
        self.assertNotIn('setActionBarVisible', self.pad)
        self.assertNotIn('insertText', self.pad.split('struct CantoneseVocabularyPad',1)[1])
    def test_geometry_budget_is_shared_and_finite(self):
        self.assertIn('static func cantoneseEditorPad(', self.geom)
        self.assertIn('availableHeight.isFinite', self.geom)
        self.assertIn('scale.isFinite', self.geom)
        self.assertIn('let keyHeight = max(0,', self.geom)
        self.assertIn('hasComponents ? 7 : 6', self.geom)

if __name__ == '__main__': unittest.main()
