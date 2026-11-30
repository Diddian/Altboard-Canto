import SwiftUI

struct KeyboardCustomizationView: View {
  var inline = false
  @Binding var showGlobe: Bool
  @Binding var showSettingsKey: Bool
  @Binding var showOutputButton: Bool
  @Binding var showAIButton: Bool

  var body: some View {
    Group {
      if self.inline {
        self.rows
      } else {
        Form { self.rows }
          .navigationTitle("Keyboard Options")
          .navigationBarTitleDisplayMode(.inline)
      }
    }
  }

  @ViewBuilder
  private var rows: some View {
    Toggle("Extra Globe Key", isOn: self.$showGlobe)
      .accessibilityHint("Optional keyboard switch at the far left of the action row")
    Toggle("Settings Key", isOn: self.$showSettingsKey)
    Toggle("Output Key", isOn: self.$showOutputButton)
    Toggle("AI Key", isOn: self.$showAIButton)
  }

}
