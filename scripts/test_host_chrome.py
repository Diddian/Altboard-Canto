"""Companion-only native system tab and control-surface contracts."""
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(name):
    path = f"Sayboard/Views/{name}.swift"
    if baseline := os.environ.get("ALTCANTO_HOST_BASE"):
        return subprocess.check_output(["git", "show", f"{baseline}:{path}"], cwd=ROOT, text=True)
    return (ROOT / path).read_text()

class HostChromeTests(unittest.TestCase):
    def test_native_tab_shell_has_stable_docking_and_four_system_symbols(self):
        tabs = read("MainTabView")
        self.assertIn("self.systemTabs.tabBarMinimizeBehavior(.never)", tabs)
        self.assertEqual(tabs.count("TabView(selection: self.$selectedTab)"), 2)
        for label, symbol in {"History": "waveform", "Conversation": "bubble.left.and.bubble.right",
                              "Meetings": "person.3", "Settings": "gearshape"}.items():
            self.assertIn(f'Tab("{label}", systemImage: "{symbol}", value:', tabs)
        for override in ("toolbarBackground(", "tabViewStyle(", "tabViewBottomAccessory(", "UITabBar.appearance"):
            self.assertNotIn(override, tabs)
        self.assertIn("self.handleTabDeepLink(url)", tabs)

    def test_floating_controls_share_one_material_without_opaque_full_width_bars(self):
        history, meetings, conversation = map(read, ("HistoryListView", "MeetingRecordsView", "ConversationView"))
        dock = history.split(".safeAreaInset(edge: .bottom", 1)[1].split(".navigationTitle", 1)[0]
        self.assertIn("HostChrome.dockInset", dock)
        self.assertNotIn(".background", dock)
        self.assertIn("HostCompactInputDock {", history)
        self.assertIn(".hostFloatingSurface(in: RoundedRectangle(cornerRadius: 24))", read("HostChrome"))
        meeting_dock = meetings.split(".safeAreaInset(edge: .bottom", 1)[1].split("}", 2)[1]
        self.assertNotIn(".ultraThinMaterial", meeting_dock)
        self.assertIn("HostRecordingControlLabel(", meetings)
        self.assertIn("recording: self.recorder.isRecording", meetings)
        self.assertIn("working: self.recorder.isFinalizing || self.recorder.translatingRecordID != nil", meetings)
        self.assertIn("HostRecordingControlLabel(recording: recording, working: working)", conversation)
        self.assertIn('self.conversation.start(side, using: self.speechService', conversation)
        self.assertIn('self.recordAction()', meetings)

    def test_still_uses_system_forms_and_large_root_titles_where_appropriate(self):
        for name in ("HistoryListView", "MeetingRecordsView", "SettingsView"):
            self.assertIn(".navigationBarTitleDisplayMode(.large)", read(name))
        self.assertIn("Form {", read("SettingsView"))
        self.assertIn(".toolbar(.hidden, for: .navigationBar)", read("ConversationView"))

if __name__ == "__main__":
    unittest.main()
