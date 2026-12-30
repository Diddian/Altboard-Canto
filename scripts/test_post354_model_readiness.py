from pathlib import Path
import os,unittest
ROOT=Path(os.environ.get("ALT_RECON_ROOT",Path(__file__).resolve().parents[1]))
def read(p):return (ROOT/p).read_text()
class ModelReadinessSource(unittest.TestCase):
 def test_disk_vs_operation(self):
  s=read("Sayboard/Services/ModelDownloadService.swift")
  self.assertIn("self.installedVariants.contains(variant)",s)
  self.assertIn("self.setInstalled(variant, present:",s)
 def test_runtime_identity(self):
  s=read("Sayboard/Services/SpeechRecognitionService.swift")
  self.assertIn("self.recognizerOwnership.readyVariant == selected",s)
  self.assertIn("self.recognizerOwnership.complete",s)
 def test_selection_owner(self):
  for p in ["Sayboard/Views/ModelsView.swift","Sayboard/Views/LLMModelsSection.swift"]:
   s=read(p); self.assertNotIn("@State private var selectedVariant",s)
 def test_rollback_once(self):
  s=read("Sayboard/Services/ModelDownloadService.swift")
  self.assertIn("restoreSelectionAfterFailedLoad",s)
  self.assertIn("self.selectionFallbackTarget != attempted",s)
 def test_readiness_label(self):
  s=read("Sayboard/Views/ModelsView.swift")
  self.assertIn("Ready",s)
  self.assertIn("Installed · retry load",s)
if __name__=="__main__":unittest.main()
