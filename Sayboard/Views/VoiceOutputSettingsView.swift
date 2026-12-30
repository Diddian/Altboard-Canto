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
          if choice.target == .original {
            Text("Same as spoken (auto)")
          } else {
            Text(verbatim: SpeechLanguageNames.name(for: choice.languageCode))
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
    .accessibilityValue(
      self.selected == .original
        ? Text("Same as spoken (auto)")
        : Text(verbatim: SpeechLanguageNames.name(for: self.language.wrappedValue ?? ""))
    )
    .sheet(isPresented: self.$showLanguages) {
      LanguagePickerView(
        mode: .single(self.language),
        availableLanguages: SpeechLanguages.selectable.union(LLMModelVariant.allSupportedLanguages.subtracting(["zh"])),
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
  @AppStorage(SharedKey.voicePunctuationOverrides, store: AppGroup.sharedDefaults ?? .standard)
  private var punctuationOverrides: String?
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
    Group {
      Text("Include punctuation by language").font(.caption.weight(.medium))
      Button("Use Cantonese spaces only") {
        self.punctuationOverrides = VoicePunctuationPolicy.encodeOverrides(["yue"])
        SharedSettings().synchronize()
      }
      ForEach(VoicePunctuationPolicy.selectableLanguages, id: \.self) { code in
        Toggle(isOn: self.keepsPunctuation(code)) {
          Text(verbatim: self.punctuationLabel(code))
        }
      }
      if self.punctuationOverrides == nil {
        Text("Your previous punctuation preference is preserved until you change a language.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    Picker(selection: self.$register) {
      ForEach(VoiceOutputRegister.allCases) { option in
        Text(LocalizedStringKey(option.title)).tag(option.rawValue)
      }
    } label: {
      Label("Tone", systemImage: "text.alignleft")
    }
  }

  private func keepsPunctuation(_ code: String) -> Binding<Bool> {
    Binding(get: {
      if let languages = VoicePunctuationPolicy.decodeOverrides(self.punctuationOverrides) {
        return !languages.contains(code)
      }
      return self.punctuationEnabled
    }, set: { keep in
      var languages = VoicePunctuationPolicy.decodeOverrides(self.punctuationOverrides)
        ?? (self.punctuationEnabled ? [] : Set(VoicePunctuationPolicy.selectableLanguages))
      if keep { languages.remove(code) } else { languages.insert(code) }
      self.punctuationOverrides = VoicePunctuationPolicy.encodeOverrides(languages)
      SharedSettings().synchronize()
    })
  }

  private func punctuationLabel(_ code: String) -> String {
    switch code {
    case "yue": return "廣東話 (Cantonese)"
    case "en": return "English"
    case "de": return "Deutsch"
    case "zh-hant": return "普通話 (繁體)"
    case "zh-hans": return "普通话 (简体)"
    default: return code
    }
  }
}
