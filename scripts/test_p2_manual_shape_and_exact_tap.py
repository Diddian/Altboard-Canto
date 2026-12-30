"""Actual P2 source integration guard; no UIKit/device behavior claim."""
from pathlib import Path
import sys,unittest

def checks_for(root):
 l=(root/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text()
 c=(root/'SayboardKeyboard/KeyboardViewController.swift').read_text()
 p=(root/'SayboardKeyboard/Views/KeyboardView.swift').read_text()
 shape=l.split('private var usesShapeMode:',1)[1].split('private var shapeDisplay',1)[0]
 append=l.split('private func appendShapeCode(',1)[1].split('private func deleteShapeStroke',1)[0]
 phrase=l.split('private var currentLatinPhrase:',1)[1].split('private func chooseLatinPhrase',1)[0]
 emoji=l.split('private var committedTypingEmoji:',1)[1].split('private func typingEmojiCell',1)[0]
 active=l.split('let canOfferExactEmoji =',1)[1].split('let typedContext',1)[0]
 choose=l.split('private func chooseTypingEmoji(',1)[1].split('private func choose(',1)[0]
 manual=c.partition('replaceExplicitSuggestion:')[2].partition('explicitLatinAnchor:')[0]
 auto=c.partition('replaceTrailingLatinWord:')[2].partition('replaceExplicitSuggestion:')[0]
 return {
 'cached shape mode requires untagged manual context': 'allowsManualTextSuggestions' in shape and 'suggestionAccess.canProbeContext' in shape,
 'live caret verified before any shape buffer mutation': 'let caret = self.proxy.shapeLiteralCaret()' in append and 'caret' in append and append.index('self.proxy.shapeLiteralCaret()') < append.index('self.shapeBuffer +='),
 'denied or changed shape ownership inserts visible literal once': 'self.proxy.insertText(literal)' in append and 'ChineseStrokeKeys.keys.first' in append and 'self.clearShapeComposition()' in append,
 'exact canonical phrase not gated by automatic correction': 'disallowsAutoCorrection' not in phrase and 'allowsManualTextSuggestions' in phrase,
 'exact emoji visible independent of autocorrection': all('disallowsAutoCorrection' not in x and 'allowsManualTextSuggestions' in x for x in [emoji,active]),
 'explicit cell captures full caret and replaces only via explicit route': 'replaceExplicitSuggestion' in choose and 'owner' in choose and 'replaceTrailingLatinWord' not in choose and 'replaceExplicitSuggestion' in p,
 'controller revalidates exact live full caret then source/kind': all(x in manual for x in ['currentShapeLiteralCaret()', 'expected', 'EmojiCatalog.canReplaceTypingMatch','LatinPhraseSuggestionPolicy.canReplace','applyTrailingTextReplacement']),
 'auto correction owns only ordinary automatic words': 'canAutomaticallyReplace' in auto and 'disallowsAutoCorrection' in auto and 'EmojiCatalog.canReplaceTypingMatch' not in auto and 'LatinPhraseSuggestionPolicy.canReplace' not in auto
 }

class ManualShapeAndExactTapTests(unittest.TestCase):
 def test_source_integration_contracts(self):
  for key,value in checks_for(Path(__file__).resolve().parents[1]).items():
   with self.subTest(name=key): self.assertTrue(value)

if __name__ == "__main__":
 root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
 checks=checks_for(root)
 for key,value in checks.items():
  if not value: print("FAIL:",key)
 print(f"{sum(checks.values())}/{len(checks)} P2 source integration contracts")
 sys.exit(not all(checks.values()))
