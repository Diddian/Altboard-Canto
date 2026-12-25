from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]
class LearnedSwipeTests(unittest.TestCase):
    def test_existing_learning_owner_reaches_geometry_before_any_cap(self):
        s = (ROOT / 'SayboardKeyboard/LatinWordSuggestions.swift').read_text()
        d = (ROOT / 'SayboardKeyboard/LatinSwipeDecoder.swift').read_text()
        self.assertIn('let learned = self.learnedSwipeCounts(preferred: languages)', s)
        self.assertIn('D.learnedWords(for: path, arrangement: arrangement, fullWidth: width,', s)
        self.assertIn('counts: learned, allows: hidden.allows', s)
        self.assertNotIn('.prefix(120).map(\\.key) where bonuses[word] == nil', s)
        self.assertIn('selectionCount: learned[key] ?? 0', s)
        self.assertIn('startDistance <= 88, endDistance <= 88', d)
        self.assertIn('if $0.1 != $1.1 { return $0.1 > $1.1 }', d)
        self.assertIn('let normalized = normalizedSpelling(raw)', d)
    def test_learning_language_and_hidden_owner_stays_shared(self):
        s = (ROOT / 'SayboardKeyboard/LatinWordSuggestions.swift').read_text()
        self.assertIn('permitted.contains(pieces[0])', s)
        self.assertIn('Learning.latinCounts(defaults: defaults)', s)
        self.assertIn('Learning.HiddenWords(defaults: defaults)', s)
        self.assertIn('guard !hidden.words.contains(key) else { return }', s)
        self.assertIn('words[key] = max(words[key] ?? 0, count)', s)
    def test_unicode_projection_never_replaces_output(self):
        d = (ROOT / 'SayboardKeyboard/LatinSwipeDecoder.swift').read_text()
        self.assertIn('folding(options: [.diacriticInsensitive]', d)
        self.assertIn('folded.allSatisfy', d)
        self.assertIn('word: raw, rough:', d)
        self.assertIn('"I" + candidate.word.dropFirst() : candidate.word', d)
if __name__ == '__main__': unittest.main()
