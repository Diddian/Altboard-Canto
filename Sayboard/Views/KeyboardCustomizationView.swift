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
      Toggle("Auto-capitalization", isOn: self.$autoCapitalize)
      Toggle("Auto-Correction", isOn: self.$autoCorrectionEnabled)
      Toggle("Spell Check", isOn: self.$spellCheckingEnabled)
      Toggle("Double-Space Period", isOn: self.$periodShortcut)
      Toggle("Learn Touch Boundaries", isOn: self.$adaptiveTouchEnabled)
    }
    Toggle("Extra Globe Key", isOn: self.$showGlobe)
      .accessibilityHint("Optional keyboard switch at the far left of the action row")
    Toggle("Settings Key", isOn: self.$showSettingsKey)
    Toggle("Output Key", isOn: self.$showOutputButton)
    Toggle("AI Key", isOn: self.$showAIButton)
  }
}
