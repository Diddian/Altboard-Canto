import SwiftUI

/// Same code-based language choices in Meeting and Live Translate.
/// The compact control keeps its established glyph; menu rows use endonyms.
struct HostVoiceLanguageMenu: View {
  @Binding var selection: String
  let otherCode: String
  let allowsOriginal: Bool
  let compact: Bool
  let label: LocalizedStringKey

  private var choice: PreferredVoiceLanguages.Choice {
    HostVoiceLanguageSelection.choice(selection: self.selection, otherCode: self.otherCode)
  }

  private var selectedTitle: Text {
    if self.choice.target == .original { return Text("Original Language") }
    if self.choice.target == .custom && VoiceOutputTarget.customLanguageName(self.choice.languageCode) == nil {
      return Text("Other language")
    }
    return Text(verbatim: SpeechLanguageNames.name(for: self.choice.languageCode))
  }

  var body: some View {
    Menu {
      ForEach(HostVoiceLanguageSelection.choices(
        allowsOriginal: self.allowsOriginal,
        preferredLanguages: SharedSettings().preferredSpokenLanguages,
        saved: self.selection == HostVoiceLanguageSelection.other ? "" : self.selection
      ), id: \.languageCode) { choice in
        Button {
          self.selection = choice.languageCode
        } label: {
          if choice.target == .original {
            Text("Original Language")
          } else {
            Text(verbatim: SpeechLanguageNames.name(for: choice.languageCode))
          }
          if choice.languageCode == self.selection { Image(systemName: "checkmark") }
        }
      }
      Divider()
      Button {
        self.selection = HostVoiceLanguageSelection.other
      } label: {
        Text("Other language")
        if self.selection == HostVoiceLanguageSelection.other { Image(systemName: "checkmark") }
      }
    } label: {
      HStack(spacing: 4) {
        if self.compact {
          Text(verbatim: self.choice.label)
            .font(.caption.weight(.semibold))
        } else {
          self.selectedTitle
        }
        Image(systemName: "chevron.up.chevron.down").font(.caption2)
      }
    }
    .accessibilityLabel(Text(self.label))
    .accessibilityValue(self.selectedTitle)
  }
}
