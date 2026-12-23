import SwiftUI

/// The output caption has one presentation owner for the live keyboard and
/// companion illustrations. Action, storage and key background stay with callers.
struct KeyboardOutputControlLabel: View {
  let target: VoiceOutputTarget
  let customLanguage: String
  var iconSize: CGFloat = 17
  var captionSize: CGFloat = 8

  var body: some View {
    VStack(spacing: 0) {
      Image(systemName: "translate")
        .font(.system(size: self.iconSize))
      Text(verbatim: self.target.abbreviatedLabel(customLanguage: self.customLanguage))
        .font(.system(size: self.captionSize, weight: .bold, design: .rounded))
    }
    .foregroundStyle(self.target == .original ? Color.primary : Color.accentColor)
  }
}
