import SwiftUI

struct VoiceOutputLanguageMenu: View {
  @AppStorage(SharedKey.voiceOutputTarget, store: AppGroup.sharedDefaults ?? .standard)
  private var target = VoiceOutputTarget.original.rawValue
  @AppStorage(SharedKey.voiceCustomLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var customLanguage = ""
  @AppStorage(SharedKey.savedOutputLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var savedOutput = ""
  @AppStorage(SharedKey.hasUsableLLMModel, store: AppGroup.sharedDefaults ?? .standard)
  private var hasTextModel = false
  @Environment(\.locale) private var locale
  @State private var showCustomLanguagePrompt = false
  @State private var showLanguages = false
  @State private var proposedLanguageCode = ""

  private var selected: VoiceOutputTarget { VoiceOutputTarget(rawValue: self.target) ?? .original }

  private var currentOutputAbbreviation: String {
    self.selected.abbreviatedLabel(customLanguage: self.customLanguage)
  }

  private var language: Binding<String?> {
    Binding(
      get: {
        let code = PreferredVoiceLanguages.currentCode(target: self.selected, custom: self.customLanguage)
        return code.isEmpty ? nil : code
      },
      set: { self.select(PreferredVoiceLanguages.choice(for: $0 ?? "")) }
    )
  }

  var body: some View {
    Menu {
      ForEach(PreferredVoiceLanguages.choices(
        from: SharedSettings().preferredSpokenLanguages,
        saved: self.savedOutput.isEmpty ? self.customLanguage : self.savedOutput
      ), id: \.languageCode) { choice in
        Button {
          self.select(choice)
        } label: {
          let option = choice.target
          if option == .custom {
            if choice.languageCode == "zh-hans" {
              Text("Chinese (Simplified)")
            } else {
              Text(verbatim: self.locale.localizedString(forLanguageCode: choice.languageCode)
                   ?? choice.languageCode.uppercased())
            }
          } else {
            Text(LocalizedStringKey(option.title))
          }
          if (self.language.wrappedValue ?? "") == choice.languageCode {
            Image(systemName: "checkmark")
          }
        }
      }
      Divider()
      Button("All languages") { self.showLanguages = true }
      Button("Other language") {
        self.proposedLanguageCode = self.customLanguage
        self.showCustomLanguagePrompt = true
      }
    } label: {
      HStack(spacing: 5) {
        if self.selected != .original && !self.hasTextModel {
          Text("Text model required", tableName: "VoiceSession")
            .font(.caption).foregroundStyle(.orange)
        }
        Text(verbatim: self.currentOutputAbbreviation)
        Image(systemName: "chevron.up.chevron.down").font(.caption2)
      }
    }
    .accessibilityLabel("Output Language")
    .accessibilityValue(Text(verbatim: self.currentOutputAbbreviation))
    .sheet(isPresented: self.$showLanguages) {
      LanguagePickerView(
        mode: .single(self.language),
        availableLanguages: SpeechLanguages.all.union(LLMModelVariant.allSupportedLanguages),
        titleKey: "Output Language", allLanguagesKey: "Same as spoken (auto)"
      )
    }
    .alert("Other Output Language", isPresented: self.$showCustomLanguagePrompt) {
      TextField("Language code (es, ja, ko)", text: self.$proposedLanguageCode)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Cancel", role: .cancel) {}
      Button("Apply") {
        let code = self.proposedLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard VoiceOutputTarget.customLanguageName(code) != nil else { return }
        self.select(PreferredVoiceLanguages.choice(for: code))
      }
      .disabled(VoiceOutputTarget.customLanguageName(self.proposedLanguageCode) == nil)
    }
  }

  private func select(_ choice: PreferredVoiceLanguages.Choice) {
    if choice.target == .custom {
      self.savedOutput = choice.languageCode
      self.customLanguage = choice.languageCode
    }
    self.target = choice.target.rawValue
    SharedSettings().synchronize()
    FeatureDiagnostics.record(.voiceOutput, .selected)
  }
}

struct VoiceOutputSettingsView: View {
  var inline = false

  @AppStorage(SharedKey.voiceCleanupEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var cleanupEnabled = true
  @AppStorage(SharedKey.voicePunctuationEnabled, store: AppGroup.sharedDefaults ?? .standard)
  private var punctuationEnabled = true
  @AppStorage(SharedKey.voiceOutputRegister, store: AppGroup.sharedDefaults ?? .standard)
  private var register = VoiceOutputRegister.faithful.rawValue

  var body: some View {
    if self.inline {
      self.controls
    } else {
      Form {
        DictationOutputRow()
        self.controls
      }
      .navigationTitle("Output")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  @ViewBuilder
  private var controls: some View {
    Toggle(isOn: self.$cleanupEnabled) {
      Label("Transcript Cleanup", systemImage: "wand.and.stars")
    }
    Toggle(isOn: self.$punctuationEnabled) {
      Label("Include Punctuation", systemImage: "textformat")
    }
    Picker(selection: self.$register) {
      ForEach(VoiceOutputRegister.allCases) { option in
        Text(LocalizedStringKey(option.title)).tag(option.rawValue)
      }
    } label: {
      Label("Tone", systemImage: "text.alignleft")
    }
  }
}
