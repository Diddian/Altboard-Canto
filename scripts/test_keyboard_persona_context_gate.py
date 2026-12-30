"""Portable execution of the *actual* Space/cursor methods with an instrumented proxy.
Synthetic contexts only. Requires Swift; UIKit behavior remains a device gate.
"""
from pathlib import Path
import tempfile
import subprocess
import unittest

ROOT=Path(__file__).resolve().parents[1]
def src(p): return (ROOT/p).read_text()

class PersonaGateTests(unittest.TestCase):
    def test_controller_routes(self):
        parts=[src("Shared/Character+ChineseOrJapanese.swift"),
               src("Shared/PeriodShortcut.swift"),src("Shared/DictationSpacing.swift"),
               src("Shared/CursorLineNavigation.swift")]
        parts += [src("SayboardKeyboard/KeyboardViewController+Spacing.swift").replace("import UIKit",""),
                  src("SayboardKeyboard/KeyboardViewController+CursorNavigation.swift").replace("import UIKit","")]
        harness=r'''
import Foundation
enum KeyType { case URL, emailAddress, normal }
final class Proxy {
  var before = "line one\nline two\nthird", after = "\nlast\nend"
  var reads=0, deletes=0, offsets:[Int]=[], inserted:[String]=[]
  var keyboardType:KeyType = .normal
  var documentContextBeforeInput:String? { reads += 1; return before }
  var documentContextAfterInput:String? { reads += 1; return after }
  var selectedText:String? { reads += 1; return nil }
  var onMove:(()->Void)?
  func insertText(_ value:String){ inserted.append(value);before += value }
  func deleteBackward(){ deletes += 1; if !before.isEmpty { before.removeLast() } }
  func adjustTextPosition(byCharacterOffset offset:Int){ offsets.append(offset); onMove?() }
}
struct SharedSettings { var periodShortcutEnabled:Bool { true } }
final class KeyboardViewController {
  var previousSpaceTap:PeriodShortcut.Tap?
  var cursorPreferredDocumentID:UUID?
  var cursorPreferredColumn:Int?
  var allowed=true
  var document:UUID?=UUID()
  let textDocumentProxy=Proxy()
  func allowsCurrentAIHostContext()->Bool { allowed }
  func availableDocumentIdentifier()->UUID? { document }
}
'''
        checks=r'''
var passed=0, failed=0
func check(_ name:String,_ ok:Bool){ print((ok ? "PASS ":"FAIL ")+name);if ok{passed+=1}else{failed+=1} }
for name in ["unknown-security", "password", "OTP", "username", "stale-cached-traits", "hidden-view", "restricted-host-no-context"] {
  let k=KeyboardViewController();k.allowed=false
  k.previousSpaceTap = .init(uptime:ProcessInfo.processInfo.systemUptime,before:"synthetic",after:"")
  k.insertSpace();k.insertSpace()
  check(name+" space remains literal",k.textDocumentProxy.inserted==[" "," "])
  check(name+" space no host read/delete", k.textDocumentProxy.reads==0 && k.textDocumentProxy.deletes==0)
  check(name+" previous tap cleared", k.previousSpaceTap==nil)
  k.cursorPreferredColumn=5;k.cursorPreferredDocumentID=k.document
  k.moveCursorVertically(3)
  check(name+" vertical no read/movement",k.textDocumentProxy.reads==0 && k.textDocumentProxy.offsets.isEmpty)
  check(name+" cursor cache cleared",k.cursorPreferredColumn==nil && k.cursorPreferredDocumentID==nil)
}
let ordinary=KeyboardViewController()
ordinary.textDocumentProxy.before="hello";ordinary.textDocumentProxy.after=""
ordinary.insertSpace();ordinary.insertSpace()
check("ordinary verified double Space",ordinary.textDocumentProxy.inserted==[" ",". "] && ordinary.textDocumentProxy.deletes==1)
let changedSpace=KeyboardViewController()
changedSpace.textDocumentProxy.before="hello";changedSpace.textDocumentProxy.after=""
changedSpace.insertSpace();changedSpace.document=UUID();changedSpace.insertSpace()
check("same suffix in another document cannot double-space replace",changedSpace.textDocumentProxy.inserted==[" "," "] && changedSpace.textDocumentProxy.deletes==0)
let missingSpace=KeyboardViewController();missingSpace.document=nil
missingSpace.insertSpace()
check("unknown document Space is literal/no read",missingSpace.textDocumentProxy.inserted==[" "] && missingSpace.textDocumentProxy.reads==0)
let huge=KeyboardViewController();huge.moveCursorVertically(Int.min)
check("extreme negative step bounded",huge.textDocumentProxy.offsets.count<=6)
let vertical=KeyboardViewController()
vertical.moveCursorVertically(-1)
check("ordinary verified multiline cursor",vertical.textDocumentProxy.offsets.count==1 && vertical.cursorPreferredColumn==5)
let changed=KeyboardViewController()
changed.textDocumentProxy.onMove={ changed.allowed=false }
changed.moveCursorVertically(3)
check("access revoked after first movement",changed.textDocumentProxy.offsets.count==1 && changed.textDocumentProxy.reads==2 && changed.cursorPreferredColumn==nil)
let newDoc=KeyboardViewController()
newDoc.textDocumentProxy.onMove={ newDoc.document=UUID() }
newDoc.moveCursorVertically(3)
check("document switched after first movement",newDoc.textDocumentProxy.offsets.count==1 && newDoc.textDocumentProxy.reads==2 && newDoc.cursorPreferredColumn==nil)
let missing=KeyboardViewController();missing.document=nil
missing.moveCursorVertically(3)
check("missing identity cursor no reads",missing.textDocumentProxy.reads==0 && missing.textDocumentProxy.offsets.isEmpty)
print("RESULT \(passed)/\(passed+failed)")
exit(failed==0 ? 0:1)
'''
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"persona.swift";p.write_text(harness+"\n"+"\n".join(parts)+"\n"+checks)
            r=subprocess.run(["swift",str(p)],capture_output=True,text=True);print(r.stdout)
            self.assertEqual(r.returncode,0,r.stderr+r.stdout)
    def test_clipboard_routes(self):
        s=src("SayboardKeyboard/KeyboardViewController+LLM.swift")
        manual=s.split("func copyRecoverableLLMResult()",1)[1].split("func allowsCurrentClipboardPresentation()",1)[0]
        self.assertIn("guard self.allowsCurrentClipboardPresentation()",manual)
        self.assertLess(manual.index("guard self.allowsCurrentClipboardPresentation()"),manual.index("UIPasteboard.general.string ="))
        auto=s.split("if self.llmClipboardOnly {",1)[1].split("if let originalSelection",1)[0]
        self.assertIn("guard self.allowsCurrentClipboardPresentation()",auto)
        self.assertLess(auto.index("guard self.allowsCurrentClipboardPresentation()"),auto.index("UIPasteboard.general.string = result"))
        self.assertLess(auto.index("guard UIPasteboard.general.string == result"),auto.index("finishLLMInsertion(acknowledgeSource: true)"))
        self.assertIn("self.finishLLMInsertion(preserveResultForRecovery: true)",auto)
    def test_voice_notes_delete_owner(self):
        ui=src("Sayboard/Views/HistoryStorageSettingsView.swift")
        action=ui.split('Button("Delete All Voice Notes", role: .destructive)',1)[1].split('} message:',1)[0]
        self.assertIn("try LocalUserDataStore.delete([.voiceNotes])", action)
        self.assertNotIn("HistoryStore.shared.deleteAllRecords()",action)
        self.assertLess(action.index("try LocalUserDataStore.delete"),action.index("self.historyClearedTrigger.toggle()"))
        store=src("Sayboard/Services/LocalUserDataStore.swift")
        body=store.split("static func delete(_ categories:",1)[1].split("static func export(",1)[0]
        self.assertLess(body.index("guard !self.hasActiveOperation"),body.index("case .voiceNotes:"))
        voice=body.split("case .voiceNotes:",1)[1].split("case .meetings:",1)[0]
        self.assertIn("transcription-outbox-v1",voice)
        self.assertIn("try FileManager.default.removeItem(at: audio)",voice)
if __name__=="__main__": unittest.main()
