"""Reconstructed historical contracts: source owner checks, not native runtime."""
import os, unittest
from pathlib import Path
ROOT=Path(os.environ.get("ALT_RECON_ROOT",Path(__file__).resolve().parents[1]))
def r(p):return (ROOT/p).read_text()
class Reconstructed354(unittest.TestCase):
 def test_locator(self):
  self.assertIn('return SenseVoiceModelBundle.locate(in: dir)',r('Sayboard/Services/ModelDownloadService.swift'))
 def test_truthful_load(self):
  s=r('Sayboard/Services/ModelDownloadService+Execution.swift')
  scope=s.split('func loadModelAfterDownload',1)[1].split('private func handleDownloadEvent',1)[0]
  self.assertNotIn('loadingAnimation',scope)
  self.assertNotIn('ModelStorageManager.delete(variant)',scope)
  self.assertIn('return loaded',scope)
 def test_models(self):
  s=r('Shared/LLMConstants.swift'); self.assertIn('lfm25-1.2b-instruct-qad-q4_0',s);self.assertIn('lfm3-1.7b-qad-q4_0',s)
  c=r('Sayboard/Services/HereticModelCatalog.swift');self.assertIn('bb741ebb106d543e9de114b843a3d3d73d51c74b5801e69da2abde821a0cb3e1',c);self.assertIn('43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452',c)
 def test_no_automatic_update(self):
  s=r('Sayboard/Services/LLMDownloadService.swift'); self.assertNotIn('self.startUpgradeIfNeeded()',s.split('init()',1)[1].split('@Published',1)[0])
  self.assertIn('func requestValidatedUpdate',s)
 def test_estimates(self):
  for p in ['Sayboard/Views/ModelCardView.swift','Sayboard/Views/LLMModelCardView.swift']:
   self.assertIn('not measured',r(p).lower())
 def test_ping_unlock(self):
  s=r('SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift').split('private func cycleChineseMode()',1)[1].split('private func appendShapeCode',1)[0]
  self.assertIn('self.chineseModeLocked = false',s)
if __name__=='__main__':unittest.main()
