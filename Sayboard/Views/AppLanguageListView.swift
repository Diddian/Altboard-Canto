import SwiftUI

struct InterfaceLanguage: Identifiable {
  let code: String

  var id: String {
    self.code
  }
}

struct AppLanguageListView: View {

  var body: some View {
    List {
      ForEach(Self.interfaceLanguages) { lang in
        Button {
          guard lang.code != self.selectedAppLanguage else {
            self.dismiss()
            return
          }
          NotificationCenter.default.post(name: .appLanguageChangeRequested, object: lang.code)
        } label: {
          HStack {
            Text(verbatim: SpeechLanguageNames.name(for: lang.code))
            Spacer()
            if self.selectedAppLanguage == lang.code {
              Image(systemName: "checkmark")
                .foregroundStyle(Color.accentColor)
                .fontWeight(.semibold)
            }
          }
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(self.selectedAppLanguage == lang.code ? .isSelected : [])
      }
    }
    .navigationTitle("App Language")
    .navigationBarTitleDisplayMode(.inline)
  }

  private static let interfaceLanguages: [InterfaceLanguage] = [
    InterfaceLanguage(code: "en"),
    InterfaceLanguage(code: "bg"),
    InterfaceLanguage(code: "cs"),
    InterfaceLanguage(code: "da"),
    InterfaceLanguage(code: "de"),
    InterfaceLanguage(code: "el"),
    InterfaceLanguage(code: "es"),
    InterfaceLanguage(code: "et"),
    InterfaceLanguage(code: "fi"),
    InterfaceLanguage(code: "fr"),
    InterfaceLanguage(code: "hi"),
    InterfaceLanguage(code: "hr"),
    InterfaceLanguage(code: "hu"),
    InterfaceLanguage(code: "it"),
    InterfaceLanguage(code: "ja"),
    InterfaceLanguage(code: "ko"),
    InterfaceLanguage(code: "lt"),
    InterfaceLanguage(code: "lv"),
    InterfaceLanguage(code: "nl"),
    InterfaceLanguage(code: "no"),
    InterfaceLanguage(code: "pl"),
    InterfaceLanguage(code: "pt"),
    InterfaceLanguage(code: "ro"),
    InterfaceLanguage(code: "ru"),
    InterfaceLanguage(code: "sk"),
    InterfaceLanguage(code: "sl"),
    InterfaceLanguage(code: "sv"),
    InterfaceLanguage(code: "tr"),
    InterfaceLanguage(code: "uk"),
    InterfaceLanguage(code: "zh-Hant"),
    InterfaceLanguage(code: "zh-Hans"),
  ]

  private static let defaultLanguage = AppLanguageConfig.fallback

  @AppStorage(SharedKey.appLanguage) private var selectedAppLanguage = defaultLanguage
  @Environment(\.dismiss) private var dismiss
}
