import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LiveTextTranslationView: View {
  @EnvironmentObject private var coordinator: LLMProcessingCoordinator
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @AppStorage("typedTranslationSourceLanguage") private var sourceCode = LiveTextSourceLanguage.automatic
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
    self.resultRegion
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 8) {
          self.delayControl
          self.languageBar
          self.sourceEditor
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, HostChrome.pageInset)
        .padding(.vertical, HostChrome.dockInset)
        .frame(maxWidth: .infinity)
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

  }

  private var languageBar: some View {
    HStack(spacing: 8) {
      self.languageMenu(selection: self.$sourceCode, label: "Source language", allowsAuto: true)
      Button {
        guard self.sourceCode != LiveTextSourceLanguage.automatic else { return }
        let oldSource = self.sourceCode
        self.sourceCode = self.targetCode
        self.targetCode = oldSource
      } label: {
        Image(systemName: "arrow.left.arrow.right").hostCircularControl()
      }
      .accessibilityLabel(self.localized("Swap languages"))
      .buttonStyle(.plain)
      .disabled(self.sourceCode == LiveTextSourceLanguage.automatic)
      self.languageMenu(selection: self.$targetCode, label: "Target language", allowsAuto: false)
    }
    .frame(maxWidth: .infinity)
  }

  private func languageMenu(selection: Binding<String>, label: String.LocalizationValue, allowsAuto: Bool) -> some View {
    let preferred = HostVoiceLanguageSelection.choices(
      allowsOriginal: false, preferredLanguages: SharedSettings().preferredSpokenLanguages,
      saved: selection.wrappedValue == LiveTextSourceLanguage.automatic ? "" : selection.wrappedValue
    ).map(\.languageCode)
    let all = Set(SpeechLanguages.selectable).subtracting(preferred)
      .filter { VoiceOutputTarget.customLanguageName($0) != nil }
      .sorted { SpeechLanguageNames.name(for: $0).localizedCompare(SpeechLanguageNames.name(for: $1)) == .orderedAscending }
    return Menu {
      if allowsAuto {
        Button { selection.wrappedValue = LiveTextSourceLanguage.automatic } label: {
          Text(self.localized("Auto"))
          if selection.wrappedValue == LiveTextSourceLanguage.automatic { Image(systemName: "checkmark") }
        }
        Divider()
      }
      ForEach(preferred, id: \.self) { code in self.languageChoice(code, selection: selection) }
      if !all.isEmpty {
        Menu(self.localized("Other languages")) {
          ForEach(all, id: \.self) { code in self.languageChoice(code, selection: selection) }
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(verbatim: self.languageTitle(selection.wrappedValue)).font(.subheadline.weight(.semibold))
          .multilineTextAlignment(.center)
        Image(systemName: "chevron.up.chevron.down").font(.caption2)
      }
      .frame(maxWidth: .infinity, minHeight: HostChrome.touchTarget)
      .hostFloatingSurface(in: RoundedRectangle(cornerRadius: 22), interactive: true)
    }
    .accessibilityLabel(Text(verbatim: self.localized(label)))
    .accessibilityValue(Text(verbatim: self.languageTitle(selection.wrappedValue)))
  }

  private func languageChoice(_ code: String, selection: Binding<String>) -> some View {
    Button { selection.wrappedValue = code } label: {
      Text(verbatim: SpeechLanguageNames.name(for: code))
      if selection.wrappedValue == code { Image(systemName: "checkmark") }
    }
  }

  private func languageTitle(_ code: String) -> String {
    code == LiveTextSourceLanguage.automatic ? self.localized("Auto") : SpeechLanguageNames.name(for: code)
  }

  private var sourceEditor: some View {
    HostCompactInputDock {
      TextField(self.localized("Enter text to translate."), text: self.$source, axis: .vertical)
        .font(.body)
        .lineLimit(1...(self.dynamicTypeSize.isAccessibilitySize ? 2 : 4))
        .frame(minHeight: HostChrome.touchTarget, alignment: .leading)
        .focused(self.$editing)
        .textInputAutocapitalization(.sentences)
        .accessibilityLabel(self.localized("Source text"))
      if !self.source.isEmpty {
        Button { self.source = "" } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(width: HostChrome.touchTarget, height: HostChrome.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(self.localized("Clear source text"))
      }
      if self.editing {
        Button { self.editing = false } label: {
          Image(systemName: "keyboard.chevron.compact.down").foregroundStyle(.secondary)
            .frame(width: HostChrome.touchTarget, height: HostChrome.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(self.localized("Done"))
      }
    }
  }

  // Output is the primary surface, grows to available height and scrolls alone.
  // Bottom controls remain visible above the system keyboard / tab bar.
  private var resultRegion: some View {
    self.resultCard
      .frame(maxWidth: 680, maxHeight: .infinity, alignment: .topLeading)
      .padding(.horizontal, HostChrome.pageInset)
      .padding(.top, 8)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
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
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollDismissesKeyboard(.interactively)
      Label(self.localized("Translated on this device"), systemImage: "lock.shield")
        .font(.footnote).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(16)
    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    .accessibilityElement(children: .contain)
  }

  private var delayControl: some View {
    HStack(spacing: 8) {
      Text(self.localized("Translation delay")).font(.caption.weight(.medium))
      Slider(value: Binding(get: { Double(self.delay) }, set: { self.delay = Int($0) }),
             in: 100...2000, step: 100)
        .accessibilityLabel(self.localized("Translation delay"))
        .accessibilityValue(self.localized("\(self.delay) milliseconds"))
      Text(self.localized("\(self.delay) ms")).font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }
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
        sourceLanguage: LiveTextSourceLanguage.resolve(request.source, selection: request.sourceCode), options: options) {
        return .result(output)
      }
      if !speechService.canBeginTextWork { return .busy }
      return .failed(coordinator.lastVoiceOutputIssue ?? self.localized("Translation unavailable. Try again."))
    }
  }
}
