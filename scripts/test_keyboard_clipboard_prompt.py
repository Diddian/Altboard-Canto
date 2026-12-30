"""Clipboard prompt/notice is a UI-only, explicit and protected keyboard route."""
from pathlib import Path
import os
import unittest
ROOT = Path(os.environ.get("ALTCANTO_SOURCE_ROOT", Path(__file__).resolve().parents[1]))
def read(path): return (ROOT/path).read_text()
class ClipboardPromptTests(unittest.TestCase):
    def test_shared_x_target_and_fixed_keyboard_overlay(self):
        prompt=read('SayboardKeyboard/Views/LLMErrorPrompt.swift')
        keyboard=read('SayboardKeyboard/Views/KeyboardView.swift')
        self.assertIn('struct KeyboardNoticeCloseButton',prompt)
        self.assertIn('Image(systemName: "xmark")',prompt)
        self.assertIn('.frame(minWidth: 44, minHeight: 44)',prompt)
        self.assertIn('.accessibilityLabel("Dismiss")',prompt)
        self.assertIn('.accessibilityIdentifier("keyboard-llm-prompt-close")',prompt)
        self.assertIn('.allowsHitTesting(visibleError == nil && !recovery)',keyboard)
        self.assertIn('.accessibilityHidden(visibleError != nil || recovery)',keyboard)
        self.assertIn('.overlay {',keyboard)
        self.assertIn('LLMErrorPrompt(',keyboard)
        self.assertNotIn('.font(.system(size: 40.kbScaled))',prompt)
        self.assertIn('ViewThatFits(in: .vertical)',prompt)
    def test_prompt_close_only_dismisses_ui_and_pending_choice(self):
        keyboard=read('SayboardKeyboard/Views/KeyboardView.swift')
        controller=read('SayboardKeyboard/KeyboardViewController.swift')
        self.assertIn('onDismiss: {',keyboard)
        self.assertIn('dismissPendingClipboardPrompt:',controller)
        dismiss=keyboard.split('onDismiss: {',1)[1].split('},',1)[0]
        self.assertIn('self.keyboardState.llmError = nil',dismiss)
        self.assertIn('self.proxy.dismissPendingClipboardPrompt()',dismiss)
        callback=controller.split('dismissPendingClipboardPrompt:',1)[1].split('},',1)[0]
        self.assertIn('pendingManualLLMAction = nil',callback)
        for forbidden in ('UIPasteboard','insertText','finishLLMInsertion','clearResult','isLLMProcessing = false'):
            self.assertNotIn(forbidden,dismiss+callback)
    def test_document_or_protected_field_switch_discards_only_ephemeral_view_state(self):
        keyboard=read('SayboardKeyboard/Views/KeyboardView.swift')
        for anchor in ('.onChange(of: self.keyboardState.documentEpoch)', '.onChange(of: self.keyboardState.hostInputTraits.supportsSystemAutoFill)'):
            self.assertIn(anchor,keyboard)
            action=keyboard.split(anchor,1)[1].split('    .onChange',1)[0]
            self.assertIn('self.proxy.dismissPendingClipboardPrompt()',action)
            self.assertIn('self.keyboardState.llmError = nil',action)
            self.assertIn('self.keyboardState.dismissFinalOutputPreview()',action)
            for forbidden in ('UIPasteboard','insertText','finishLLMInsertion','clearResult','isLLMProcessing = false'):
                self.assertNotIn(forbidden,action)

    def test_only_live_prompt_can_read_clipboard(self):
        source=read('SayboardKeyboard/KeyboardViewController+LLM.swift')
        route=source.split('func requestLLMClipboardProcessing()',1)[1].split('func checkForPendingLLMResult()',1)[0]
        read_index=route.index('UIPasteboard.general.string')
        for guard in ('case .selectText? = self.keyboardState.llmError','!self.keyboardState.isLLMProcessing','self.allowsCurrentClipboardPresentation()','self.keyboardState.hasFullAccess'):
            self.assertIn(guard,route)
            self.assertLess(route.index(guard),read_index)
        self.assertIn('func allowsCurrentClipboardPresentation()',source)
        live=source.split('func allowsCurrentClipboardPresentation()',1)[1].split('func requestLLMClipboardProcessing()',1)[0]
        for guard in ('!self.keyboardState.hostInputTraits.supportsSystemAutoFill','document.isSecureTextEntry != true','content != .password','content != .newPassword','content != .oneTimeCode','content != .username'):
            self.assertIn(guard,live)
        for forbidden in ('UIPasteboard','documentContextBeforeInput','documentContextAfterInput','selectedText','insertText'):
            self.assertNotIn(forbidden,live)
        keyboard=read('SayboardKeyboard/Views/KeyboardView.swift')
        self.assertEqual(keyboard.count('self.proxy.allowsClipboardPresentation()'),2)
        self.assertIn('let visibleError = self.visibleLLMError',keyboard)
        self.assertIn('let visiblePreview = self.visibleOutputPreview(overlaidError: visibleError)',keyboard)
        self.assertLess(keyboard.index('guard let error = self.keyboardState.llmError'),keyboard.index('self.proxy.allowsClipboardPresentation()'))
        output=keyboard.split('private func visibleOutputPreview',1)[1].split('var body:',1)[0]
        self.assertLess(output.index('guard let preview = self.keyboardState.outputPreview'),output.index('self.proxy.allowsClipboardPresentation()'))
        self.assertIn('directText: copied, clipboardOnly: true',route)
    def test_clipboard_notice_has_separate_dismissal_and_no_duplicate_mic_label(self):
        state=read('SayboardKeyboard/KeyboardState.swift')
        keyboard=read('SayboardKeyboard/Views/KeyboardView.swift')
        prompt=read('SayboardKeyboard/Views/LLMErrorPrompt.swift')
        owner=read('SayboardKeyboard/KeyboardViewController+LLM.swift')
        self.assertIn('func dismissFinalOutputPreview()',state)
        self.assertIn('private(set) var outputPreview:',state)
        self.assertIn('enum Kind: Equatable { case inserted, clipboard, notice }',state)
        self.assertIn('self.outputPreview = .init(text: String(trimmed.prefix(100)), kind: kind)',state)
        self.assertIn('self.finalPreviewGeneration = UUID()',state.split('func dismissFinalOutputPreview()',1)[1].split('func clearFinalOutputPreview()',1)[0])
        self.assertIn('KeyboardOutputNotice(',keyboard)
        self.assertNotIn('finalOutputPreview',read('SayboardKeyboard/Views/Layouts/KeyboardChrome.swift'))
        self.assertNotIn('finalOutputPreview',read('SayboardKeyboard/Views/Layouts/MicAnimatedButton.swift'))
        self.assertIn('self.keyboardState.dismissFinalOutputPreview()',keyboard)
        self.assertIn('!self.keyboardState.hostInputTraits.supportsSystemAutoFill',keyboard)
        self.assertIn('.accessibilityIdentifier("keyboard-output-notice-close")',prompt)
        self.assertIn('showFinalOutputPreview(result, kind: .inserted)',owner)
        self.assertNotIn('showFinalOutputPreview(delivery.text, kind: .inserted)',read('SayboardKeyboard/KeyboardViewController.swift'))
        self.assertNotIn('showFinalOutputPreview(text, kind: .inserted)',read('SayboardKeyboard/KeyboardViewController.swift'))
        for message in ('Saved AI result copied. Paste where intended.','Saved dictation copied. Paste where intended.','Rewrite copied. Paste to replace.','Copy failed. AI result remains saved.','Result copied. Cleanup pending; retry later.','Copy failed. Original dictation remains saved.'):
            self.assertIn(f'showFinalOutputPreview("{message}", kind: .clipboard)',owner)
    def test_clipboard_result_path_does_not_paste_into_host(self):
        source=read('SayboardKeyboard/KeyboardViewController+LLM.swift')
        branch=source.split('if self.llmClipboardOnly {',1)[1].split('if let originalSelection',1)[0]
        self.assertIn('UIPasteboard.general.string = result',branch)
        self.assertIn('finishLLMInsertion(acknowledgeSource: true)',branch)
        self.assertNotIn('textDocumentProxy.insertText',branch)
        self.assertNotIn('UIPasteboard.general.string = nil',source)
if __name__ == '__main__': unittest.main()
