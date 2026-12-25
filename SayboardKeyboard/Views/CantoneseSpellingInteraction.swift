import SwiftUI

/// Hold does not select the suggestion. A short hold exposes its dictionary
/// reading; holding longer opens the same explicit alias editor. VoiceOver has
/// named actions so neither timing gesture is compulsory.
struct CantoneseSpellingHold: ViewModifier {
  let showReading: () -> Void
  let editAlias: () -> Void

  func body(content: Content) -> some View {
    content
      .highPriorityGesture(
        LongPressGesture(minimumDuration: 0.25, maximumDistance: 12)
          .sequenced(before: LongPressGesture(minimumDuration: 0.50, maximumDistance: 12))
          .onChanged { phase in
            switch phase {
            case .first(true), .second(true, nil): self.showReading()
            case .second(true, true): self.editAlias()
            default: break
            }
          }
      )
      .accessibilityAction(named: Text("Pronunciation", tableName: "KeyboardSetup")) { self.showReading() }
      .accessibilityAction(named: Text("Personal spelling", tableName: "KeyboardSetup")) { self.editAlias() }
  }
}

/// The keyboard extension must not route editor input into its host app. This
/// compact pad owns its draft locally; only Save writes a validated alias.
struct CantonesePersonalSpellingPad: View {
  let word: String
  let canonical: String
  @State var spelling: String
  let onSave: (String) -> Bool
  let onCancel: () -> Void
  @State private var failed = false
  private let rows = ["123456", "qwertyuiop", "asdfghjkl", "zxcvbnm"]

  init(word: String, canonical: String, spelling: String,
       onSave: @escaping (String) -> Bool, onCancel: @escaping () -> Void) {
    self.word = word; self.canonical = canonical
    self._spelling = State(initialValue: spelling)
    self.onSave = onSave; self.onCancel = onCancel
  }

  var body: some View {
    VStack(spacing: 4.kbScaled) {
      HStack {
        Button(action: self.onCancel) { Text("Cancel spelling edit", tableName: "KeyboardSetup") }
        Spacer()
        Text(verbatim: self.word + " · " + self.canonical).font(.system(size: 16.kbScaled, weight: .semibold))
        Spacer()
        Button { self.failed = !self.onSave(self.spelling) } label: { Text("Save spelling", tableName: "KeyboardSetup") }
          .disabled(CantonesePersonalSpelling.normalized(self.spelling) == nil)
      }
      .font(.system(size: 15.kbScaled, weight: .semibold))
      HStack(spacing: 8.kbScaled) {
        Text(verbatim: self.spelling.isEmpty ? "…" : self.spelling)
          .font(.system(size: 18.kbScaled, design: .monospaced))
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityLabel(Text("Personal spelling", tableName: "KeyboardSetup"))
          .accessibilityValue(self.spelling)
        Button {
          if !self.spelling.isEmpty { self.spelling.removeLast() }; self.failed = false
        } label: { Image(systemName: "delete.left") }
          .accessibilityLabel(Text("Delete spelling character", tableName: "KeyboardSetup"))
      }
      .padding(.horizontal, 10.kbScaled)
      .frame(height: 32.kbScaled)
      .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 6.kbScaled))
      if self.failed {
        Text("Couldn’t save personal spelling.", tableName: "KeyboardSetup").font(.caption2).foregroundStyle(.secondary)
      }
      ForEach(self.rows, id: \.self) { row in
        HStack(spacing: 3.kbScaled) {
          ForEach(Array(row), id: \.self) { letter in
            Button {
              if self.spelling.count < 48 { self.spelling.append(letter) }; self.failed = false
            } label: {
              Text(verbatim: String(letter)).font(.system(size: 17.kbScaled))
                .frame(maxWidth: .infinity, minHeight: 33.kbScaled)
                .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 5.kbScaled))
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
    .padding(8.kbScaled)
    .foregroundStyle(.primary)
    .background(Color(uiColor: KeyboardPalette.backdrop), in: RoundedRectangle(cornerRadius: 9.kbScaled))
    .accessibilityIdentifier("personal-spelling-editor")
  }
}
