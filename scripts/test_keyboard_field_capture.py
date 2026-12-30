"""Static source wiring gates; native host/UI behavior needs physical iOS."""
from pathlib import Path
import unittest
import os
ROOT = Path(os.environ.get("FIELD_CAPTURE_SOURCE_ROOT", Path(__file__).resolve().parents[1]))
def read(p): return (ROOT / p).read_text()
class FieldCapture(unittest.TestCase):
    def test_controller_manual_session_and_stop(self):
        owner = read('SayboardKeyboard/KeyboardViewController.swift')
        start = owner.split('private func toggleFieldCapture()', 1)[1].split('private func captureFieldEvent', 1)[0]
        self.assertIn('if self.fieldCapture != nil', start)
        self.assertIn('SharedKey.keyboardFieldCapture) == true', start)
        self.assertIn('self.captureFieldSnapshot() != nil', start)
        self.assertIn('self.fieldCaptureTimeout = Task', start)
        self.assertIn('self.finishFieldCapture(.hidden)', owner)
    def test_live_privacy_gate_precedes_context_access(self):
        owner = read('SayboardKeyboard/KeyboardViewController.swift')
        snapshot = owner.split('private func captureFieldSnapshot()', 1)[1].split('private func toggleFieldCapture()', 1)[0]
        self.assertLess(snapshot.index('guard let gate = FieldCaptureSession.ContextGate.resolve'), snapshot.index('document.documentContextBeforeInput'))
        self.assertIn('verifiedNonSecure: live.secure == false', snapshot)
        self.assertIn('cachedMatches: cached == traits.suggestionAccess', snapshot)
        self.assertIn('cachedCanProbe: cached.canProbeContext', snapshot)
        self.assertLess(snapshot.index('if gate == .available'), snapshot.index('document.documentContextBeforeInput'))
        guard = owner.split('private func captureTraitsEligible', 1)[1].split('private func captureFieldSnapshot', 1)[0]
        self.assertIn('!traits.isSecureTextEntry', guard)
        self.assertIn('traits.contentType == nil || traits.contentType == UITextContentType.username.rawValue', guard)
        self.assertIn('!traits.showsAutoFillBar', guard)
        self.assertNotIn('documentIdentifier:', snapshot)
        self.assertNotIn('hostBundle', snapshot)
    def test_context_metadata_no_strings_or_identity(self):
        model=read('Shared/FieldCaptureSession.swift')
        self.assertIn('case unavailable, empty, nonempty', model)
        self.assertIn('let before: Context', model)
        self.assertIn('let selection: Context', model)
        self.assertNotIn('let text:', model)
        self.assertNotIn('URLSession', model)
        self.assertNotIn('let documentID:', model)
        self.assertIn('.completeFileProtection', model)
    def test_native_entry_points_and_stop_guard(self):
        owner=read('SayboardKeyboard/KeyboardViewController.swift')
        for event in ('insertRequested','insertReturned','deleteRequested','deleteReturned','selectionChanged','hostChanged'):
            self.assertIn('captureFieldEvent(.' + event, owner)
        for event in ('phoneticLookup','shapeLookup','latinLookup','candidateRejected','candidateSelected'):
            self.assertIn('recordFieldCapture(.' + event, read('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift'))
        self.assertIn('self.fieldCaptureEpoch == self.keyboardState.documentEpoch',owner)
        self.assertIn('self.fieldCaptureDocumentID == KeyboardDocumentIdentifier.read',owner)
    def test_ui_opt_in_preview_share_delete(self):
        settings=read('Sayboard/Views/DiagnosticsView.swift')
        chrome=read('SayboardKeyboard/Views/Layouts/KeyboardChrome.swift')
        self.assertIn('private var keyboardFieldCapture = false',settings)
        self.assertIn('var fieldCaptureEnabled = false',read('SayboardKeyboard/KeyboardState.swift'))
        for layout in ('AlphabeticKeyboardLayout','ExtendedKeyboardLayout','StandardKeyboardLayout'):
            self.assertIn('self.keyboardState.showsFieldCaptureControl',read('SayboardKeyboard/Views/Layouts/' + layout + '.swift'))
        self.assertIn('self.proxy.endFieldCapture()',chrome)
        for control in ('Preview recorded JSON', 'Share Field Recording JSON','Delete Field Recording'):
            self.assertIn(control,settings)
        self.assertIn('FieldCaptureSession.delete(from: directory)',settings)
        self.assertIn('FieldCaptureSession.encoded(report).write',settings)
    def test_upper_left_and_review_route(self):
        for layout, entry in [('AlphabeticKeyboardLayout','private var toolbar'), ('ExtendedKeyboardLayout','private var chromeRow'), ('StandardKeyboardLayout','private func sideButtons')]:
            segment = read('SayboardKeyboard/Views/Layouts/' + layout + '.swift').split(entry, 1)[1]
            self.assertLess(segment.index('KeyboardFieldCaptureButton'), segment.index('NativeInputModeSwitchKey') if layout != 'ExtendedKeyboardLayout' else segment.index('KeyboardAutoFillBar'))
        owner = read('SayboardKeyboard/KeyboardViewController.swift')
        self.assertIn('if let url = DeepLink.fieldDiagnosticsURL { self.openURL(url) }', owner)
        route = read('Sayboard/Views/MainTabView.swift')
        self.assertEqual(route.count('case .fieldDiagnostics: DiagnosticsView(openFieldCapture: true)'), 2)
        self.assertIn('self.settingsPath.append(SettingsRoute.fieldDiagnostics)', route)
        self.assertIn('if self.openFieldCapture { self.fieldCaptureSection }', read('Sayboard/Views/DiagnosticsView.swift'))
    def test_no_network_and_dev_only(self):
        for f in ('Shared/FieldCaptureSession.swift','SayboardKeyboard/Views/Layouts/KeyboardChrome.swift','Sayboard/Views/DiagnosticsView.swift'):
            self.assertIn('#if !APPSTORE',read(f))
        for f in ('Shared/FieldCaptureSession.swift','SayboardKeyboard/KeyboardViewController.swift'):
            section = read(f).split('extension KeyboardViewController {\n  private func captureTraitsEligible',1)[-1]
            self.assertNotIn('URLSession',section)
if __name__ == '__main__': unittest.main()
