import SwiftUI
import UIKit

struct HistoryListView: View {

  var body: some View {
    self.recordsList
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if self.editingRecordID == nil {
          HistoryKeyboardPracticeField()
            .frame(maxWidth: Self.maxContentWidth)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
        }
      }
      .navigationTitle("History")
      .onAppear { self.loadRecordsIfChanged() }
      .onChange(of: self.setupChecklist) { OnboardingRecordStore().forgetFinishedPostponements(self.setupChecklist) }
      .onChange(of: self.speechService.historySaveGeneration) {
        self.loadRecords()
      }
      .onChange(of: self.hasTextModel, initial: true) { if self.hasTextModel { self.isAIOfferClosed = true } }
  }

  private static let maxContentWidth: CGFloat = 680

  @EnvironmentObject private var playerService: AudioPlayerService
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @EnvironmentObject private var permissionService: PermissionService
  @AppStorage(SharedKey.hasCompletedOnboarding) private var hasCompletedOnboarding = false
  @AppStorage(SharedKey.hasUsableModel, store: UserDefaults(suiteName: AppGroup.identifier))
  private var hasUsableModel = false
  @AppStorage(SharedKey.hasUsableLLMModel, store: UserDefaults(suiteName: AppGroup.identifier))
  private var hasTextModel = false
  @AppStorage(AIButtonOffer.closedKey) private var isAIOfferClosed = false
  @State private var records = [HistoryRecord]()
  @State private var editingRecordID: UUID?
  @State private var loadedModificationDate: Date?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let store = HistoryStore.shared

  private var setupChecklist: SetupChecklist {
    SetupChecklist(permissions: self.permissionService, hasUsableModel: self.hasUsableModel)
  }

  private var showsSetupCard: Bool {
    self.hasCompletedOnboarding && !self.setupChecklist.isComplete
  }

  private var showsAIOffer: Bool {
    guard !self.showsSetupCard else { return false }
    return AIButtonOffer.isDue(
      isClosed: self.isAIOfferClosed,
      canRunModel: AIButtonOfferCard.variant.isSupportedOnCurrentDevice,
      hasTextModel: self.hasTextModel,
      isDictationLocked: SharedSettings().isDictationLocked,
    )
  }

  private var emptyState: some View {
    ContentUnavailableView {
      Label {
        Text("No recordings yet")
      } icon: {
        Image(systemName: "waveform")
          .accessibilityHidden(true)
      }
    } description: {
      Text("Your transcriptions will appear here.")
    }
  }

  private var privacyHeader: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "lock.fill")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color(uiColor: .label))
        .padding(9)
        .background(Color.teal.opacity(0.16), in: Circle())
        .accessibilityHidden(true)
      Text(
        """
        Your voice data never leaves your device — \
        everything is processed locally by a model you download once. \
        No servers, no tracking, no internet needed, open-source code. \
        Made to keep 100% of your data on your device.
        """
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(
      Color(uiColor: .secondarySystemGroupedBackground),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous),
    )
    .padding(.horizontal)
  }

  private var recordsList: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 12) {
          if self.showsSetupCard {
            SetupCardView(checklist: self.setupChecklist)
              .historyCard()
          }
          if self.showsAIOffer {
            AIButtonOfferCard {
              withAnimation(self.reduceMotion ? nil : .default) { self.isAIOfferClosed = true }
            }
            .historyCard()
          }
          if self.records.isEmpty, !self.showsSetupCard, !self.showsAIOffer {
            self.emptyState
              .historyCard()
          }
          ForEach(self.records) { record in
            HistoryRowView(
              record: record,
              onDelete: { self.deleteRecord(id: record.id) },
              onCorrection: { corrected in
                let saved = self.store.saveCorrectedTranscript(
                  id: record.id, corrected: corrected
                )
                if saved { self.loadRecords() }
                return saved
              },
              onEditingChanged: { editing in
                if editing {
                  self.editingRecordID = record.id
                } else if self.editingRecordID == record.id {
                  self.editingRecordID = nil
                }
              }
            )
            .historyCard()
          }
          self.privacyHeader
        }
        .frame(maxWidth: Self.maxContentWidth)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
      }
      .task(id: self.editingRecordID) {
        guard let id = self.editingRecordID else { return }
        await Task.yield()
        guard !Task.isCancelled, self.editingRecordID == id else { return }
        self.revealCorrection(using: proxy)
      }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
        self.revealCorrection(using: proxy)
      }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
        self.revealCorrection(using: proxy)
      }
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .scrollDismissesKeyboard(.interactively)
  }

  private func revealCorrection(using proxy: ScrollViewProxy) {
    guard let id = self.editingRecordID else { return }
    proxy.scrollTo(HistoryCorrectionAnchor(recordID: id), anchor: .bottom)
  }

  private func loadRecordsIfChanged() {
    guard self.store.historyModificationDate() != self.loadedModificationDate else { return }
    self.loadRecords()
  }

  private func loadRecords() {
    let modified = self.store.historyModificationDate()
    guard let records = try? self.store.readRecords() else { return }
    self.records = records
    if let id = self.editingRecordID, !records.contains(where: { $0.id == id }) {
      self.editingRecordID = nil
    }
    self.loadedModificationDate = modified
  }

  private func deleteRecord(id: UUID) {
    if self.editingRecordID == id { self.editingRecordID = nil }
    self.playerService.stop()
    self.store.deleteRecord(id: id)
    withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.35)) {
      self.records.removeAll { $0.id == id }
    }
  }

}

