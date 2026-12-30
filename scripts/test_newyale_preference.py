"""Source wiring and localization contract; native settings tests require iOS."""
from pathlib import Path
import unittest, os, json
ROOT=Path(os.environ.get('NEWYALE_SOURCE_ROOT',Path(__file__).resolve().parents[1]))
def read(path):return (ROOT/path).read_text()
class NewYalePreference(unittest.TestCase):
 def test_enum_raw_compatibility_and_default(self):
  source=read('Shared/KeyboardKind.swift')
  for case in ('jyutping','yale','yuetyam','newYale'):self.assertIn('case '+case,source)
  self.assertIn('selectablePreferences: [Self] = [.jyutping, .newYale]',source)
  self.assertIn('value.flatMap(Self.init(rawValue:)) ?? .jyutping',source)
 def test_existing_setting_is_sole_owner(self):
  settings=read('Shared/SharedSettings.swift'); view=read('Sayboard/Views/Onboarding/OnboardingInputMethodView.swift'); constants=read('Shared/Constants.swift')
  self.assertEqual(constants.count('static let keyboardRomanizationScheme'),1)
  self.assertIn('CantoneseRomanizationScheme.stored(defaults.string(forKey: SharedKey.keyboardRomanizationScheme))',settings)
  self.assertIn('@AppStorage(SharedKey.keyboardRomanizationScheme',view)
  setter=view.split('private var selectedRomanization:',1)[1].split('private var enabledModes',1)[0]
  self.assertIn('choice != CantoneseRomanizationScheme.stored',setter)
  self.assertIn('self.romanizationRaw = choice.rawValue',setter)
  self.assertNotIn('keyboardChineseInputMode',setter)
 def test_picker_does_not_change_formal_method_cycle(self):
  view=read('Sayboard/Views/Onboarding/OnboardingInputMethodView.swift'); modes=read('Shared/ChineseInputMode.swift')
  self.assertIn('self.enabledModes.contains(.phonetic)',view)
  self.assertIn('Picker(selection: romanizationPreference)',view)
  self.assertNotIn('case newYale',modes)
  self.assertNotIn('case kongish',modes)
 def test_localized_labels(self):
  catalog=json.loads(read('Shared/KeyboardSetup.xcstrings'))['strings']
  for key in ('Hybrid (adaptive)','NewYale · 新耶魯','Cantonese spelling preference'):
   self.assertEqual(set(catalog[key]['localizations']),{'en','de','yue','zh-Hant','zh-Hans'})
 def test_learning_diagnostics_reports_configured_mode(self):
  self.assertIn('SharedSettings().keyboardRomanizationScheme.prefersNewYaleAliases',read('Sayboard/Views/CantoneseRomanizationDiagnosticsView.swift'))
if __name__=='__main__':unittest.main()
