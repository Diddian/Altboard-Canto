import SwiftUI
import UIKit

struct SettingsView: View {
  @EnvironmentObject private var permissionService: PermissionService
  @AppStorage(SharedKey.hasUsableModel, store: UserDefaults(suiteName: AppGroup.identifier))
  private var hasUsableModel = false
  @AppStorage(SharedKey.keyboardKind, store: UserDefaults(suiteName: AppGroup.identifier))
  private var keyboardKindRaw = KeyboardKind.standard.rawValue
  @AppStorage(SharedKey.appLanguage) private var appLanguage = AppLanguageConfig.fallback
  @State private var showsLowStorageWarning = false
  @State private var showsStorage = false
  @State private var showsDictation = false
  @State private var showsAIActions = false

  private enum Route: Hashable { case setup }

  private var selectedKeyboardKind: KeyboardKind {
    KeyboardKind(rawValue: self.keyboardKindRaw) ?? .standard
  }

  private var keyboardKindBinding: Binding<KeyboardKind> {
    Binding(
      get: { self.selectedKeyboardKind },
      set: { self.keyboardKindRaw = $0.rawValue }
    )
  }

  private var setupChecklist: SetupChecklist {
    SetupChecklist(permissions: self.permissionService, hasUsableModel: self.hasUsableModel)
  }

  private var versionDescription: String {
    let info = Bundle.main.infoDictionary ?? [:]
    let version = info["CFBundleShortVersionString"] as? String ?? "—"
    let build = info["CFBundleVersion"] as? String ?? "—"
    return "\(version) (\(build))"
  }

  var body: some View {
    Form {
      if !self.setupChecklist.isComplete || self.showsLowStorageWarning {
        Section("Action Required") {
          if !self.setupChecklist.isComplete {
            NavigationLink(value: Route.setup) {
              LabeledContent {
                Text("\(self.setupChecklist.remainingCount) steps")
                  .foregroundStyle(.orange)
              } label: {
                Label("Complete Setup", systemImage: "checkmark.shield")
              }
            }
          }
          if self.showsLowStorageWarning {
            Label("Free storage before loading an offline model",
                  systemImage: "externaldrive.badge.exclamationmark")
              .foregroundStyle(.orange)
          }
        }
      }

      CompanionInstrumentHeader(
        eyebrow: "Keyboard",
        title: Text(LocalizedStringKey(self.selectedKeyboardKind.displayNameKey)),
        symbol: "slider.horizontal.3",
        isCompact: true,
      )
      .listRowInsets(EdgeInsets())
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)

      #if APPSTORE
      PurchaseSection()
      #endif

      Section("Speech & AI") {
        SpeechLanguagesSettingsView(inline: true, rowsOnly: true)
        DictationOutputRow()
        ActiveSessionToggle()
        DisclosureGroup {
          NavigationLink {
            ModelsView()
          } label: {
            Label("Speech Model", systemImage: "cpu")
          }
          NavigationLink {
            LLMModelsScreen()
          } label: {
            Label("Text Model", systemImage: "text.bubble")
          }
        } label: {
          Label("Models", systemImage: "internaldrive")
        }
        DisclosureGroup(isExpanded: self.$showsDictation) {
          if self.showsDictation {
            DictationSettingsView(inline: true)
          }
        } label: {
          Label("Dictation", systemImage: "waveform")
        }
        DisclosureGroup(isExpanded: self.$showsAIActions) {
          if self.showsAIActions {
            LLMSettingsView(inline: true)
          }
        } label: {
          Label("Rewrite & Translate", systemImage: "sparkles")
        }
      }

      KeyboardSettingsView(selectedKind: self.keyboardKindBinding, inline: true)

      Section {
        DisclosureGroup(isExpanded: self.$showsStorage) {
          if self.showsStorage {
            DataAndStorageSettingsView(inline: true)
          }
        } label: {
          Label("History & Storage", systemImage: "externaldrive")
        }
        NavigationLink {
          AppLanguageListView()
        } label: {
          LabeledContent {
            Text(verbatim: nativeLanguageNames[self.appLanguage] ?? self.appLanguage)
              .foregroundStyle(.secondary)
          } label: {
            Label("App Language", systemImage: "globe")
          }
        }
        NavigationLink {
          SetupView()
        } label: {
          Label("Setup & Permissions", systemImage: "checkmark.shield")
        }
        NavigationLink {
          DiagnosticsView()
        } label: {
          Label("Diagnostics", systemImage: "stethoscope")
        }
        NavigationLink {
          HelpSettingsView()
        } label: {
          Label("Help", systemImage: "questionmark.circle")
        }
        LabeledContent("Version", value: self.versionDescription)
          .monospacedDigit()
          .textSelection(.enabled)
      } header: {
        Text("App")
      } footer: {
        HStack {
          Spacer(minLength: 0)
          Link("AltCanto Board · Source on GitHub",
               destination: URL(string: "https://github.com/Diddian/Altboard-Canto")!)
            .font(.footnote)
          Spacer(minLength: 0)
        }
      }
    }
    .navigationTitle("Settings")
    .navigationDestination(for: Route.self) { _ in SetupView() }
    .onAppear {
      self.showsLowStorageWarning = DiskSpace.isLow()
    }
  }
}


