import SwiftUI
import NaturalLanguage

struct ConversationView: View {
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @ObservedObject private var conversation = ConversationCoordinator.shared
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var visitorOutput = VoiceOutputTarget.german
  @State private var myOutput = VoiceOutputTarget.cantonese
  @State private var visitorCode = "de"
  @State private var myCode = "yue"
  @State private var showingDiscard = false
  @State private var cleanupEnabled = true

  private var liveLanguage: String? {
    let text = self.conversation.liveSource
    guard text.count >= 12 else {
      return ConversationTurnPolicy.sourceLanguage(for: text, detected: nil)
    }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    return ConversationTurnPolicy.sourceLanguage(for: text, detected: recognizer.dominantLanguage?.rawValue)
  }

  var body: some View {
    GeometryReader { geometry in
      let panelHeight = max(160, (geometry.size.height - 12) / 2)
      VStack(spacing: 12) {
        self.panel(side: .other)
          .frame(height: panelHeight)
          .rotationEffect(.degrees(180))
        self.panel(side: .me)
          .frame(height: panelHeight)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .overlay(alignment: .bottomTrailing) {
        self.conversationOptions
          .padding(.trailing, 20)
          .padding(.bottom, 12)
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .onAppear { self.conversation.prepareLivePreview(using: self.speechService) }
    .confirmationDialog(
      "Discard unsaved conversation?",
      isPresented: self.$showingDiscard,
      titleVisibility: .visible
    ) {
      Button("Discard Audio & Transcripts", role: .destructive) {
        self.conversation.discardDraft()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Only the current unsaved conversation draft will be deleted.")
    }
  }

  private var conversationOptions: some View {
    Menu {
      Toggle("Clean Up Speech After Recording", isOn: self.$cleanupEnabled)
        .disabled(self.conversation.recordingSide != nil || self.conversation.processing)
      if let last = self.conversation.turns.last, last.needsRetry || last.status == .translated {
        Button(last.status == .translated ? "Retranslate Last Turn" : "Retry Last Turn",
               systemImage: "arrow.clockwise") {
          Task { await self.conversation.retry(last.id, using: self.speechService) }
        }.disabled(self.conversation.processing || self.conversation.recordingSide != nil)
      }
      if self.conversation.draftNeedsSave {
        Button("Retry Saving Conversation", systemImage: "arrow.clockwise") {
          self.conversation.retrySavingDraft()
        }
        .disabled(self.conversation.processing || self.conversation.recordingSide != nil)
      }
      Button("Save as Meeting", systemImage: "square.and.arrow.down") {
        _ = self.conversation.saveAsMeeting()
      }
      .disabled(self.conversation.turns.isEmpty
        || self.conversation.recordingSide != nil || self.conversation.processing)
      Button("Discard Conversation", systemImage: "trash", role: .destructive) {
        self.showingDiscard = true
      }
      .disabled(self.conversation.turns.isEmpty
        || self.conversation.recordingSide != nil || self.conversation.processing)
    } label: {
      Image(systemName: "ellipsis")
        .font(.body.weight(.semibold))
        .hostCircularControl()
    }
    .accessibilityLabel("Conversation options")
  }

  private func panel(side: ConversationSpeaker) -> some View {
    let activeSpeaker = self.conversation.recordingSide
    let isSpeaking = activeSpeaker == side
    let live = activeSpeaker != nil
    let recent = self.conversation.turns.last
    let speakerOwnsLastTurn = recent?.speaker == side
    let showsOriginalLanguage = speakerOwnsLastTurn || recent?.targetCode == ""
    let target = side == .other ? self.visitorOutput : self.myOutput
    let isReceiver = recent != nil && !speakerOwnsLastTurn
    let showingLiveSource = live || (self.conversation.processing && recent?.sourceText.isEmpty == true
      && !self.conversation.liveSource.isEmpty)
    let liveLanguage = showingLiveSource ? self.liveLanguage : nil
    let presentedLanguage = ConversationTurnPolicy.presentationLanguage(
      turn: recent, receiver: isReceiver, showingLiveSource: showingLiveSource, liveLanguage: liveLanguage
    )
    let displayText: String
    if live {
      displayText = self.conversation.liveSource.isEmpty
        ? self.localeText(self.conversation.livePreviewUnavailable ? "liveUnavailable" : "listening", target: target)
        : self.visibleSource(self.conversation.liveSource, detectedLanguage: liveLanguage)
    } else if self.conversation.processing,
              let recent, recent.sourceText.isEmpty,
              !self.conversation.liveSource.isEmpty {
      displayText = self.visibleSource(
        self.conversation.liveSource, detectedLanguage: liveLanguage
      )
    } else if let recent {
      if showsOriginalLanguage {
        let source = recent.cleanedSourceText ?? recent.sourceText
        if source.isEmpty {
          let key = recent.status == .noSpeech ? "noSpeech"
            : (self.conversation.processing ? "recognizing" : "recognitionFailed")
          displayText = self.localeText(key, target: target)
        } else {
          displayText = self.visibleSource(source, detectedLanguage: recent.detectedLanguageCode)
        }
      } else if recent.sourceText.isEmpty && !self.conversation.processing {
        displayText = self.localeText(recent.status == .noSpeech ? "noSpeech" : "recognitionFailed", target: target)
      } else {
        displayText = recent.translatedText ?? (
          self.conversation.processing ? self.localeText("preparing", target: target) :
            self.localeText("unavailable", target: target)
        )
      }
    } else {
      displayText = self.localeText("tap", target: target)
    }

    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text(self.localeText(side == .other ? "other" : "you", target: target))
          .font(.headline)
        Spacer(minLength: 8)
        if let presentedLanguage, !presentedLanguage.code.isEmpty {
          Text(self.nativeLanguageName(presentedLanguage.code))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityLabel(self.localeText(presentedLanguage.isTranslation ? "translation" : "detected", target: target)
              + ": " + self.nativeLanguageName(presentedLanguage.code))
        }
        if target != .original {
          Image(systemName: "arrow.left.arrow.right")
            .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        self.targetPicker(side: side)
      }

      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          Text(self.localeText(live ? "live" :
            (showingLiveSource || showsOriginalLanguage ? "transcript" : "translation"), target: target))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(displayText)
            .font(.title2)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      if !live, speakerOwnsLastTurn || (recent == nil && side == .me) {
        if self.conversation.draftNeedsSave && !self.conversation.processing {
          Label("Draft save failed. Keep the app open and retry saving the conversation.",
                systemImage: "exclamationmark.triangle")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        if let recent, recent.audioIncomplete == true || recent.recordingInterrupted == true
          || recent.transcriptionIncomplete == true {
          Text(recent.audioIncomplete == true ? "Audio incomplete. Any available recording and transcript are retained."
            : recent.transcriptionIncomplete == true ? "Transcript may be incomplete. Available recording is retained."
            : "Recording interrupted. Available recording is retained.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
        }
      }
      if live && self.conversation.livePreviewUnavailable {
        Text(self.localeText("afterStop", target: target))
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .center)
      } else if isReceiver && self.conversation.status.hasPrefix("Previous translation retained") {
        Text(self.conversation.status)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .center)
      } else if let recent, isReceiver, recent.status == .translationFailed {
        Text(self.localeText("unavailable", target: target))
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .center)
      }
      HStack {
        Spacer(minLength: 0)
        self.recordButton(
          side: side, recording: isSpeaking,
          working: self.conversation.processing && speakerOwnsLastTurn
        )
        Spacer(minLength: 0)
      }
    }
    .padding(14)
    .background(Color(uiColor: .secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .padding(.horizontal, 12)
  }

  private func recordButton(
    side: ConversationSpeaker, recording: Bool, working: Bool
  ) -> some View {
    Button {
      if recording {
        Task { await self.conversation.stop(using: self.speechService) }
      } else {
        self.conversation.start(side, using: self.speechService,
          options: self.output(for: side))
      }
    } label: {
      HostRecordingControlLabel(recording: recording, working: working)
    }
    .buttonStyle(.plain)
    .disabled(self.conversation.processing ||
      (self.conversation.recordingSide != nil && !recording) ||
      !ConversationTurnPolicy.validOutput(
        target: self.output(for: side).target,
        custom: self.output(for: side).customLanguage
      ))
    .accessibilityLabel(recording ? "Stop " + side.title + " recording"
      : "Record " + side.title + " speaking")
    .accessibilityValue(working ? Text("Processing") : Text(""))
  }

  @ViewBuilder
  private func targetPicker(side: ConversationSpeaker) -> some View {
    let binding: Binding<VoiceOutputTarget> =
      side == .other ? self.$visitorOutput : self.$myOutput
    Picker("Translate next", selection: binding) {
      Text("粵").tag(VoiceOutputTarget.cantonese)
      Text("EN").tag(VoiceOutputTarget.english)
      Text("DE").tag(VoiceOutputTarget.german)
      Text("繁").tag(VoiceOutputTarget.traditionalChinese)
      Text("Other").tag(VoiceOutputTarget.custom)
      Text("Original Language").tag(VoiceOutputTarget.original)
    }
    .pickerStyle(.menu)
    .disabled(self.conversation.recordingSide != nil || self.conversation.processing)
    if (side == .other ? self.visitorOutput : self.myOutput) == .custom {
      TextField("Language", text: side == .other ? self.$visitorCode : self.$myCode)
        .font(.caption)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .frame(width: 58)
        .accessibilityLabel("Translation target language code")
        .disabled(self.conversation.recordingSide != nil || self.conversation.processing)
    }
  }

  private func visibleSource(_ source: String, detectedLanguage: String?) -> String {
    // The target selector is for the next turn. It cannot change the
    // displayed original script of speech that was already recognized.
    return CantoneseOutput.translationSource(
      source, knownCantonese: nil, detectedLanguage: detectedLanguage
    ).text
  }

  private func nativeLanguageName(_ code: String) -> String {
    if code.isEmpty { return "Auto" }
    return SpeechLanguageNames.name(for: code)
  }

  private func localeText(_ key: String, target: VoiceOutputTarget) -> String {
    let language = target == .custom ?
      (self.visitorOutput == .custom ? self.visitorCode : self.myCode) : ""
    let code = switch target {
      case .cantonese: "yue"
      case .traditionalChinese: "zh"
      case .german: "de"
      case .english, .original: "en"
      case .custom: language
    }
    switch code {
    case "yue", "zh":
      switch key {
      case "other": return "對方"
      case "you": return "我"
      case "original": return "原文"
      case "live": return "即時語音轉文字"
      case "transcript": return "逐字稿"
      case "translation": return "翻譯"
      case "listening": return "錄音中，等候第一段文字…"
      case "liveUnavailable": return "錄音中，暫時未能即時辨識"
      case "recognizing": return "正在辨識語音…"
      case "noSpeech": return "未偵測到語音。"
      case "recognitionFailed": return "未有逐字稿。可以重試可用錄音。"
      case "preparing": return "正在翻譯…"
      case "unavailable": return "暫時譯唔到，可以撳重試。"
      case "tap": return "撳咪高峰開始錄音"
      case "detected": return "辨識語言"
      case "afterStop": return "錄音仍會保存；停止後產生逐字稿。"
      case "cleanupHint": return self.cleanupEnabled ? "錄音後會整理逐字稿。" : "錄音後唔會整理原文。"
      case "ready": return "翻譯完成"
      case "pending": return "處理中…"
      case "retry": return "重試"
      default: return key
      }
    case "de":
      switch key {
      case "other": return "Gegenüber"
      case "you": return "Ich"
      case "original": return "Originalsprache"
      case "live": return "Live-Transkription"
      case "transcript": return "Transkript"
      case "translation": return "Übersetzung"
      case "listening": return "Aufnahme läuft. Warte auf den ersten Text…"
      case "liveUnavailable": return "Aufnahme läuft. Live-Text nicht verfügbar."
      case "recognizing": return "Sprache wird erkannt…"
      case "noSpeech": return "Keine Sprache erkannt."
      case "recognitionFailed": return "Kein Transkript. Verfügbare Aufnahme erneut versuchen."
      case "preparing": return "Übersetzung wird vorbereitet…"
      case "unavailable": return "Übersetzung nicht verfügbar. Erneut versuchen."
      case "tap": return "Zum Starten auf das Mikrofon tippen."
      case "detected": return "Erkannte Sprache"
      case "afterStop": return "Audio bleibt gespeichert. Transkript nach Stopp."
      case "cleanupHint": return self.cleanupEnabled ? "Transkript wird nach der Aufnahme bereinigt." : "Keine Textkorrektur nach der Aufnahme."
      case "ready": return "Übersetzung bereit"
      case "pending": return "Wird verarbeitet…"
      case "retry": return "Erneut"
      default: return key
      }
    default:
      switch key {
      case "other": return "Other person"
      case "you": return "You"
      case "original": return "Original Language"
      case "live": return "Live Transcription"
      case "transcript": return "Transcript"
      case "translation": return "Translation"
      case "listening": return "Recording · waiting for first words…"
      case "liveUnavailable": return "Recording · live text unavailable"
      case "recognizing": return "Recognizing speech…"
      case "noSpeech": return "No speech detected."
      case "recognitionFailed": return "No transcript. Retry available recording."
      case "preparing": return "Preparing translation…"
      case "unavailable": return "Translation unavailable. Retry the saved turn."
      case "tap": return "Tap the microphone to begin."
      case "detected": return "Detected language"
      case "afterStop": return "Audio is saved; transcript will appear after Stop."
      case "cleanupHint": return self.cleanupEnabled ? "Transcript will be cleaned up after recording." : "Transcript cleanup is off."
      case "ready": return "Translation ready"
      case "pending": return "Processing…"
      case "retry": return "Retry"
      default: return key
      }
    }
  }

  private func output(for speaker: ConversationSpeaker) -> VoiceOutputConfiguration {
    let target = speaker == .me ? self.visitorOutput : self.myOutput
    let code = speaker == .me ? self.visitorCode : self.myCode
    return VoiceOutputConfiguration(
      cleanupEnabled: self.cleanupEnabled,
      target: target,
      register: .faithful,
      customLanguage: target == .custom ? code : ""
    )
  }
}

