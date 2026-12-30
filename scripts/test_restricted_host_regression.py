"""Read/mutation gates at actual #357 controller callsites; device verification separate."""
from pathlib import Path
import unittest,os
ROOT=Path(os.environ.get('HOST_SAFETY_SOURCE_ROOT',Path(__file__).resolve().parents[1]))
def read(f):return (ROOT/f).read_text()
def section(s,a,b):return s.split(a,1)[1].split(b,1)[0]
class RestrictedHostRegression(unittest.TestCase):
 def test_ai_manual_requires_live_eligibility_before_selection(self):
  source=read('SayboardKeyboard/KeyboardViewController+LLM.swift')
  route=section(source,'func requestLLMProcessing(','private func recoverableDictationForManualCopy')
  self.assertLess(route.index('guard self.allowsCurrentAIHostContext()'),route.index('self.textDocumentProxy.selectedText'))
  gate=section(route,'guard self.allowsCurrentAIHostContext()','guard let selected')
  self.assertIn('self.allowsCurrentClipboardPresentation()',gate)
  self.assertIn('self.pendingManualLLMAction = (action, customPromptId)',gate)
  self.assertNotIn('UIPasteboard',gate)
  self.assertIn('if !clipboardOnly, self.allowsCurrentAIHostContext()',route)
 def test_ai_result_history_revalidate_live_gate_before_raw_reads(self):
  source=read('SayboardKeyboard/KeyboardViewController+LLM.swift')
  for a,b,raw in [('private func currentLLMFieldMatches()','private func insertPendingAutoActionFallback','proxy.documentContextBeforeInput'),('if let originalSelection = self.llmSelectedText','guard self.currentLLMFieldMatches()','textDocumentProxy.selectedText'),('private func navigateLLMHistory','extension KeyboardViewController','self.textDocumentProxy.selectedText')]:
   path=section(source,a,b)
   self.assertLess(path.index('self.allowsCurrentAIHostContext()'),path.index(raw))
   self.assertIn('self.keyboardState.documentEpoch',path)
  gate=section(read('SayboardKeyboard/KeyboardViewController.swift'),'func allowsCurrentAIHostContext()','private func suggestionContextAllowed')
  self.assertIn('self.suggestionContextAllowed(in: self.textDocumentProxy)',gate)
  self.assertIn('self.viewIfLoaded?.window != nil',gate)
 def test_no_candidate_lookup_when_live_access_denied(self):
  layout=read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
  update=section(layout,'private func updateCandidates()','private func ')
  self.assertLess(update.index('self.proxy.allowsLiveSuggestionContext(false)'),update.index('ChineseShapeDictionary.shared.candidates'))
  self.assertIn('self.proxy.allowsLiveSuggestionContext(true)',update)
  self.assertIn('self.refreshLocalLatinCandidates()',update)
  background=section(update,'await BackgroundCantoneseLookup.shared.lookup','let ranked = result.ranked')
  self.assertIn('self.proxy.allowsLiveSuggestionContext(true)',background)
  self.assertIn('owner == self.proxy.shapeLiteralCaret()',background)
  self.assertIn('self.keyboardState.documentEpoch == lookupEpoch',background)
 def test_legacy_candidate_uses_single_verified_caret_mutation(self):
  layout=read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
  path=section(layout,'private func choose(_ candidate: JyutpingCandidate','private func toggleChineseModeLock')
  self.assertIn('let owner = self.proxy.shapeLiteralCaret()',path)
  self.assertIn('self.proxy.replaceExplicitSuggestion(String(before.suffix(count)), candidate.text, owner, kind)',path)
  self.assertIn('.cantoneseComposition',path)
  self.assertNotIn('self.proxy.deleteBackward()',path)
  self.assertNotIn('self.proxy.insertText(candidate.text)',path)
  space=section(layout,'private func handleSpace()','private func ')
  self.assertIn('if self.choose(first, explicitSelection: false) { return }',space)
 def test_live_context_gate_stays_fail_closed(self):
  c=read('SayboardKeyboard/KeyboardViewController.swift')
  gate=section(c,'private func suggestionContextAllowed','private func refreshHostInputTraits(')
  self.assertIn('live.secure == false',gate)
  self.assertIn('cached == live.traits.suggestionAccess',gate)
  self.assertIn('cached.canProbeContext',gate)
  self.assertIn('return !requireManual || cached.manual',gate)
 def test_debug_denial_exports_only_empty_reason_report(self):
  model=read('Shared/FieldCaptureSession.swift')
  proof=section(model,'static func deniedStartReport','static func encoded')
  self.assertIn('verificationUnknown, untaggedOrdinary',proof)
  self.assertIn('reason: .verificationUnavailable, events: []',proof)
  controller=section(read('SayboardKeyboard/KeyboardViewController.swift'),'private func toggleFieldCapture()','private func captureFieldEvent')
  self.assertIn('verificationUnknown: live.secure == nil',controller)
  self.assertIn('untaggedOrdinary: live.traits.contentType == nil',controller)
  self.assertNotIn('documentContextBeforeInput',controller)
 def test_context_hidden_composition_not_tracked_or_space_queried(self):
  layout=read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift')
  character=section(layout,'private func handleCharacter','private func didInsertLiteral')
  self.assertIn('self.proxy.allowsLiveSuggestionContext(true) && (tracksLetter || tracksTone)',character)
  space=section(layout,'private func handleSpace()','private func ')
  self.assertLess(space.index('self.proxy.allowsLiveSuggestionContext(true)'),space.index('JyutpingDictionary.shared.hasExactEntry'))
if __name__=='__main__':unittest.main()
