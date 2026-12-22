import SwiftUI

struct HistoryListView: View {

  var body: some View {
    self.recordsList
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
