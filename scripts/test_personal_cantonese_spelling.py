import importlib.util
import os
import subprocess
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

def source(path):
    baseline = os.environ.get("ALTCANTO_PERSONAL_BASE")
    if baseline:
        return subprocess.check_output(["git", "show", f"{baseline}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class PersonalCantoneseSpellingTests(unittest.TestCase):
    def test_explicit_alias_rank_never_auto_commits(self):
        d = source('SayboardKeyboard/JyutpingDictionary.swift')
        layout = source('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
        self.assertIn('self.personalSpellings().matches(rawInput)', d)
        self.assertIn('candidate.requiresSelection = true', d)
        self.assertLess(d.index('ordered.insert(contentsOf: choices'), d.index('HiddenWords(defaults: self.defaults).filter(&ordered)'))
        self.assertIn('!first.requiresSelection', layout)
        self.assertIn('self.choose(first, explicitSelection: false)', layout)

    def test_reverse_lookup_and_all_cantonese_candidate_surfaces(self):
        d = source('SayboardKeyboard/JyutpingDictionary.swift')
        layout = source('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
        self.assertIn('WHERE word=? ORDER BY priority LIMIT ?', d)
        self.assertEqual(layout.count('.modifier(self.spellingHold(for:'), 2)
        self.assertEqual(layout.count('.modifier(self.shapeSpellingHold(for:'), 2)
        self.assertIn('self.presentHeldSpelling(word, canonical: nil, typed: nil, owner: owner', layout)
        self.assertIn('held.caret == self.proxy.shapeLiteralCaret()', layout)
        self.assertIn('hostInputTraits.allowsManualTextSuggestions', layout)

    def test_owner_confirm_edit_cancel_export_and_reset(self):
        layout=source('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
        pad=source('SayboardKeyboard/Views/CantoneseSpellingInteraction.swift')
        store=source('Sayboard/Services/LocalUserDataStore.swift')
        settings=source('Sayboard/Views/LearningDataSettingsView.swift')
        self.assertIn('CantonesePersonalSpelling.save(entry',layout)
        self.assertIn('self.onSave(self.spelling)',pad)
        self.assertNotIn('proxy.',pad)
        self.assertIn('self.dismissHeldSpelling()', layout)
        self.assertIn('CantonesePersonalSpelling.save(updated, replacing: alias', settings)
        self.assertIn('CantonesePersonalSpelling.remove(alias',settings)
        self.assertIn('CantonesePersonalSpelling.clearObserved',store)
        self.assertIn('removeObject(forKey: CantonesePersonalSpelling.storageKey)',store)
        self.assertIn('personalSpellings: spellingExport',store)

    def test_dictionary_reference_spelling_not_invented(self):
        spec=importlib.util.spec_from_file_location('builder', ROOT/'scripts/build-jyutping-lexicon.py')
        builder=importlib.util.module_from_spec(spec);spec.loader.exec_module(builder)
        # Reviewed phrase source; pinned upstream independently verifies both characters.
        rows=dict(line.split('\t')[:2] for line in source('scripts/cantonese-phrases.tsv').splitlines() if '\t' in line)
        self.assertEqual(rows['即'],'zik1')
        self.assertEqual(rows['即刻'],'zik1 hak1')
        self.assertEqual(builder.yale_syllable('zik1'),'jik')
        self.assertEqual(builder.sidney_lau_syllable('hak1'),'hak')
        self.assertNotIn('jit',builder.tone_free_syllable_spellings('zik1'))
        self.assertNotIn('haak',builder.tone_free_syllable_spellings('hak1'))

if __name__ == '__main__': unittest.main()
