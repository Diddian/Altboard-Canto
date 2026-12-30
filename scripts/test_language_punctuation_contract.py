from pathlib import Path
import unittest
r=Path(__file__).resolve().parents[1]
def s(path): return (r/path).read_text()
policy=s('Shared/VoicePunctuationPolicy.swift')
settings=s('Shared/SharedSettings.swift')
options=s('Shared/VoiceOutputOptions.swift')
output=s('Sayboard/Views/VoiceOutputSettingsView.swift')
speech=s('Sayboard/Services/SpeechRecognitionService+Transcription.swift')
live=s('Sayboard/Services/SpeechRecognitionService+ExperimentalLive.swift')
meeting=s('Sayboard/Services/MeetingRecordingCoordinator.swift')
conv=s('Sayboard/Views/ConversationView.swift')
app=s('Sayboard/SayboardApp.swift')
llm=s('Sayboard/Services/LLMProcessingCoordinator.swift')
checks={
"all five separate language IDs": '["yue", "en", "de", "zh-hant", "zh-hans"]' in policy,
"migration retains legacy behavior until explicit choice": 'guard let overrides else { return render(text, enabled: enabled) }' in policy and 'decodeOverrides(defaults.string' in settings,
"optional persisted config compatible": 'punctuationLanguagesWithoutMarks: Set<String>? = nil' in options,
"visible per-language controls and preset": 'Use Cantonese spaces only' in output and 'keepsPunctuation(code)' in output,
"new onboarding default never overwrites saved legacy or override": 'settings.defaults.object(forKey: SharedKey.voicePunctuationEnabled) == nil' in app and 'settings.defaults.object(forKey: SharedKey.voicePunctuationOverrides) == nil' in app,
"final dictates use actual selected output or source evidence": 'VoicePunctuationPolicy.outputLanguage(' in speech and 'VoicePunctuationPolicy.originalLanguage(' in speech,
"live source only applies original selected language policy": 'if options.target == .original, let overrides' in live and 'text: rendered, stableSegmentPrefix: true' in live,
"meeting saved translation provenance incorporates override": 'punctuationLanguagesWithoutMarks: options.punctuationLanguagesWithoutMarks' in meeting,
"automatic AI postprocessing only for owned voice delivery": "validated.request.sourceDeliveryID != nil" in llm and "overrides: overrides, language: language" in llm,
"conversation uses settings only for explicit per-language preference": 'punctuationLanguagesWithoutMarks: SharedSettings().voiceOutputConfiguration.punctuationLanguagesWithoutMarks' in conv,
}
class LanguagePunctuationContracts(unittest.TestCase):
    pass


def _contract(result):
    def test(self):
        self.assertTrue(result)
    return test


for name, result in checks.items():
    setattr(LanguagePunctuationContracts, 'test_' + name.replace(' ', '_').replace('-', '_'), _contract(result))


if __name__ == '__main__':
    unittest.main()
