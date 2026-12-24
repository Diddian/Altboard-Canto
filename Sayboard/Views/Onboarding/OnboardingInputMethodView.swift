import SwiftUI
import UIKit

struct OnboardingInputMethodView: View {
  let onContinue: () -> Void

  var body: some View {
    OnboardingScreen {
      Text("Make the keyboard yours", tableName: "KeyboardSetup")
        .font(.title.bold())
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .padding(.top, 32)
      KeyboardInputSetupOptions(selection: self.$selection, mode: self.onboardingMethod,
                                enabledModes: self.selection.enabledModes)
        .padding(.horizontal, 16)
        .padding(.top, 24)
    } actions: {
      OnboardingPrimaryButton(
        label: Text("Continue"),
        isEnabled: !self.selection.languages.isEmpty
      ) {
        self.selection.saveForOnboarding(writeMethod: self.choseMethod)
        let settings = SharedSettings()
        if settings.defaults.object(forKey: SharedKey.keyboardKind) == nil {
          settings.keyboardKind = .alphabetic
        }
        FeatureDiagnostics.record(.keyboardSetup, .completed)
        self.onContinue()
      }
    }
    .onAppear { FeatureDiagnostics.record(.keyboardSetup, .started) }
  }

  @State private var selection = KeyboardInputSetupSelection()
  @State private var choseMethod = false

  private var onboardingMethod: Binding<ChineseInputMode> {
    Binding(get: { self.selection.mode }, set: { mode in
      self.choseMethod = true
      self.selection.mode = mode
    })
  }
}

struct KeyboardInputSetupView: View {
  @AppStorage(SharedKey.keyboardChineseInputMode, store: UserDefaults(suiteName: AppGroup.identifier))
  private var modeRaw = ChineseInputMode.phonetic.rawValue
  @AppStorage(SharedKey.keyboardChineseInputModeLocked, store: UserDefaults(suiteName: AppGroup.identifier))
  private var methodLocked = false

  @AppStorage(SharedKey.keyboardChineseInputModeCycle, store: UserDefaults(suiteName: AppGroup.identifier))
  private var modeCycleRaw = ChineseInputMode.defaultCycleRaw

  private var enabledModes: [ChineseInputMode] {
    ChineseInputMode.cycleModes(self.modeCycleRaw)
  }

  private func changeCycle(_ mode: ChineseInputMode, enabled: Bool) {
    let raw = ChineseInputMode.cycleAfterChanging(mode, enabled: enabled, raw: self.modeCycleRaw)
    guard raw != self.modeCycleRaw else { return }
    let modes = ChineseInputMode.cycleModes(raw)
    let effective = ChineseInputMode.effectiveMode(stored: self.modeRaw, enabled: modes)
    if !modes.contains(ChineseInputMode(rawValue: self.modeRaw) ?? .phonetic) {
      self.modeRaw = effective.rawValue
    }
    self.modeCycleRaw = raw
    SharedSettings().synchronize()
  }

  private var selectedMethod: Binding<ChineseInputMode> {
    Binding(
      get: { ChineseInputMode.effectiveMode(stored: self.modeRaw, enabled: self.enabledModes) },
      set: { mode in
        guard self.enabledModes.contains(mode) else { return }
        let settings = SharedSettings()
        guard settings.defaults.string(forKey: SharedKey.keyboardChineseInputMode) != mode.rawValue else { return }
        self.modeRaw = mode.rawValue
        settings.synchronize()
        FeatureDiagnostics.record(.keyboardSetup, .selected)
      }
    )
  }
  var body: some View {
    ScrollView {
      KeyboardInputSetupOptions(selection: self.$selection, mode: self.selectedMethod,
                                enabledModes: self.enabledModes, methodLocked: self.$methodLocked,
                                onChangeCycle: self.changeCycle)
        .padding(16)
    }
    .background(Color(.systemGroupedBackground))
    .navigationTitle(Text("Typing languages and methods", tableName: "KeyboardSetup"))
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: self.selection) { previous, selection in
      guard !selection.languages.isEmpty else { return }
      selection.saveNonMethodChanges(from: previous)
    }
    .onChange(of: self.methodLocked) { _, _ in SharedSettings().synchronize() }
  }

  @State private var selection = KeyboardInputSetupSelection()
}

