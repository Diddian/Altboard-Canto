import SwiftUI

struct HistoryListView: View {

  var body: some View {
    self.recordsList
      .safeAreaInset(edge: .bottom, spacing: 0) {
        self.keyboardTestingField
      }
      .navigationTitle("History")
      .navigationBarTitleDisplayMode(.inline)
      .onAppear {
        self.loadRecordsIfChanged()
        HistoryKeyboardTestSession.setFocused(self.isKeyboardTestFocused && self.scenePhase == .active)
      }
      .onDisappear {
        self.isKeyboardTestFocused = false
        HistoryKeyboardTestSession.setFocused(false)
      }
      .onChange(of: self.isKeyboardTestFocused) { _, focused in
        HistoryKeyboardTestSession.setFocused(focused && self.scenePhase == .active)
      }
      .onChange(of: self.scenePhase) { _, phase in
        HistoryKeyboardTestSession.setFocused(self.isKeyboardTestFocused && phase == .active)
      }
      .onChange(of: self.setupChecklist) { OnboardingRecordStore().forgetFinishedPostponements(self.setupChecklist) }
      .onChange(of: self.speechService.historySaveGeneration) {
        self.loadRecords()
      }
      .onChange(of: self.hasTextModel, initial: true) { if self.hasTextModel { self.isAIOfferClosed = true } }
  }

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
  @State private var loadedModificationDate: Date?
  @State private var keyboardTestingText = ""
  @FocusState private var isKeyboardTestFocused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
    VStack(alignment: .leading, spacing: 9) {
      Label {
        Text("No recordings yet")
          .font(.headline)
      } icon: {
        Image(systemName: "waveform")
          .accessibilityHidden(true)
      }
      Text("Your transcriptions will appear here.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(20)
    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    .padding(.horizontal, 16)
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

  private var keyboardTestingField: some View {
    VStack(alignment: .leading, spacing: 6) {
      if !self.dynamicTypeSize.isAccessibilitySize {
        Label("Keyboard", systemImage: "keyboard")
          .font(.caption.weight(.semibold).monospaced())
          .foregroundStyle(CompanionInstrument.accent)
          .accessibilityHidden(true)
          .padding(.leading, 5)
      }
      HStack(spacing: 8) {
        TextField(
          "Try your keyboard here",
          text: self.$keyboardTestingText,
          prompt: Text("Try your keyboard here").foregroundStyle(CompanionInstrument.mutedInk),
          axis: .vertical,
        )
        .font(.body)
        .foregroundStyle(CompanionInstrument.ink)
        .tint(CompanionInstrument.accent)
        .lineLimit(1...(self.dynamicTypeSize.isAccessibilitySize ? 2 : 4))
        .frame(minHeight: 44, alignment: .leading)
        .focused(self.$isKeyboardTestFocused)
        .textInputAutocapitalization(.sentences)
        .accessibilityLabel("Keyboard test input")

        Button {
          self.isKeyboardTestFocused = false
          self.keyboardTestingText = ""
        } label: {
          Image(systemName: "xmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(CompanionInstrument.ink)
            .frame(width: 44, height: 44)
            .background(CompanionInstrument.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close test keyboard and clear test text")
      }
      .padding(.leading, 12)
      .padding(.trailing, 5)
      .padding(.vertical, 5)
      .background {
        CompanionInstrument.editorSurface(
          isFocused: self.isKeyboardTestFocused,
          increaseContrast: self.contrast == .increased,
        )
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background {
      CompanionInstrument.chassis.ignoresSafeArea(edges: .bottom)
    }
  }

  private var recordsList: some View {
    ScrollView {
      LazyVStack(spacing: 12) {
        if self.showsSetupCard {
          SetupCardView(checklist: self.setupChecklist)
            .historyCard()
        }
        if self.showsAIOffer {
          AIButtonOfferCard {
            withAnimation { self.isAIOfferClosed = true }
          }
          .historyCard()
        }
        CompanionInstrumentHeader(
          eyebrow: "History",
          title: Text(verbatim: "AltCanto Board"),
          symbol: "waveform",
        )
        .padding(.horizontal, 16)

        if self.records.isEmpty, !self.showsSetupCard, !self.showsAIOffer {
          self.emptyState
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
            }
          )
          .historyCard()
        }
        self.privacyHeader
      }
      .frame(maxWidth: 680)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .scrollDismissesKeyboard(.interactively)
    .simultaneousGesture(
      TapGesture().onEnded {
        if self.isKeyboardTestFocused { self.isKeyboardTestFocused = false }
      }
    )
  }

  private func loadRecordsIfChanged() {
    guard self.store.historyModificationDate() != self.loadedModificationDate else { return }
    self.loadRecords()
  }

  private func loadRecords() {
    let modified = self.store.historyModificationDate()
    guard let records = try? self.store.readRecords() else { return }
    self.records = records
    self.loadedModificationDate = modified
  }

  private func deleteRecord(id: UUID) {
    self.playerService.stop()
    self.store.deleteRecord(id: id)
    withAnimation(.easeInOut(duration: 0.35)) {
      self.records.removeAll { $0.id == id }
    }
  }

}

extension View {
  fileprivate func historyCard() -> some View {
    self
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
      .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
      .padding(.horizontal, 16)
  }
}
