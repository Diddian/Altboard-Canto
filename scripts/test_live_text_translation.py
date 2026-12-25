"""Portable integration contracts; executable Swift state smoke is separate."""
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]
class LiveTextTranslationTests(unittest.TestCase):
    def source(self, path):
        return (ROOT / path).read_text()
    def test_native_navigation_both_paths(self):
        tabs = self.source('Sayboard/Views/MainTabView.swift')
        self.assertIn('Tab(LiveTextTranslationStrings.text("Translation", locale: self.locale), systemImage: "translate", value: TabID.translation.rawValue)', tabs)
        self.assertIn('.tag(TabID.translation.rawValue)', tabs)
        self.assertEqual(tabs.count('LiveTextTranslationView()'), 2)
        self.assertEqual(tabs.count('TabView(selection: self.$selectedTab)'), 2)
    def test_shared_local_model_owner(self):
        coordinator = self.source('Sayboard/Services/LLMProcessingCoordinator.swift')
        block = coordinator.split('func translateTypedText(', 1)[1].split('private func processVoiceChunks(', 1)[0]
        for required in ('beginVoiceProcessing(typedTranslation: true)', 'defer { self.endVoiceProcessing(backgroundTask, typedTranslation: true) }', 'processVoiceChunks(', 'sourceLanguage: sourceLanguage'):
            self.assertIn(required, block)
        view = self.source('Sayboard/Views/LiveTextTranslationView.swift')
        self.assertIn('@EnvironmentObject private var coordinator: LLMProcessingCoordinator', view)
        self.assertIn('cleanupEnabled: false', view)
        self.assertNotIn('URLSession', view)
    def test_delay_and_preference_privacy(self):
        view = self.source('Sayboard/Views/LiveTextTranslationView.swift')
        self.assertIn('@AppStorage("typedTranslationDelayMilliseconds") private var delay = 300', view)
        self.assertIn('@State private var source = ""', view)
        self.assertIn('self.model.currentRequest == self.request', view)
        self.assertIn('.localOnly: true', view)
    def test_generation_serialization_and_lifecycle(self):
        model = self.source('Sayboard/Views/LiveTextTranslationModel.swift')
        self.assertIn('previous?.cancel()', model)
        self.assertIn('await previous?.value', model)
        self.assertGreaterEqual(model.count('self?.generation == id'), 2)
        view = self.source('Sayboard/Views/LiveTextTranslationView.swift')
        self.assertIn('.onDisappear', view)
        self.assertIn('self.model.cancel()', view)
        self.assertIn('self.scenePhase == .active', view)
