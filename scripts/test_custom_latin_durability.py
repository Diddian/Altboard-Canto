"""Existing local-learning owner persists explicit custom words across aging."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
def read(p): return (ROOT/p).read_text()
class DurableCustomLatin(unittest.TestCase):
    def test_explicit_save_not_ordinary_learning_owns_pin(self):
        engine=read("SayboardKeyboard/LatinWordSuggestions.swift")
        explicit=engine.split("func rememberCustom(",1)[1].split("func swipeVocabulary",1)[0]
        learned=engine.split("func remember(_ suggestion:",1)[1].split("func rememberSwipeAlternative",1)[0]
        self.assertIn("Learning.saveCustomLatinWord(suggestion.id, defaults: defaults)",explicit)
        self.assertIn("self.canSuggest(cleaned)",explicit)
        self.assertNotIn("saveCustomLatinWord", learned)
        self.assertIn("Learning.learnedLatinCounts(defaults: defaults)",learned)
    def test_typed_swipe_settings_and_export_use_shared_read(self):
        engine=read("SayboardKeyboard/LatinWordSuggestions.swift")
        owner=read("Shared/ConfirmedChoiceLearning.swift")
        data=read("Sayboard/Services/LocalUserDataStore.swift")
        self.assertIn("counts = Learning.latinCounts(defaults: defaults)",engine)
        swipe=engine.split("func learnedSwipeCounts(",1)[1]
        self.assertIn("Learning.latinCounts(defaults: defaults)",swipe)
        self.assertIn("for id in customLatinWords(defaults: defaults)",owner)
        self.assertIn("var words = latinCounts(defaults: defaults)",owner)
        self.assertIn("latin: ConfirmedChoiceLearning.latinCounts(defaults: defaults)",data)
    def test_existing_forget_and_reset_remove_pins(self):
        owner=read("Shared/ConfirmedChoiceLearning.swift")
        data=read("Sayboard/Services/LocalUserDataStore.swift")
        forget=owner.split("static func forget(",1)[1].split("protocol RankedWord",1)[0]
        self.assertIn("custom.remove(word.id)",forget)
        self.assertIn("return latinCounts(defaults: defaults)[word.id] == nil",forget)
        self.assertIn("ConfirmedChoiceLearning.customLatinKey",data.split("static let learnedKeys",1)[1].split("static func resetLearning",1)[0])
if __name__=="__main__": unittest.main()
