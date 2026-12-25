import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LiveTextTranslationView: View {
  @EnvironmentObject private var coordinator: LLMProcessingCoordinator
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.locale) private var locale
  @AppStorage("typedTranslationSourceLanguage") private var sourceCode = "yue"
  @AppStorage("typedTranslationTargetLanguage") private var targetCode = "de"
  @AppStorage("typedTranslationDelayMilliseconds") private var delay = 300
  @AppStorage(SharedKey.selectedLLMVariant, store: UserDefaults(suiteName: AppGroup.identifier))
  private var storedModelCode = ""
  @State private var source = ""
  @State private var model = LiveTextTranslationModel()
  @State private var isVisible = false
  @State private var copied = false
  @State private var didRetryBusy = false
  @FocusState private var editing: Bool

  private func localized(_ key: String.LocalizationValue) -> String {
    LiveTextTranslationStrings.text(key, locale: self.locale)
  }

  private var request: LiveTextTranslationModel.Request {
    .init(source: self.source, sourceCode: self.sourceCode, targetCode: self.targetCode,
          delayMilliseconds: self.delay,
          modelCode: self.storedModelCode.isEmpty ? SharedSettings().selectedLLMVariant.rawValue : self.storedModelCode)
  }

  private var engineAvailable: Bool { !self.coordinator.isProcessing && self.speechService.canBeginTextWork }

  private var visibleState: LiveTextTranslationModel.State {
    self.model.currentRequest == self.request ? self.model.state : .waiting
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        self.languageBar
        self.sourceEditor
        self.resultCard
        self.delayControl
        Label(self.localized("Translated on this device"), systemImage: "lock.shield")
          .font(.footnote).foregroundStyle(.secondary)
      }
      .padding(HostChrome.pageInset)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(self.localized("Translation"))
    .navigationBarTitleDisplayMode(.large)
    .onAppear {
      self.isVisible = true
      self.coordinator.setTypedTranslationActive(self.scenePhase == .active)
      self.delay = LiveTextTranslationModel.boundedDelay(self.delay)
      self.refresh()
    }
    .onDisappear {
      self.isVisible = false; self.model.cancel(); self.coordinator.setTypedTranslationActive(false)
    }
    .onChange(of: self.request) { _, _ in self.didRetryBusy = false; self.refresh() }
    .onChange(of: self.engineAvailable) { _, available in
      if available, self.visibleState == .busy, !self.didRetryBusy {
        self.didRetryBusy = true; self.refresh()
      }
    }
    .onChange(of: self.scenePhase) { _, phase in
      self.coordinator.setTypedTranslationActive(self.isVisible && phase == .active)
      if phase == .active { self.refresh() } else { self.model.cancel() }
    }
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button(self.localized("Done")) { self.editing = false }
      }
    }
  }

  private var languageBar: some View {
    HStack(spacing: 8) {
      self.languageMenu(selection: self.$sourceCode, label: "Source language")
      Button {
        let oldSource = self.sourceCode
        self.sourceCode = self.targetCode
        self.targetCode = oldSource
      } label: {
        Image(systemName: "arrow.left.arrow.right").hostCircularControl()
      }
      .accessibilityLabel(self.localized("Swap languages"))
      .buttonStyle(.plain)
      self.languageMenu(selection: self.$targetCode, label: "Target language")
    }
    .frame(maxWidth: .infinity)
  }

  private func languageMenu(selection: Binding<String>, label: String.LocalizationValue) -> some View {
    let preferred = HostVoiceLanguageSelection.choices(
      allowsOriginal: false, preferredLanguages: SharedSettings().preferredSpokenLanguages,
      saved: selection.wrappedValue
    ).map(\.languageCode)
    let all = Set(SpeechLanguages.selectable).subtracting(preferred)
      .filter { VoiceOutputTarget.customLanguageName($0) != nil }
      .sorted { SpeechLanguageNames.name(for: $0).localizedCompare(SpeechLanguageNames.name(for: $1)) == .orderedAscending }
    return Menu {
      ForEach(preferred, id: \.self) { code in self.languageChoice(code, selection: selection) }
      if !all.isEmpty {
        Menu(self.localized("Other languages")) {
          ForEach(all, id: \.self) { code in self.languageChoice(code, selection: selection) }
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(verbatim: SpeechLanguageNames.name(for: selection.wrappedValue)).font(.subheadline.weight(.semibold))
          .multilineTextAlignment(.center)
        Image(systemName: "chevron.up.chevron.down").font(.caption2)
      }
      .frame(maxWidth: .infinity, minHeight: HostChrome.touchTarget)
      .hostFloatingSurface(in: RoundedRectangle(cornerRadius: 22), interactive: true)
    }
    .accessibilityLabel(Text(verbatim: self.localized(label)))
    .accessibilityValue(Text(verbatim: SpeechLanguageNames.name(for: selection.wrappedValue)))
  }

  private func languageChoice(_ code: String, selection: Binding<String>) -> some View {
    Button { selection.wrappedValue = code } label: {
      Text(verbatim: SpeechLanguageNames.name(for: code))
      if selection.wrappedValue == code { Image(systemName: "checkmark") }
    }
  }

  private var sourceEditor: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(self.localized("Source text")).font(.headline)
        Spacer()
        Button { self.source = "" } label: {
          Image(systemName: "xmark.circle.fill").frame(width: HostChrome.touchTarget, height: HostChrome.touchTarget)
        }
        .accessibilityLabel(self.localized("Clear source text"))
        .disabled(self.source.isEmpty)
      }
      TextEditor(text: self.$source)
        .focused(self.$editing)
        .accessibilityLabel(self.localized("Source text"))
        .scrollContentBackground(.hidden)
        .frame(minHeight: 128)
    }
    .padding(12)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
  }

  private var resultCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(self.localized("Translation")).font(.headline)
        Spacer()
        if case .result(let output) = self.visibleState {
          Button {
            guard self.model.currentRequest == self.request else { return }
            UIPasteboard.general.setItems([[UTType.plainText.identifier: output]], options: [.localOnly: true])
            self.copied = true
          } label: {
            Image(systemName: self.copied ? "checkmark" : "doc.on.doc")
              .frame(width: HostChrome.touchTarget, height: HostChrome.touchTarget)
          }
          .accessibilityLabel(self.localized(self.copied ? "Copied" : "Copy translation"))
        }
      }
      switch self.visibleState {
      case .empty: Text(self.localized("Enter text to translate.")).foregroundStyle(.secondary)
      case .selectingLanguages: Text(self.localized("Choose different languages.")).foregroundStyle(.secondary)
      case .waiting: Text(self.localized("Waiting for typing to finish…")).foregroundStyle(.secondary)
      case .translating:
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(self.localized("Translating…")) }
          .foregroundStyle(.secondary)
      case .result(let output): Text(verbatim: output).textSelection(.enabled)
      case .busy:
        Text(self.localized("Text model busy. Translation will resume when available.")).foregroundStyle(.secondary)
        Button(self.localized("Retry")) { self.refresh() }
      case .failed(let reason):
        Text(verbatim: reason).foregroundStyle(.secondary)
        Button(self.localized("Retry")) { self.refresh() }
      }
    }
    .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
    .padding(16)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    .accessibilityElement(children: .contain)
  }

  private var delayControl: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(self.localized("Translation delay")).font(.subheadline.weight(.semibold))
        Spacer()
        Text(self.localized("\(self.delay) ms")).monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(value: Binding(get: { Double(self.delay) }, set: { self.delay = Int($0) }),
             in: 100...2000, step: 100)
      .accessibilityLabel(self.localized("Translation delay"))
      .accessibilityValue(self.localized("\(self.delay) milliseconds"))
    }
    .padding(12)
  }

  private func refresh() {
    guard self.isVisible, self.scenePhase == .active else { return }
    self.copied = false
    self.model.submit(self.request) { [coordinator = self.coordinator, speechService = self.speechService] request in
      guard !coordinator.isProcessing, speechService.canBeginTextWork else { return .busy }
      guard request.modelCode == SharedSettings().selectedLLMVariant.rawValue else {
        return .failed(self.localized("The selected text model changed. Retry translation."))
      }
      let choice = PreferredVoiceLanguages.choice(for: request.targetCode)
      let options = VoiceOutputConfiguration(cleanupEnabled: false, target: choice.target,
        register: .faithful, customLanguage: choice.languageCode)
      if let output = await coordinator.translateTypedText(request.source,
        sourceLanguage: request.sourceCode, options: options) {
        return .result(output)
      }
      if !speechService.canBeginTextWork { return .busy }
      return .failed(coordinator.lastVoiceOutputIssue ?? self.localized("Translation unavailable. Try again."))
    }
  }
}
