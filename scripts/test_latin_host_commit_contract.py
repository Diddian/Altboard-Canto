"""Exact source ownership gate; full Swift predicate matrix is separately executable on Mac."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]

def source_checks(root):
    read=lambda f:(root/f).read_text()
    h=read("Shared/KeyboardHostInputTraits.swift")
    p=read("Shared/KeyboardInteractionPolicy.swift")
    w=read("Shared/LatinWordSuggestionPolicy.swift")
    c=read("SayboardKeyboard/KeyboardViewController.swift")
    l=read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
    t=read("SayboardKeyboard/Views/CantoneseSpellingInteraction.swift")
    section=lambda s,a,b:s.partition(a)[2].partition(b)[0]
    policy=section(p,"static func allowsExplicitLatinSuggestion","static let defaultHoldMilliseconds")
    host=section(c,"replaceExplicitLatinWord:","hongKongShorthand:")
    capture=section(c,"private func currentExplicitLatinAnchor","private func makeKeyboardProxy")
    checks={
     "typed ordinary default/Send exception, weak username Send-only":all(x in h for x in ["allowsExplicitLatinTextSuggestions","self.returnKeyType == .send","self.keyboardType == .default || self.keyboardType == .asciiCapable","self.contentType == nil || self.contentType == UITextContentType.username.rawValue"]) and all(x in policy for x in ["case .username:", "return sendsMessage && ordinaryComposerKeyboard && ordinaryComposerContent", "manualAllowed || ((sendsMessage || defaultReturn)"]) and "defaultReturn: self.returnKeyType == .default" in h,
     "password and OTP remain denied": "case .protected, .oneTimeCode: return false" in policy and all(x in capture for x in ["document.isSecureTextEntry != true","contentType != .password","contentType != .newPassword","contentType != .oneTimeCode"]),
     "same old automatic and Canto gate": "self.autocorrectionType == .no || !self.allowsManualTextSuggestions" in h and "self.keyboardState.hostInputTraits.allowsManualTextSuggestions" in section(c,"private func currentShapeLiteralCaret","private func currentExplicitLatinAnchor"),
     "actual before/after/selection snapshot required":all(x in capture for x in ["let before = document.documentContextBeforeInput","let after = document.documentContextAfterInput","selection: document.selectedText","LatinWordSuggestionPolicy.canReplaceExplicitWord","document: KeyboardDocumentIdentifier.read(from: document)"]),
     "actual controller rechecks current host at commit":all(x in host for x in ["self.refreshHostInputTraits()","allowsExplicitLatinTextSuggestions","self.keyboardState.documentEpoch == expected.epoch","expected.matches(current)"]) and host.index("expected.matches(current)")<host.index("applyTrailingTextReplacement"),
     "changing context only compatible complete token windows":all(x in w for x in ["struct ExplicitAnchor","document == current.document","epoch == current.epoch","shorter.count > typed.count","longer.hasSuffix(shorter)","guard document != nil","after.hasPrefix(right) || right.hasPrefix(after)"]),
     "visible compact and expanded choices render independently but require captured safe anchor to commit":all(x in l for x in ["let explicitAnchor = self.proxy.explicitLatinAnchor(presentedLiteral)","if let visibleCase {","guard let explicitAnchor else { self.updateCandidates(); return }","(self.usesShapeMode || self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions)","ForEach(self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions ? self.expandedLatinSuggestions : [])","anchor: explicitAnchor",".disabled(explicitAnchor == nil)",".disabled(!self.usesShapeMode && explicitAnchor == nil)"]) and "ForEach(explicitAnchor == nil ? []" not in l,
     "touch start owns original identity and callback":all(x in t for x in ["touchIdentity = identity","tapReceiveAtStart = receive","(touchIdentity ?? identity)?.matchesTouch(next)","tapReceiveAtStart ?? receive","anchor.matches(nextAnchor)","!recognizer.accepts(identity, mode: mode)"]),
     "no new learning on weak credential hint": "if let learnedSuggestion, mayLearn, self.keyboardState.hostInputTraits.allowsManualTextSuggestions" in l and "guard self.keyboardState.hostInputTraits.allowsManualTextSuggestions, self.isLatinGrid" in l,
     "normal continuation and learned swipe still require existing owner": all(x in l for x in ["self.matchesContinuationCaret(owner)", "self.hasOwnedSwipeContext(owner)", "self.keyboardState.hostInputTraits.allowsManualTextSuggestions && !self.swipeAlternatives.isEmpty", "self.keyboardState.hostInputTraits.allowsManualTextSuggestions && !self.nextLatinWords.isEmpty"]),
     "protected route no replacement fallback": "let current = self.currentExplicitLatinAnchor(typed, in: document)" in host and "document.insertText" not in host and "FeatureDiagnostics.record(.wordSuggestions, .blocked)" in host and "FeatureDiagnostics.record(.wordSuggestions, .rejected)" in host,
    }
    return checks

class LatinHostCommitContract(unittest.TestCase):
    def test_exact_source_ownership(self):
        for name, ok in source_checks(ROOT).items():
            with self.subTest(contract=name):
                self.assertTrue(ok, name)

if __name__ == "__main__":
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT
    checks = source_checks(root)
    for name, ok in checks.items():
        print(("PASS " if ok else "FAIL ") + name)
    print(f"{sum(checks.values())}/{len(checks)} exact source ownership contracts")
    sys.exit(not all(checks.values()))
