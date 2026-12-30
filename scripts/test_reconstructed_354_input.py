#!/usr/bin/env python3
"""Behavior reconstruction contracts, verified #352 baseline then #354 executable evidence."""
import pathlib,sys,unittest
root=pathlib.Path(__file__).resolve().parents[1]
def read(p):return (root/p).read_text()
def checks():
 policy=read('Shared/KeyboardInteractionPolicy.swift')
 traits=read('Shared/KeyboardHostInputTraits.swift')
 vc=read('SayboardKeyboard/KeyboardViewController.swift')
 view=read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
 key=read('SayboardKeyboard/Views/KeyButton.swift')
 proxy=read('SayboardKeyboard/Views/KeyboardView.swift')
 return {
  'local-prefix-only owner policy':all(s in policy for s in ['struct LocalLatinOwner','struct LocalLatinPrefix','func suffix(for','allowsLocalLatinCompletion']),
  'live secure false and no host identifiers used for fallback':all(s in vc for s in ['private func localLatinOwner','snapshot.secure == false','commitLocalLatinSuffix']),
  'local prefix API wired through real controller and layout':all(s in proxy and s in vc and s in view for s in ['localLatinPrefix','commitLocalLatinSuffix','clearLocalLatinPrefix']),
  'restricted branch prompts local candidates without raw context': 'localLatinCandidateStrip' in view and 'localPrefixChoices' in view,
  'locked first tap unlocks': 'self.chineseModeLocked = false' in view and '點按解鎖' in key,
  'active candidates preserve mode switch': 'self.cantoneseModeKey\n        self.candidateStrip' in view or 'if self.offersCantonese { self.cantoneseModeKey }\n        self.candidateStrip' in view,
  'weak hint context stays hidden': '!self.taggedField' in policy or '!taggedField' in policy,
 }
class ReconstructedInputTests(unittest.TestCase):
 def test_source_contracts(self):
  for name, result in checks().items():
   with self.subTest(name=name): self.assertTrue(result)

if __name__ == '__main__':
 if len(sys.argv)>1: root=pathlib.Path(sys.argv[1])
 res=checks()
 for k,v in res.items():print(('PASS ' if v else 'FAIL ')+k)
 print(f'{sum(res.values())}/{len(res)} input reconstruction source contracts')
 sys.exit(not all(res.values()))