private struct KeyboardInputSetupSelection: Equatable {
  var languages = SharedSettings().preferredTypingLanguages
  var enabledModes = ChineseInputMode.cycleModes(
    SharedSettings().defaults.string(forKey: SharedKey.keyboardChineseInputModeCycle)
      ?? ChineseInputMode.defaultCycleRaw
  )
  var mode = ChineseInputMode.effectiveMode(
    stored: SharedSettings().defaults.string(forKey: SharedKey.keyboardChineseInputMode) ?? "",
    enabled: ChineseInputMode.cycleModes(
      SharedSettings().defaults.string(forKey: SharedKey.keyboardChineseInputModeCycle)
        ?? ChineseInputMode.defaultCycleRaw
    )
  )
  var arrangement = SharedSettings().keyboardLetterArrangement

  func saveForOnboarding(writeMethod: Bool) {
    let settings = SharedSettings()
    settings.preferredTypingLanguages = self.languages
    if writeMethod { settings.defaults.set(self.mode.rawValue, forKey: SharedKey.keyboardChineseInputMode) }
    settings.keyboardLetterArrangement = self.arrangement
    settings.synchronize()
    FeatureDiagnostics.record(.keyboardSetup, .selected)
  }

  /// The app's live method binding owns the mode. Do not copy a stale mode
  /// from this form when the user changes languages or keyboard letter order.
  func saveNonMethodChanges(from previous: Self) {
    let settings = SharedSettings()
    if self.languages != previous.languages { settings.preferredTypingLanguages = self.languages }
    if self.arrangement != previous.arrangement {
      settings.keyboardLetterArrangement = self.arrangement
    }
    settings.synchronize()
    FeatureDiagnostics.record(.keyboardSetup, .selected)
  }
}

private struct KeyboardInputSetupOptions: View {
  @Binding var selection: KeyboardInputSetupSelection
  @Binding var mode: ChineseInputMode
  let enabledModes: [ChineseInputMode]
  var methodLocked: Binding<Bool>? = nil
  var onChangeCycle: ((ChineseInputMode, Bool) -> Void)? = nil

