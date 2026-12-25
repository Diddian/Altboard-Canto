#!/usr/bin/env python3
from pathlib import Path
import sys
r=Path(sys.argv[1]); interaction=(r/'SayboardKeyboard/Views/CantoneseSpellingInteraction.swift').read_text(); layout=(r/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').read_text(); model=(r/'Shared/CantonesePersonalSpelling.swift').read_text(); tooltip=layout.partition('private func heldSpellingTooltip')[2].partition('private func suggestionCell')[0]
checks={
 'single absolute deadlines, no sequenced priority gesture': 'readingTime: TimeInterval = 0.5' in model and 'editTime: TimeInterval = 1.0' in model and '.sequenced(' not in interaction,
 'touch duration owner handles short, release, scroll, cancellation': all(x in interaction for x in ('touchesBegan','touchesMoved','touchesEnded','touchesCancelled','stopTimers','model.finish','model.move','recognizer.invalidate()')),
 'regular AX activation and named actions preserved': '.accessibilityAction(named: Text("Pronunciation"' in interaction and '.accessibilityAction(named: Text("Personal spelling"' in interaction and 'self.select()' in interaction and '.accessibilityHidden(true)' in interaction,
 'all five candidate paths share owner': layout.count('.modifier(self.spellingHold(for:')==2 and layout.count('.modifier(self.shapeSpellingHold(for:')==2 and '.init(word: word, code: "continuation"' in layout,
 'no host write in hold owner': 'proxy.' not in interaction and 'self.choose(candidate)' in layout and 'self.chooseShape(candidate)' in layout,
 'measured bounded candidate anchored nonblocking tooltip, no edit button': all(x in interaction for x in ('CantoneseSpellingTooltipLayout','sizeThatFits(.unspecified)','CantoneseSpellingTooltipPlacement.center')) and 'anchor: held.anchor' in layout and 'Button' not in tooltip and 'Spacer(' not in tooltip and '.allowsHitTesting(false)' in layout,
 'edit retains explicit Save only': 'CantonesePersonalSpelling.save(entry' in layout and 'self.onSave(self.spelling)' in interaction,
}
for k,v in checks.items():print(('PASS' if v else 'FAIL')+' '+k)
print(f'{sum(checks.values())}/{len(checks)}');raise SystemExit(not all(checks.values()))
