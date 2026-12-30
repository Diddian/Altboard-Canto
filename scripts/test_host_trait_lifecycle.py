"""Host-independent trait refresh/privacy ownership; native proxy handoff remains a device gate."""
from pathlib import Path
import sys,unittest
ROOT=Path(__file__).resolve().parents[1]
def checks(root):
    read=lambda p:(root/p).read_text()
    c=read('SayboardKeyboard/KeyboardViewController.swift')
    h=read('Shared/KeyboardHostInputTraits.swift')
    p=read('Shared/KeyboardInteractionPolicy.swift')
    l=read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
    section=lambda s,a,b:s.partition(a)[2].partition(b)[0]
    selection=section(c,'override func selectionDidChange','override func textWillChange')
    appeared=section(c,'override func viewDidAppear','override func viewDidDisappear')
    did=section(c,'override func textDidChange','private func refreshHostDocumentContext')
    rec=section(c,'private func refreshHostDocumentContext','override func viewDidAppear')
    refresh=section(c,'private func refreshHostInputTraits(','private func syncInputModeSwitchKey')
    context=section(c,'documentContextBeforeInput: { [weak self] in','insertSpace:')
    anchor=section(c,'private func currentExplicitLatinAnchor','private func makeKeyboardProxy')
    update=section(l,'private func updateCandidates()','private func updateCandidatesAfterCursorMovement')
    diag=section(p,'static func capture(cachedAllowed','var hiddenLines')
    return {
     'after selection and mounted appearance sample actual same lifecycle owner': 'self.refreshHostDocumentContext()' in selection and 'self.refreshHostDocumentContext()' in appeared and 'self.refreshHostDocumentContext()' in did,
     'identity reconcile same owner epoch and selection drives context refresh':all(x in rec for x in ('availableDocumentIdentifier()','self.keyboardState.documentEpoch = UUID()','self.lastTouchDocumentID = currentDocument','self.refreshHostInputTraits(publishContextRevision: false,','self.keyboardState.textContextRevision &+= 1')),
     'conservative unknown cannot de-restrict prior host access':all(x in p for x in ('struct HostSuggestionAccess','func canAdopt','verifiedNonSecure','expandsAccess')) and 'previous.suggestionAccess.canAdopt' in refresh,
     'actual live snapshot sampled before adopting and no fallback context under access mismatch':all(x in refresh for x in ('snapshotHostInputTraits','previous.suggestionAccess == traits.suggestionAccess','previous.suggestionAccess.canProbeContext')) and refresh.index('previous.suggestionAccess.canAdopt')<refresh.index('documentContextBeforeInput'),
     'only permission changes invalidate pending candidate epoch':all(x in refresh for x in ('previous.suggestionAccess != traits.suggestionAccess','self.keyboardState.documentEpoch = UUID()','KeyboardTouchLearning.shared.invalidate()','publishContextRevision')),
     'generic mismatch diagnostic never reads context and unknown remains redacted':all(x in diag for x in ('guard cachedAllowed','liveAllowed && verifiedNonSecure','return .restrictedCachedMismatch','guard verifiedNonSecure')) and diag.index('return .restrictedCachedMismatch')<diag.index('let (before, after, selection) = read()'),
     'live and cached compatible before suggestion context/explicit anchor reads': 'suggestionContextAllowed' in context and 'suggestionContextAllowed' in anchor and anchor.index('suggestionContextAllowed')<anchor.index('document.documentContextBeforeInput'),
     'candidate lookup avoids restricted work and captures epoch before deferred work': 'guard self.keyboardState.hostInputTraits.suggestionAccess.canProbeContext' in update and 'let lookupEpoch = self.keyboardState.documentEpoch' in update and update.index('let lookupEpoch = self.keyboardState.documentEpoch')<update.index('Task { @MainActor in') and update.count('self.keyboardState.documentEpoch == lookupEpoch')>=6,
     'all prior protected hint and no learning policy retained':all(x in h for x in ('case .protected, .oneTimeCode: return false','self.fieldHint == .username','self.autocorrectionType == .no || !self.allowsManualTextSuggestions')) and 'case .protected, .oneTimeCode: return false' in p
    }
class HostTraitLifecycleTests(unittest.TestCase):
    def test_exact_source_ownership(self):
        for name, result in checks(ROOT).items():
            with self.subTest(name=name):
                self.assertTrue(result)

if __name__=='__main__':
    root=Path(sys.argv[1]) if len(sys.argv)>1 else ROOT
    result=checks(root)
    for n,ok in result.items():print(('PASS ' if ok else 'FAIL ')+n)
    print(f'{sum(result.values())}/{len(result)} actual source ownership checks')
    sys.exit(not all(result.values()))
