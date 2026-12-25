import SwiftUI
import UniformTypeIdentifiers

struct LearningDataSettingsView: View {
  private typealias Learning = ConfirmedChoiceLearning
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(HongKongShorthand.enabledKey, store: AppGroup.sharedDefaults)
  private var hongKongShorthandEnabled = false
  @AppStorage(HongKongShorthand.ambiguousEnabledKey, store: AppGroup.sharedDefaults)
  private var hongKongAmbiguousShorthandEnabled = false
  @State private var showExporter = false
  @State private var exportedDocument: LearningDataExportDocument?
  @State private var showResetConfirmation = false
  @State private var query = ""
  @State private var learned: [Learning.Word] = []
  @State private var hidden: [String] = []
  @State private var aliases: [CantonesePersonalSpelling.Entry] = []
  @State private var editingAlias: CantonesePersonalSpelling.Entry?
  @State private var aliasDraft = ""
  @State private var showError = false
  @State private var atLimit = false

  private var search: String {
    self.query.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    Form {
      if AppGroup.sharedDefaults == nil {
        Text("Keyboard data is unavailable.", tableName: "KeyboardSetup")
      } else {
        self.results
        self.personalSpellings
        if self.search.isEmpty {
          Section {
            Toggle(isOn: self.$hongKongShorthandEnabled) {
              Text("Hong Kong shorthand", tableName: "HongKongShorthand")
            }
            if self.hongKongShorthandEnabled {
              Toggle(isOn: self.$hongKongAmbiguousShorthandEnabled) {
                Text("Include ambiguous short codes", tableName: "HongKongShorthand")
              }
              Text("May suggest slang for ordinary numbers and initials.", tableName: "HongKongShorthand")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
          } footer: {
            Text("Tap to expand Hong Kong chat shorthand. Includes profanity.", tableName: "HongKongShorthand")
          }
          self.dataActions
        }
      }
    }
    .navigationTitle(Text("Word Suggestions", tableName: "KeyboardSetup"))
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: self.$query, placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("Search words", tableName: "KeyboardSetup"))
    .textInputAutocapitalization(.never)
    .autocorrectionDisabled()
    .onAppear {
      FeatureDiagnostics.record(.wordSuggestions, .started)
      self.reload()
    }
    .onChange(of: self.scenePhase) { _, phase in
      if phase == .active { self.reload() }
    }
    .onDisappear { FeatureDiagnostics.record(.wordSuggestions, .stopped) }
    .alert(self.atLimit
      ? Text("Show a hidden word before hiding another.", tableName: "KeyboardSetup")
      : Text("Couldn’t update word suggestions.", tableName: "KeyboardSetup"),
      isPresented: self.$showError) {
      Button("OK") {}
    }
    .confirmationDialog(
      Text("Reset Learned Suggestions?", tableName: "KeyboardSetup"),
      isPresented: self.$showResetConfirmation, titleVisibility: .visible
    ) {
      Button(role: .destructive) {
        LocalUserDataStore.resetLearning()
        self.reload()
        FeatureDiagnostics.record(.wordSuggestions, .deleted)
      } label: {
        Text("Reset", tableName: "KeyboardSetup")
      }
    } message: {
      Text("Clears learned and hidden words, typing preferences and touch calibration. Keeps speech corrections.", tableName: "KeyboardSetup")
    }
    .fileExporter(
      isPresented: self.$showExporter, document: self.exportedDocument,
      contentType: .json, defaultFilename: "Altboard-Corrections-and-Suggestions"
    ) { result in
      self.exportedDocument = nil
      switch result {
      case .success: FeatureDiagnostics.record(.wordSuggestions, .completed)
      case .failure(let error):
        if (error as? CocoaError)?.code == .userCancelled {
          FeatureDiagnostics.record(.wordSuggestions, .cancelled)
        } else {
          self.failed()
        }
      }
    }
  }

