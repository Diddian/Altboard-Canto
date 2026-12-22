import SwiftUI

struct HistoryListView: View {

  var body: some View {
    self.recordsList
      .safeAreaInset(edge: .bottom, spacing: 0) {
        self.keyboardTestingField
      }
      .navigationTitle("History")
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
  @State private var loadedModificationDate: Date?
  @State private var keyboardTestingText = ""
  @FocusState private var isKeyboardTestFocused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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

  private var keyboardTestingField: some View {
    VStack(alignment: .leading, spacing: 5) {
      if !self.dynamicTypeSize.isAccessibilitySize {
        Label("Keyboard", systemImage: "keyboard")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }

      HStack(spacing: 8) {
        TextField("Try your keyboard here", text: self.$keyboardTestingText, axis: .vertical)
          .font(.body)
          .lineLimit(1...(self.dynamicTypeSize.isAccessibilitySize ? 2 : 4))
          .frame(minHeight: 44, alignment: .leading)
          .focused(self.$isKeyboardTestFocused)
          .textInputAutocapitalization(.sentences)
          .accessibilityLabel("Keyboard test input")

        Button {
          self.isKeyboardTestFocused = false
          self.keyboardTestingText = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.title3)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close test keyboard and clear test text")
      }
      .padding(.leading, 14)
      .padding(.trailing, 4)
      .padding(.vertical, 4)
      .background {
        self.keyboardTestFieldSurface
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .frame(maxWidth: Self.maxContentWidth)
    .frame(maxWidth: .infinity)
    .background {
      Color(uiColor: .systemGroupedBackground)
        .ignoresSafeArea(edges: .bottom)
    }
    .overlay(alignment: .top) { Divider() }
  }

  private var keyboardTestFieldSurface: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return shape
      .fill(Color(uiColor: .secondarySystemGroupedBackground))
      .overlay {
        shape.strokeBorder(
          self.isKeyboardTestFocused ? Color.accentColor : Color(uiColor: .separator),
          lineWidth: self.isKeyboardTestFocused || self.contrast == .increased ? 2 : 1,
        )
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
    withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.35)) {
      self.records.removeAll { $0.id == id }
    }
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
