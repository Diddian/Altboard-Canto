import SwiftUI

struct WordCorrectionsView: View {
  private enum Kind: Hashable { case speech, phrase }
  @State private var kind = Kind.speech
  @State private var query = ""

  var body: some View {
    VStack(spacing: 0) {
      Picker("Word Corrections", selection: self.$kind) {
        Label("Speech Corrections", systemImage: "text.badge.checkmark").tag(Kind.speech)
        Label("Phrase Replacements", systemImage: "text.quote").tag(Kind.phrase)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      if self.kind == .speech {
        CantoneseCorrectionsView(query: self.$query)
      } else {
        SnippetsView(query: self.query)
      }
    }
    .background(Color(.systemGroupedBackground))
    .navigationTitle("Word Corrections")
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: self.$query, prompt: Text("Search words", tableName: "KeyboardSetup"))
    .textInputAutocapitalization(.never)
    .autocorrectionDisabled()
  }
}
