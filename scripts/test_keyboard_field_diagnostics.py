"""Opt-in spacebar debug is local, redacted, nonintercepting, and read-only."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[1]
def read(p): return (ROOT/p).read_text()
class FieldDiagnostics(unittest.TestCase):
    def test_explicit_debug_opt_in_off_default(self):
        settings=read("Sayboard/Views/DiagnosticsView.swift")
        chrome=read("SayboardKeyboard/Views/Layouts/KeyboardChrome.swift")
        layout=read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        for source in (settings,chrome,layout):
            self.assertIn("SharedKey.keyboardFieldDiagnostics",source)
            self.assertIn("private var fieldDiagnosticsEnabled = false" if source != settings else "private var keyboardFieldDiagnostics = false",source)
        self.assertIn('Toggle("Keyboard field diagnostic strip"',settings)
        self.assertIn("guard self.fieldDiagnosticsEnabled",layout)
        self.assertIn("guard self.fieldDiagnosticsEnabled",chrome)
        self.assertIn("return [traits, kind,",chrome)
        self.assertIn("if let hidden = context.hiddenLines { return hidden }", chrome)
    def test_protected_field_redaction_and_live_check_before_context(self):
        host=read("Shared/KeyboardHostInputTraits.swift")
        self.assertIn("case .protected, .oneTimeCode: return false",host)
        self.assertIn("case .username: return self.allowsExplicitLatinTextSuggestions && !self.showsAutoFillBar",host)
        owner=read("SayboardKeyboard/KeyboardViewController.swift")
        self.assertIn("proxy.fieldDiagnosticContext =",owner)
        closure=owner.split("proxy.fieldDiagnosticContext =",1)[1].split("#endif",1)[0]
        self.assertLess(closure.index("let liveAllowed = live.fieldDiagnosticsAllowed"),closure.index("document.documentContextBeforeInput"))
        self.assertIn("cachedAllowed: cached.fieldDiagnosticsAllowed", closure)
        self.assertIn("liveAllowed: liveAllowed", closure)
        self.assertIn("verifiedNonSecure: secure == false", closure)
        policy=read("Shared/KeyboardInteractionPolicy.swift").split("enum KeyboardFieldDiagnosticContext",1)[1]
        self.assertLess(policy.index("guard cachedAllowed"),policy.index("let (before, after, selection) = read()"))
        self.assertLess(policy.index("guard liveAllowed"),policy.index("let (before, after, selection) = read()"))
        self.assertIn("cachedHint && liveHint && verifiedNonSecure",policy)
        self.assertIn("liveHint && verifiedNonSecure",policy)
        self.assertIn("self.fieldHint == .username && !self.isSecureTextEntry",host)
        self.assertNotIn("FeatureDiagnostics.record",closure)
        self.assertIn("content != .password",closure)
        self.assertIn("content != .newPassword",closure)
        self.assertIn("content != .oneTimeCode",closure)
        self.assertIn("document.documentContextBeforeInput != nil",closure)
        self.assertIn("document.documentContextAfterInput != nil",closure)
        self.assertIn("document.selectedText?.isEmpty == false",closure)
    def test_restricted_cache_reason_distinguishes_live_and_verification(self):
        capture=read("Shared/KeyboardInteractionPolicy.swift").split("static func capture(cachedAllowed",1)[1].split("var hiddenLines",1)[0]
        gate=capture.split("guard cachedAllowed else {",1)[1].split("guard liveAllowed else {",1)[0]
        self.assertIn("if liveAllowed && verifiedNonSecure { return .restrictedCachedMismatch }",gate)
        self.assertIn("if liveAllowed { return .restrictedVerificationUnavailable }",gate)
        self.assertIn("if !securityKnown { return .restrictedLiveUnverified }",gate)
        self.assertEqual(capture.count("if !securityKnown { return .restrictedLiveUnverified }"),2)
        owner=read("SayboardKeyboard/KeyboardViewController.swift")
        self.assertIn("verifiedNonSecure: secure == false, securityKnown: secure != nil",owner)
        self.assertIn("cachedHint && liveHint && verifiedNonSecure ? .restrictedHint : .restrictedLive",gate)
        self.assertNotIn("read()",gate)
        self.assertIn("guard verifiedNonSecure else { return .restrictedVerificationUnavailable }",capture)
        self.assertEqual(capture.count("= read()"),1)
    def test_live_optional_content_type_is_flattened_once(self):
        owner=read("SayboardKeyboard/KeyboardViewController.swift")
        closure=owner.split("proxy.fieldDiagnosticContext =",1)[1].split("#endif",1)[0]
        # UITextInputTraits exposes an optional property whose value is optional.
        # Flatten the protocol witness result before using rawValue or comparing
        # protected categories; nil remains the existing ordinary-field category.
        self.assertIn("let content: UITextContentType? = document.textContentType ?? nil", closure)
        self.assertEqual(closure.count("document.textContentType"), 1)
        self.assertIn("live.contentType = content?.rawValue", closure)
        for category in (".password", ".newPassword", ".oneTimeCode"):
            self.assertIn("content != " + category, closure)

    def test_restricted_results_have_only_generic_allowlisted_labels(self):
        policy=read("Shared/KeyboardInteractionPolicy.swift").split("enum KeyboardFieldDiagnosticContext",1)[1]
        labels=policy.split("var hiddenLines:",1)[1]
        expected=["Unavailable","Restricted · cached","Restricted · cached mismatch","Restricted · live","Restricted · hint","Restricted · verification unavailable","Restricted · live / unverified","Restricted · policy","Restricted · hint context hidden"]
        import re
        self.assertEqual(re.findall(r'return \["([^"]+)"\]',labels),expected)
        for path in ("SayboardKeyboard/Views/Layouts/KeyboardChrome.swift","SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift"):
            view=read(path)
            self.assertLess(view.index("if let hidden = context.hiddenLines { return hidden }"),view.index("let traits = self.keyboardState.hostInputTraits.fieldDiagnosticTraits"))

    def test_no_raw_text_or_host_identity_and_fixed_geometry(self):
        host=read("Shared/KeyboardHostInputTraits.swift")
        self.assertIn("var fieldDiagnosticTraits: String?",host)
        traits=host.split("var fieldDiagnosticTraits: String?",1)[1].split("#endif",1)[0]
        self.assertIn('default: category = "other"',traits)
        self.assertNotIn("\\(self.contentType",traits)
        self.assertNotIn("hostBundle",traits)
        layout=read("SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift")
        self.assertIn("private var fieldDiagnosticLines:",layout)
        lines=layout.split("private var fieldDiagnosticLines:",1)[1].split("var body:",1)[0]
        self.assertIn("self.activeLatinWord != nil",lines)
        self.assertIn("self.latinSuggestions.count",lines)
        self.assertNotIn("self.currentLiteral",lines)
        self.assertNotIn("FeatureDiagnostics.record",lines)
        for label in ('"Lang:', '"Ctx B:', '"M:', '"S:', '"K:'):
            self.assertNotIn(label, lines + traits)
        self.assertIn("parts.count <= 3", lines)
        key=read("SayboardKeyboard/Views/SpaceBarKey.swift")
        self.assertIn("self.fieldDiagnosticLines",key)
        self.assertIn(".frame(height: 45.kbScaled)",key)
        self.assertIn(".allowsHitTesting(false)",key)
if __name__=="__main__": unittest.main()
