import SwiftUI

struct KeyboardCustomizationView: View {
  let showsTypingOptions: Bool
  @Binding var showGlobe: Bool
  @Binding var showSettingsKey: Bool
  @Binding var showOutputButton: Bool
  @Binding var showAIButton: Bool

  @AppStorage(SharedKey.keyboardAutoCapitalizationEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var autoCapitalize = true
  @AppStorage(SharedKey.periodShortcutEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var periodShortcut = true
  @AppStorage(SharedKey.keyboardAutoCorrectionEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var autoCorrectionEnabled = false
  @AppStorage(SharedKey.keyboardSpellCheckingEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var spellCheckingEnabled = false
  @AppStorage(SharedKey.keyboardAdaptiveTouchEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var adaptiveTouchEnabled = false

  var body: some View {
    if self.showsTypingOptions {
      Toggle(isOn: self.$autoCapitalize) {
        Label("Auto-capitalization", systemImage: "textformat")
      }
      Toggle(isOn: self.$autoCorrectionEnabled) {
        Label("Auto-Correction", systemImage: "pencil")
      }
      Toggle(isOn: self.$spellCheckingEnabled) {
        Label("Spell Check", systemImage: "checkmark.circle")
      }
      Toggle(isOn: self.$periodShortcut) {
        Label("Double-Space Period", systemImage: "space")
      }
      Toggle(isOn: self.$adaptiveTouchEnabled) {
        Label("Learn Touch Boundaries", systemImage: "hand.tap")
      }
    }
    Toggle(isOn: self.$showGlobe) {
      Label("Extra Globe Key", systemImage: "globe")
    }
    .accessibilityHint("Optional keyboard switch at the far left of the action row")
    Toggle(isOn: self.$showSettingsKey) {
      Label("Settings Key", systemImage: "gearshape")
    }
    Toggle(isOn: self.$showOutputButton) {
      Label("Output Key", systemImage: "character.bubble")
    }
    Toggle(isOn: self.$showAIButton) {
      Label("AI Key", systemImage: "sparkles")
    }
  }
}
