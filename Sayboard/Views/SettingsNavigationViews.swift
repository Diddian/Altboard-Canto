import SwiftUI

struct DictationOutputRow: View {
  var body: some View {
    LabeledContent {
      VoiceOutputLanguageMenu()
    } label: {
      Label("Output", systemImage: "character.bubble")
    }
  }
}

struct DictationSettingsView: View {
  var inline = false

  var body: some View {
    if self.inline {
      self.sections
    } else {
      Form {
        DictationOutputRow()
        self.sections
      }
      .navigationTitle("Dictation")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  @ViewBuilder
  private var sections: some View {
    self.liveRows
    self.sessionRows
    VoiceOutputSettingsView(inline: true)
    self.correctionsLink
  }

  private var correctionsLink: some View {
    NavigationLink {
      WordCorrectionsView()
    } label: {
      Label("Word Corrections", systemImage: "text.badge.checkmark")
    }
  }

  @ViewBuilder
  private var sessionRows: some View {
    Picker(selection: self.autoStopBinding) {
      ForEach(SessionAutoStopPolicy.allCases, id: \.self) { policy in
        Text(LocalizedStringKey(policy.displayNameKey)).tag(policy)
      }
    } label: {
      Label("Auto-Stop", systemImage: "timer")
    }
  }

  @ViewBuilder
  private var liveRows: some View {
    Toggle(isOn: self.liveBinding) {
      Label {
        Text("Live Dictation Preview", tableName: "VoiceSession")
      } icon: {
        Image(systemName: "waveform")
      }
    }
  }

  private var liveBinding: Binding<Bool> {
    Binding(get: { self.experimentalLiveEnabled }, set: { enabled in
      guard self.experimentalLiveEnabled != enabled else { return }
      self.experimentalLiveEnabled = enabled
      SharedSettings().experimentalLiveDictationEnabled = enabled
      SharedSettings().synchronize()
      FeatureDiagnostics.record(.liveDictation, enabled ? .selected : .stopped)
    })
  }

  private var autoStopBinding: Binding<SessionAutoStopPolicy> {
    Binding(get: { self.selectedAutoStopPolicy }, set: { policy in
      guard self.selectedAutoStopPolicy != policy else { return }
      self.selectedAutoStopPolicy = policy
      SharedSettings().sessionAutoStopPolicy = policy
      if self.speechService.isSessionActive { self.speechService.session.updateTimeout() }
    })
  }

  @EnvironmentObject private var speechService: SpeechRecognitionService
  @State private var selectedAutoStopPolicy = SharedSettings().sessionAutoStopPolicy
  @State private var experimentalLiveEnabled = SharedSettings().experimentalLiveDictationEnabled
}

struct ActiveSessionToggle: View {
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @State private var activationError: String?

  var body: some View {
    Toggle(isOn: self.sessionBinding) {
      Label("Active Session", systemImage: "mic")
    }
    .accessibilityHint(Text("Enable once, then dictate from the keyboard. The orange system indicator stays on while voice is ready.",
                            tableName: "VoiceSession"))
    .alert("Active Session Unavailable", isPresented: Binding(
      get: { self.activationError != nil },
      set: { if !$0 { self.activationError = nil } }
    )) {
      Button("OK", role: .cancel) { self.activationError = nil }
    } message: {
      Text(self.activationError ?? "Check microphone access and try again.")
    }
  }

  private var sessionBinding: Binding<Bool> {
    Binding(
      get: { self.speechService.isSessionActive },
      set: { enabled in
        if enabled {
          do {
            try self.speechService.session.startSession()
          } catch {
            FeatureDiagnostics.record(.speech, .failed)
            self.activationError = error.localizedDescription
          }
        } else {
          self.speechService.session.endSession()
        }
      }
    )
  }
}

struct HelpSettingsView: View {
  var body: some View {
    Form {
      FeedbackSection()
    }
    .navigationTitle("Help")
    .navigationBarTitleDisplayMode(.inline)
  }
}

