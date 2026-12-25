from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
class PersonalPhraseIndexTests(unittest.TestCase):
 def test_alias_phrase_uses_index_and_selection_only(self):
  model=(ROOT/'Shared/CantonesePersonalSpelling.swift').read_text();dictionary=(ROOT/'SayboardKeyboard/JyutpingDictionary.swift').read_text();self.assertIn('private let byCode: [String: [Entry]]',model);self.assertNotIn('private let byText:',model);self.assertIn('private static let rewriteLimit = 12',model);self.assertIn('compatible(spelling, with: $0)',model);self.assertIn('self.personalPhraseIndex.validates(input, text: candidate.text, canonical: candidate.romanization)',dictionary);self.assertIn('candidate.requiresSelection = true',dictionary);self.assertIn('self.personalPhraseCache = nil',dictionary);self.assertIn('ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults).filter(&ordered)',dictionary)
 def test_tooltip_has_no_below_thumb_fallback(self):
  model=(ROOT/'Shared/CantonesePersonalSpelling.swift').read_text();view=(ROOT/'SayboardKeyboard/Views/CantoneseSpellingInteraction.swift').read_text();self.assertIn('let sideX = right >= left',model);self.assertIn('let sideWidth = max(left, right)',view);self.assertNotIn('let below = anchor.maxY',model)
if __name__=='__main__':unittest.main()