  private var otherDictionaries: [String] {
    let codes = LatinWordSuggestionPolicy.preferredCodes(UITextChecker.availableLanguages)
    return LanguagePriority.typingCodes(codes + self.selection.languages)
      .filter { !KeyboardSetupPolicy.coreLanguages.contains($0) }
      .sorted { self.languageName($0) < self.languageName($1) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      OnboardingCard {
        VStack(alignment: .leading, spacing: 12) {
          Text("Typing languages", tableName: "KeyboardSetup").font(.headline)
          ForEach(KeyboardSetupPolicy.coreLanguages, id: \.self) { language in
            self.languageToggle(language)
          }
          let others = self.otherDictionaries
          if !others.isEmpty {
            DisclosureGroup {
              ForEach(others, id: \.self) { self.languageToggle($0) }
            } label: {
              Text("More spelling dictionaries", tableName: "KeyboardSetup")
            }
          }
        }
        .padding(16)
      }
      if !InputMethodCatalog.available(for: self.selection.languages).isEmpty {
        OnboardingCard {
          VStack(alignment: .leading, spacing: 12) {
            Text("How do you type Chinese?", tableName: "KeyboardSetup").font(.headline)
            ForEach(self.enabledModes, id: \.self) { mode in
              self.methodRow(mode)
            }
            if let onChangeCycle = self.onChangeCycle {
              DisclosureGroup {
                ForEach(ChineseInputMode.allCases, id: \.self) { mode in
                  Toggle(isOn: Binding(
                    get: { self.enabledModes.contains(mode) },
                    set: { onChangeCycle(mode, $0) }
                  )) {
                    Text(self.methodName(mode), tableName: "KeyboardSetup")
                  }
                  .disabled(self.enabledModes == [mode])
                }
              } label: {
                VStack(alignment: .leading, spacing: 4) {
                  Text("Action bar input methods", tableName: "KeyboardSetup")
                  Text(verbatim: self.enabledModes.map(\.shortTitle).joined(separator: " → "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
              }
            }
            if let methodLocked = self.methodLocked {
              Toggle(isOn: methodLocked) {
                Text("Lock Cantonese input method", tableName: "KeyboardSetup")
              }
              .accessibilityHint(Text("Hold the input method key on the keyboard to unlock it.",
                                      tableName: "KeyboardSetup"))
            }
            self.discovery
          }
          .padding(16)
        }
      }
      OnboardingCard {
        VStack(alignment: .leading, spacing: 12) {
          Picker(selection: self.$selection.arrangement) {
            Text("QWERTY (English)").tag(LetterKeyArrangement.qwerty)
            Text("QWERTZ").tag(LetterKeyArrangement.qwertz)
            Text("German (Ä Ö Ü ß)").tag(LetterKeyArrangement.german)
          } label: {
            Text("Key Order")
          }
          .pickerStyle(.menu)
        }
        .padding(16)
      }
    }
  }

  @State private var response = ""

  private var discovery: some View {
    DisclosureGroup {
      VStack(alignment: .leading, spacing: 12) {
        Text("Type the code or radicals you would use for 你. For strokes, enter its first five strokes. We suggest a method only after an exact match.", tableName: "KeyboardSetup")
          .font(.footnote)
        TextField(text: self.$response) {
          Text("For example: nei5, OF, ONF or 丿丨丿乛丨", tableName: "KeyboardSetup")
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textFieldStyle(.roundedBorder)
        .onChange(of: self.response) {
          if self.response.count > 32 { self.response = String(self.response.prefix(32)) }
        }
        if let mode = KeyboardSetupPolicy.suggestedMethod(for: self.response),
           self.enabledModes.contains(mode) {
          HStack(alignment: .top) {
            Text(self.methodName(mode), tableName: "KeyboardSetup").font(.headline)
            Spacer()
            Button {
              self.mode = mode
              self.response = ""
            } label: {
              Text("Use this method", tableName: "KeyboardSetup")
            }
            .buttonStyle(.bordered)
          }
        } else if !self.response.isEmpty {
          Text("No exact match yet. You can choose any method above; this short example cannot identify every spelling or generation.", tableName: "KeyboardSetup")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .padding(.top, 10)
    } label: {
      Text("Not sure? Try a word", tableName: "KeyboardSetup")
    }
  }

  private func methodRow(_ mode: ChineseInputMode) -> some View {
    let isSelected = self.mode == mode
    return Button {
      self.mode = mode
    } label: {
      HStack(spacing: 12) {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isSelected ? Color.accentColor : .secondary)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(self.methodName(mode), tableName: "KeyboardSetup").font(.headline)
          Text(verbatim: KeyboardSetupPolicy.example(for: mode))
            .font(.body.monospaced())
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
      }
      .frame(minHeight: 52, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func binding(for language: String) -> Binding<Bool> {
    Binding(
      get: { self.selection.languages.contains(language) },
      set: { enabled in
        if enabled {
          if !self.selection.languages.contains(language) { self.selection.languages.append(language) }
        } else if self.selection.languages.count > 1 {
          self.selection.languages.removeAll { $0 == language }
        }
      }
    )
  }

  private func languageToggle(_ language: String) -> some View {
    Toggle(isOn: self.binding(for: language)) {
      Text(verbatim: self.languageName(language))
    }
    .disabled(self.selection.languages == [language])
  }

  private func languageName(_ language: String) -> String {
    SpeechLanguageNames.name(for: language)
  }

  private func methodName(_ mode: ChineseInputMode) -> LocalizedStringKey {
    switch mode {
    case .phonetic: "Jyutping · 粵語拼音"
    case .quick: "Quick · 速成"
    case .cangjie: "Cangjie · 倉頡"
    case .stroke: "Strokes · 筆劃"
    }
  }
}