  @ViewBuilder
  private var personalSpellings: some View {
    let matches = self.aliases.filter { alias in
      self.search.isEmpty || alias.text.localizedCaseInsensitiveContains(self.search)
        || alias.spelling.localizedCaseInsensitiveContains(self.search)
    }
    if !matches.isEmpty {
      Section {
        ForEach(matches) { alias in
          if self.editingAlias == alias {
            VStack(alignment: .leading) {
              Text(verbatim: alias.text + " · " + alias.canonical)
              TextField(text: self.$aliasDraft) { Text("Personal spelling", tableName: "KeyboardSetup") }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
              HStack {
                Button { self.editingAlias = nil } label: { Text("Cancel spelling edit", tableName: "KeyboardSetup") }
                Spacer()
                Button {
                  guard let updated = CantonesePersonalSpelling.make(spelling: self.aliasDraft,
                    text: alias.text, canonical: alias.canonical),
                    CantonesePersonalSpelling.save(updated, replacing: alias, defaults: AppGroup.sharedDefaults) else {
                    self.showError = true; return
                  }
                  self.editingAlias = nil; self.reload()
                } label: { Text("Save spelling", tableName: "KeyboardSetup") }
                .disabled(CantonesePersonalSpelling.normalized(self.aliasDraft) == nil)
              }.buttonStyle(.borderless)
            }
          } else {
            HStack {
              VStack(alignment: .leading) {
                Text(verbatim: alias.spelling + " → " + alias.text)
                Text(verbatim: alias.canonical).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button { self.aliasDraft = alias.spelling; self.editingAlias = alias } label: {
                Image(systemName: "pencil")
              }.accessibilityLabel(Text("Edit personal spelling", tableName: "KeyboardSetup"))
              Button(role: .destructive) {
                if CantonesePersonalSpelling.remove(alias, defaults: AppGroup.sharedDefaults) { self.reload() }
                else { self.showError = true }
              } label: { Image(systemName: "trash") }
                .accessibilityLabel(Text("Delete personal spelling", tableName: "KeyboardSetup"))
            }.buttonStyle(.borderless)
          }
        }
      } header: {
        Text("Personal Cantonese spellings", tableName: "KeyboardSetup")
      } footer: {
        Text("Tap a saved spelling suggestion to insert it. No automatic replacement.", tableName: "KeyboardSetup")
      }
    }
  }

  @ViewBuilder
  private var results: some View {
    let query = self.search
    let search = Learning.Search(query)
    let matches = self.learned.filter { search.matches($0.text) }
    let hiddenMatches = self.hidden.filter { search.matches($0) }
    if Learning.HiddenWords.canHide(query), !self.hidden.contains(Learning.spelling(query)) {
      Button {
        self.setHidden(true, word: query)
      } label: {
        Label {
          Text("Hide “\(query)”", tableName: "KeyboardSetup")
        } icon: {
          Image(systemName: "eye.slash")
        }
      }
    }
    if !hiddenMatches.isEmpty {
      Section {
        ForEach(hiddenMatches, id: \.self) { word in
          HStack {
            Text(verbatim: word)
            Spacer()
            Button {
              self.setHidden(false, word: word)
            } label: {
              Text("Show", tableName: "KeyboardSetup")
            }
            .accessibilityLabel(Text("Show “\(word)”", tableName: "KeyboardSetup"))
          }
        }
      } header: {
        Text("Hidden Words", tableName: "KeyboardSetup")
      }
    }
    Section {
      if matches.isEmpty {
        Text("No learned words found.", tableName: "KeyboardSetup")
          .foregroundStyle(.secondary)
      }
      ForEach(matches) { word in
        self.wordRow(word)
      }
    } header: {
      Text("Learned Suggestions", tableName: "KeyboardSetup")
    } footer: {
      Text("Forget removes a learned entry. Hide blocks the word across all typing languages.", tableName: "KeyboardSetup")
    }
  }

  private func wordRow(_ word: Learning.Word) -> some View {
    Menu {
      if Learning.HiddenWords.canHide(word.text),
         !self.hidden.contains(Learning.spelling(word.text)) {
        Button {
          self.setHidden(true, word: word.text)
        } label: {
          Text("Hide", tableName: "KeyboardSetup")
        }
      }
      Button(role: .destructive) {
        guard Learning.forget(word, defaults: AppGroup.sharedDefaults,
                              cantoneseKey: CantoneseSchemePreference.candidateStorageKey)
        else { self.failed(); return }
        self.reload()
        FeatureDiagnostics.record(.wordSuggestions, .deleted)
      } label: {
        Text("Forget", tableName: "KeyboardSetup")
      }
    } label: {
      HStack {
        Text(verbatim: word.text)
          .foregroundStyle(.primary)
        Spacer()
        if let language = word.language {
          if language == "und" {
            Text("Shared", tableName: "KeyboardSetup")
          } else {
            Text(verbatim: language.uppercased())
          }
        }
        Text(verbatim: "×\(word.count)").monospacedDigit()
        Image(systemName: "ellipsis.circle")
          .accessibilityHidden(true)
      }
      .foregroundStyle(.secondary)
      .contentShape(Rectangle())
    }
  }

  private var dataActions: some View {
    Section {
      Button {
        do {
          self.exportedDocument = try LearningDataExportDocument(content: LocalUserDataStore.vocabularyData())
          self.showExporter = true
        } catch { self.failed() }
      } label: {
        Text("Export Corrections & Suggestions (JSON)", tableName: "KeyboardSetup")
      }
      Button(role: .destructive) {
        self.showResetConfirmation = true
      } label: {
        Text("Reset Learned Suggestions", tableName: "KeyboardSetup")
      }
    } header: {
      Text("Your Data", tableName: "KeyboardSetup")
    } footer: {
      Text("Exports include learned and hidden words and speech corrections.", tableName: "KeyboardSetup")
    }
  }

  private func reload() {
    guard let defaults = AppGroup.sharedDefaults else {
      FeatureDiagnostics.record(.wordSuggestions, .unavailable)
      return
    }
    self.learned = Learning.words(defaults: defaults, cantoneseKey: CantoneseSchemePreference.candidateStorageKey)
    self.hidden = Learning.HiddenWords(defaults: defaults).words.sorted()
    self.aliases = CantonesePersonalSpelling.read(defaults: defaults).aliases
  }

  private func setHidden(_ hidden: Bool, word: String) {
    if hidden && self.hidden.count >= Learning.HiddenWords.limit {
      self.atLimit = true
      self.showError = true
      FeatureDiagnostics.record(.wordSuggestions, .rejected)
      return
    }
    guard Learning.HiddenWords.setHidden(hidden, word: word, defaults: AppGroup.sharedDefaults)
    else { self.failed(); return }
    self.reload()
    FeatureDiagnostics.record(.wordSuggestions, hidden ? .blocked : .resumed)
  }

  private func failed() {
    FeatureDiagnostics.record(.wordSuggestions, .failed)
    self.atLimit = false
    self.showError = true
  }
}

private struct LearningDataExportDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  let content: Data

  init(content: Data) { self.content = content }

  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.content = data
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: self.content)
  }
}