private struct HistoryKeyboardPracticeField: View {
  @EnvironmentObject private var speechService: SpeechRecognitionService
  @EnvironmentObject private var permissionService: PermissionService
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @FocusState private var isKeyboardTestFocused: Bool
  @State private var keyboardTestingText = ""
  @State private var practiceToken: String?
  @State private var isWaitingForPermission = false
  @State private var failure: LocalizedStringKey?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        TextField("Try your keyboard here", text: self.$keyboardTestingText, axis: .vertical)
          .font(.body)
          .lineLimit(1...(self.dynamicTypeSize.isAccessibilitySize ? 2 : 4))
          .frame(minHeight: 44, alignment: .leading)
          .focused(self.$isKeyboardTestFocused)
          .textInputAutocapitalization(.sentences)
          .accessibilityLabel("Keyboard test input")

        if !self.keyboardTestingText.isEmpty, self.practiceToken == nil {
          Button {
            self.isKeyboardTestFocused = false
            self.keyboardTestingText = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
              .foregroundStyle(.secondary)
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Close test keyboard and clear test text")
        }

        if self.practiceToken != nil, self.speechService.isStopping {
          ProgressView()
            .frame(width: 44, height: 44)
            .accessibilityLabel("Transcribing microphone test")
        } else {
          Button(action: self.microphoneTapped) {
            self.microphoneSurface
          }
          .buttonStyle(.plain)
          .disabled(self.isWaitingForPermission)
          .accessibilityLabel(self.practiceToken == nil
            ? Text("Test AltCanto microphone") : Text("Stop microphone test"))
        }
      }
      .padding(.leading, 12)
      .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

      if let failure = self.failure {
        Text(failure)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .padding(.leading, 12)
      }
    }
    .onChange(of: self.isKeyboardTestFocused) { _, focused in
      HistoryKeyboardTestSession.setFocused(focused && self.scenePhase == .active)
    }
    .onChange(of: self.scenePhase) { _, phase in
      HistoryKeyboardTestSession.setFocused(self.isKeyboardTestFocused && phase == .active)
      if phase == .background { self.endPractice() }
      if phase == .active { self.continueAfterPermission() }
    }
    .onChange(of: self.permissionService.microphoneState) { self.continueAfterPermission() }
    .onChange(of: self.speechService.historyPracticeResult) { _, result in
      guard let result, result.token == self.practiceToken else { return }
      self.practiceToken = nil
      self.speechService.clearHistoryPracticeResult(token: result.token)
      if let text = result.transcription, !text.isEmpty {
        self.keyboardTestingText += self.keyboardTestingText.isEmpty ? text : "\n" + text
      } else {
        self.failure = "No speech was transcribed. Try again."
      }
    }
    .onDisappear {
      self.isKeyboardTestFocused = false
      HistoryKeyboardTestSession.setFocused(false)
      self.endPractice()
    }
    .onboardingTextEntry(isActive: self.isKeyboardTestFocused, isKeyboardTest: true)
  }

  private var microphoneSurface: some View {
    Image(systemName: self.practiceToken == nil ? "mic.fill" : "stop.fill")
      .font(.body.weight(.medium))
      .foregroundStyle(self.practiceToken == nil ? Color.accentColor : Color.red)
      .frame(width: 44, height: 44)
      .contentShape(Circle())
      .modifier(HistoryMicrophoneGlass(
        reduceTransparency: self.reduceTransparency, reduceMotion: self.reduceMotion
      ))
  }

  private func microphoneTapped() {
    self.failure = nil
    if let token = self.practiceToken {
      Task { await self.speechService.stopHistoryPractice(token: token) }
      return
    }

    self.isKeyboardTestFocused = false
    self.permissionService.refreshMicrophoneState()
    switch self.permissionService.microphoneState {
    case .undetermined:
      self.isWaitingForPermission = true
      self.permissionService.requestMicrophonePermission()
    case .denied:
      self.failure = "Allow microphone access in Settings."
    case .granted:
      self.startPractice()
    }
  }

  private func continueAfterPermission() {
    guard self.isWaitingForPermission, self.scenePhase == .active else { return }
    switch self.permissionService.microphoneState {
    case .granted:
      self.isWaitingForPermission = false
      self.startPractice()
    case .denied:
      self.isWaitingForPermission = false
      self.failure = "Allow microphone access in Settings."
    case .undetermined:
      break
    }
  }

  private func startPractice() {
    switch self.speechService.startHistoryPractice() {
    case .recording(let token):
      self.practiceToken = token
    case .busy:
      self.failure = "Another recording or speech task is active."
    case .modelRequired:
      self.failure = "Choose an installed speech model to test the microphone."
    case .locked:
      self.failure = "Dictation is locked."
    case .unavailable:
      self.failure = "The microphone didn’t turn on. Try again."
    }
  }

  private func endPractice() {
    self.isWaitingForPermission = false
    guard let token = self.practiceToken else { return }
    self.practiceToken = nil
    self.speechService.cancelHistoryPractice(token: token)
    self.speechService.clearHistoryPracticeResult(token: token)
  }
}

extension View {
  fileprivate func historyCard() -> some View {
    self
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
      .background(Color(uiColor: .secondarySystemGroupedBackground),
                  in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .padding(.horizontal, 16)
  }
}


private struct HistoryMicrophoneGlass: ViewModifier {
  let reduceTransparency: Bool
  let reduceMotion: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26.0, *), !self.reduceTransparency {
      content.glassEffect(self.reduceMotion ? .regular : .regular.interactive(), in: .circle)
    } else {
      content.background(Color(uiColor: .tertiarySystemGroupedBackground), in: Circle())
    }
  }
}
