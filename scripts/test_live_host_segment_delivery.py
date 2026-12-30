"""Portable integration checks; not iOS host behavior proof."""
from pathlib import Path
import sys,unittest
def checks_for(r):
 def read(p): return (r/p).read_text()
 c=read("SayboardKeyboard/KeyboardViewController.swift")
 l=read("SayboardKeyboard/KeyboardViewController+ExperimentalLive.swift")
 s=read("Sayboard/Services/SpeechRecognitionService+ExperimentalLive.swift")
 b=read("Shared/ExperimentalLiveTranscription.swift")
 v=read("SayboardKeyboard/Views/KeyboardView.swift")
 h=read("SayboardKeyboard/Views/Layouts/KeyboardChrome.swift")
 checks={
 "full cumulative confirmed segments not suffix": "stableSegmentPrefix: true" in s and ".suffix(240)" not in s and ".suffix(240)" not in b,
 "wire flag required for host writes": "update.stableSegmentPrefix == true" in l and "appendVerifiedLiveSegment" in l,
 "strict host privacy and full focus before live mutation": "suggestionContextAllowed(in: proxy, requireManual: true)" in c and "dictationFocus?.matches(current)" in c and "liveDraft" in c,
 "write-ahead claim before first host write": "claimHostInsertion(for: token)" in c and "liveDraft" in c and "appendVerifiedLiveSegment" in c,
 "final reconcile only owned prefix, no auto replay": "finishVerifiedLiveDraft" in c and "LiveHostDraft" in c and "hasHostInsertionStarted(for: delivery.sessionToken)" in c,
 "recovery uses untruncated text and explicit review": "String($0.prefix(64))" not in c and "showsRecoverableDictationReview" in v and "showsRecoverableDictationReview" in h,
 "no duplicate successful dictation text overlay": "showFinalOutputPreview(delivery.text, kind: .inserted)" not in c and "showFinalOutputPreview(text, kind: .inserted)" not in c,
 "live read full scrollable transcript": "ScrollView(.vertical)" in h and "Text(verbatim: source)" in h and "String(update.text.suffix(240))" not in l,
 }
 finish=c.split("private func finishVerifiedLiveDraft",1)[1].split("private func invalidateChangedDictationFocus",1)[0]
 checks["final suffix retained until exact host receipt"] = (finish.index("insertText(suffix)") < finish.index("expected.matches(self.currentDictationFocus())") < finish.index("acknowledgeDelivery") and "draft.confirm(delivery.text" in finish)
 checks["strict live preview guard before reading transcript"] = (l.index("canReviewRecoverableDictation()") < l.index("ExperimentalLiveTranscription.read()") and "liveSourcePreview = nil" in l)
 return checks

class LiveHostSegmentDeliveryTests(unittest.TestCase):
 def test_source_integration_contracts(self):
  for key,value in checks_for(Path(__file__).resolve().parents[1]).items():
   with self.subTest(name=key): self.assertTrue(value)

if __name__ == "__main__":
 r=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
 checks=checks_for(r)
 for name,x in checks.items():
  if not x: print("FAIL:",name)
 print(f"{sum(checks.values())}/{len(checks)} live segment/recovery contracts")
 sys.exit(not all(checks.values()))
