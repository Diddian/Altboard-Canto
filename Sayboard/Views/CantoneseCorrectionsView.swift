import SwiftUI

struct CantoneseCorrectionsView: View {
  @Binding var query: String
  @State private var rules = SharedSettings().cantoneseCorrectionRules
  @State private var learned = LatinSpeechCorrectionLearning.read(defaults: AppGroup.sharedDefaults)
  @State private var misheard = ""
  @State private var correct = ""
  @State private var sampleText = ""
  @State private var saveStatus: String?

  private var visibleRules: [CantoneseCorrectionRule] {
    let search = ConfirmedChoiceLearning.Search(self.query)
    return self.rules.filter { search.matches($0.heard) || search.matches($0.intended) }
  }

  private var visibleLearned: [LatinSpeechCorrectionLearning.Rule] {
    let search = ConfirmedChoiceLearning.Search(self.query)
    return self.learned.filter { search.matches($0.heard) || search.matches($0.intended) }
  }

  var body: some View {
    Form {
      if self.query.isEmpty {
        Section {
          TextField("What you say", text: self.$misheard)
          TextField("What gets inserted", text: self.$correct)
          Button("Save correction", action: self.addRule)
            .disabled(!self.canAdd)
          DisclosureGroup("Test your saved corrections") {
            TextField("Paste or type recognized text", text: self.$sampleText, axis: .vertical)
              .lineLimit(2...4)
            if !self.sampleText.isEmpty {
              LabeledContent("Result") {
                Text(verbatim: self.preview.text)
              }
            }
          }
        }
      }
      if let saveStatus { Text(verbatim: saveStatus).foregroundStyle(.orange) }
      if !self.visibleRules.isEmpty {
        Section("Saved corrections") {
          ForEach(self.visibleRules) { rule in
            Button {
              self.query = ""
              self.misheard = rule.heard
              self.correct = rule.intended
            } label: {
              LabeledContent {
                Text(verbatim: rule.intended)
              } label: {
                Text(verbatim: rule.heard)
              }
            }
          }
          .onDelete(perform: self.deleteRules)
        }
      }
      if !self.visibleLearned.isEmpty {
        Section {
          ForEach(self.visibleLearned, id: \.self) { rule in
            LabeledContent {
              Text(verbatim: rule.language.uppercased())
            } label: {
              Text(verbatim: rule.heard + " → " + rule.intended)
            }
          }
          .onDelete(perform: self.deleteLearned)
        } header: {
          Text("Learned Suggestions", tableName: "KeyboardSetup")
        }
      }
      if self.visibleRules.isEmpty && self.visibleLearned.isEmpty {
        if self.query.isEmpty {
          Text("No personal corrections yet").foregroundStyle(.secondary)
        } else {
          ContentUnavailableView.search(text: self.query)
        }
      }
    }
    .onAppear {
      self.rules = SharedSettings().cantoneseCorrectionRules
      self.learned = LatinSpeechCorrectionLearning.read(defaults: AppGroup.sharedDefaults)
    }
  }

  private var preview: CantoneseCorrectionResult {
    let settings = SharedSettings()
    let source = settings.preferredSpokenLanguages.first == "yue"
      ? CantoneseOutput.normalize(self.sampleText) : self.sampleText
    let result = CantoneseCorrections.applyDetailed(source, customRules: self.rules)
    let corrected = LatinSpeechCorrectionLearning.apply(
      result.text, languages: settings.preferredSpokenLanguages, defaults: AppGroup.sharedDefaults
    )
    return CantoneseCorrectionResult(text: corrected, matchedRules: result.matchedRules)
  }

  private var trimmedHeard: String {
    self.misheard.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var trimmedCorrect: String {
    self.correct.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var canAdd: Bool {
    (2...80).contains(self.trimmedHeard.count)
      && (1...80).contains(self.trimmedCorrect.count)
      && self.trimmedHeard != self.trimmedCorrect
      && (self.rules.count < 50 || self.rules.contains { $0.heard == self.trimmedHeard })
  }

  private func addRule() {
    guard self.canAdd else { return }
    var next = SharedSettings().cantoneseCorrectionRules
    next.removeAll { $0.heard == self.trimmedHeard }
    next.append(CantoneseCorrectionRule(heard: self.trimmedHeard, intended: self.trimmedCorrect))
    guard self.persist(next) else { return }
    self.misheard = ""
    self.correct = ""
  }

  private func deleteRules(at offsets: IndexSet) {
    let visible = self.visibleRules
    let removed = Set(offsets.map { visible[$0].id })
    _ = self.persist(SharedSettings().cantoneseCorrectionRules.filter { !removed.contains($0.id) })
  }

  private func deleteLearned(at offsets: IndexSet) {
    guard let defaults = AppGroup.sharedDefaults else {
      self.saveStatus = "Shared storage unavailable."
      return
    }
    let visible = self.visibleLearned
    let removed = Set(offsets.map { visible[$0] })
    let kept = LatinSpeechCorrectionLearning.read(defaults: defaults).filter { !removed.contains($0) }
    LatinSpeechCorrectionLearning.save(kept, defaults: defaults)
    self.learned = LatinSpeechCorrectionLearning.read(defaults: defaults)
    self.saveStatus = self.learned == kept ? nil : "Unable to verify saved correction. Try reopening AltCanto Board."
    FeatureDiagnostics.record(.language, self.learned == kept ? .deleted : .failed)
  }

  @discardableResult
  private func persist(_ next: [CantoneseCorrectionRule]) -> Bool {
    guard AppGroup.sharedDefaults != nil, next.count <= 50 else {
      self.saveStatus = "Shared storage unavailable. The correction was not saved."
      return false
    }
    let settings = SharedSettings()
    settings.cantoneseCorrectionRules = next
    settings.synchronize()
    let loaded = settings.cantoneseCorrectionRules
    guard loaded == next else {
      self.saveStatus = "Unable to verify saved correction. Try reopening AltCanto Board."
      return false
    }
    self.rules = loaded
    self.saveStatus = nil
    FeatureDiagnostics.record(.language, .completed)
    return true
  }
}
