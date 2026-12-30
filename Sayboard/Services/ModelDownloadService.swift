
import Combine
import Foundation

@MainActor
final class ModelDownloadService: ObservableObject {

  init() {
    self.migrateFromHuggingFaceIfNeeded()
    self.verifyExistingModels()
    self.subscribeToDownloadEvents()
  }

  static let downloadProgressCeiling = 0.95


  @Published var variantStates = [ModelVariant: ModelDownloadState]()
  // Disk availability remains usable for on-demand microphone initialization;
  // an operation failure must not make verified installed files disappear.
  @Published private(set) var installedVariants = Set<ModelVariant>()
  @Published private(set) var selectionNotice: LocalizedStringResource?
  private var selectionFallbackTarget: ModelVariant?
  @Published var selectedVariant: ModelVariant = SharedSettings().selectedVariant

  weak var modelLoader: (any ModelLoading)?

  var cachedManifest: ModelManifest?

  var eventCancellable: AnyCancellable?
  var enqueueTasks = [ModelVariant: Task<Void, Never>]()
  var enqueueGenerations = [ModelVariant: UUID]()

  var hasUsableModel: Bool {
    self.isDownloaded(SharedSettings().selectedVariant)
  }

  var activeModelFolderURL: URL? {
    let selected = SharedSettings().selectedVariant
    return self.modelFolderURL(for: selected)
  }

  var downloadedVariants: Set<ModelVariant> {
    self.installedVariants
  }

  func state(for variant: ModelVariant) -> ModelDownloadState {
    self.variantStates[variant] ?? .notDownloaded
  }

  func isDownloaded(_ variant: ModelVariant) -> Bool {
    self.installedVariants.contains(variant)
  }

  @discardableResult
  func selectVariant(_ variant: ModelVariant) -> Bool {
    guard self.modelLoader?.isModelInUse != true,
          !SharedSettings().isLLMProcessing,
          !MeetingRecordingCoordinator.shared.isRecording,
          !MeetingRecordingCoordinator.shared.isFinalizing,
          ConversationCoordinator.shared.recordingSide == nil,
          !ConversationCoordinator.shared.processing,
          !SharedSettings().isRecording else {
      FeatureDiagnostics.record(.speechModel, .blocked)
      self.selectionNotice = "Finish your current voice or text operation before switching models."
      return false
    }
    guard self.isDownloaded(variant) else {
      self.selectionNotice = "Install the speech model before selecting it."
      return false
    }
    self.selectionFallbackTarget = nil
    self.selectionNotice = nil
    FeatureDiagnostics.record(.speechModel, .selected)
    let settings = SharedSettings()
    settings.selectedVariant = variant
    settings.setPreferredLanguages(
      SpeechModelRecommendation.preferredLanguages(for: variant, from: settings.preferredSpokenLanguages),
      for: variant
    )
    if self.selectedVariant != variant { self.selectedVariant = variant }
    self.syncHasUsableModel()
    return true
  }

  func setInstalled(_ variant: ModelVariant, present: Bool) {
    var next = self.installedVariants
    if present { next.insert(variant) } else { next.remove(variant) }
    if next != self.installedVariants { self.installedVariants = next }
    self.syncHasUsableModel()
  }

  func recognizerDidLoad(_ variant: ModelVariant) {
    // Successful ordinary on-demand use clears an earlier initialization
    // notice, but never completes a separate download generation.
    if self.isDownloaded(variant), case .error = self.state(for: variant) {
      self.variantStates[variant] = .downloaded
      self.selectionNotice = nil
    }
  }

  /// Roll back once to the previous verified installation. The app observer
  /// owns engine reload, not this presentation/storage owner.
  func restoreSelectionAfterFailedLoad(attempted: ModelVariant, previous: ModelVariant) {
    guard self.selectedVariant == attempted else { return }
    let present = ModelStorageManager.isDownloaded(attempted)
    self.setInstalled(attempted, present: present)
    self.variantStates[attempted] = .error(message: present
      ? "Model installed but failed to initialize. Tap Retry." : "Model files are missing or invalid. Tap Retry.")
    self.selectionNotice = "Could not initialize the selected speech model."
    guard previous != attempted, self.isDownloaded(previous),
          self.selectionFallbackTarget != attempted else { return }
    self.selectionFallbackTarget = previous
    let settings = SharedSettings()
    settings.selectedVariant = previous
    settings.setPreferredLanguages(
      SpeechModelRecommendation.preferredLanguages(for: previous, from: settings.preferredSpokenLanguages),
      for: previous
    )
    self.selectedVariant = previous
    self.syncHasUsableModel()
  }

  func modelFolderURL(for variant: ModelVariant) -> URL? {
    let dir = ModelStorageManager.directory(for: variant)
    guard ModelStorageManager.isDownloaded(variant) else { return nil }

    let fm = FileManager.default
    if variant == .qwen3ASR17BCantoneseHK {
      return HKCantoneseGGUFModelBundle.locate(in: dir)
    }
    if variant.engine == .qwen3 {
      return Qwen3ModelBundle.locate(in: dir)
    }
    if variant.engine == .senseVoice {
      return SenseVoiceModelBundle.locate(in: dir)
    }
    let targetExtension = variant.engine == .moonshine ? "ort" : "mlmodelc"

    if
      let directContents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil),
      directContents.contains(where: { $0.pathExtension == targetExtension })
    {
      return dir
    }

    guard
      let contents = try? fm.contentsOfDirectory(
        at: dir,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: .skipsHiddenFiles,
      )
    else {
      return nil
    }

    for subdir in contents {
      let isDir = (try? subdir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
      guard isDir else { continue }
      if
        let innerContents = try? fm.contentsOfDirectory(at: subdir, includingPropertiesForKeys: nil),
        innerContents.contains(where: { $0.pathExtension == targetExtension })
      {
        return subdir
      }
    }

    return nil
  }

  func verifyExistingModels() {
    var states = self.variantStates
    let installed = Set(ModelVariant.allCases.filter { ModelStorageManager.isDownloaded($0) })
    if self.installedVariants != installed { self.installedVariants = installed }
    for variant in ModelVariant.allCases {
      switch states[variant] {
      case .downloading, .error:
        continue
      case .downloaded, .notDownloaded, .none:
        break
      }

      if installed.contains(variant) {
        states[variant] = .downloaded
      } else if BackgroundDownloadManager.shared.hasActiveDownload(variantRawValue: variant.rawValue, downloadType: .stt) {
        states[variant] = .downloading(progress: 0)
      } else {
        states[variant] = .notDownloaded
      }
    }
    if states != self.variantStates { self.variantStates = states }
    self.ensureValidSelection()
    self.syncHasUsableModel()
  }

  func ensureValidSelection() {
    guard self.modelLoader?.isModelInUse != true, !SharedSettings().isRecording else { return }
    let settings = SharedSettings()
    let current = settings.selectedVariant
    guard !self.isDownloaded(current) else {
      if self.selectedVariant != current { self.selectedVariant = current }
      return
    }
    if current == .parakeetV3, settings.parakeetV3NeedsRedownload {
      if self.selectedVariant != current { self.selectedVariant = current }
      return
    }
    if let downloaded = ModelVariant.allCases.first(where: { isDownloaded($0) }) {
      settings.selectedVariant = downloaded
      self.selectedVariant = downloaded
    }
  }

  func startDownload(variant: ModelVariant) {
    guard self.modelLoader?.isModelInUse != true,
          !SharedSettings().isLLMProcessing,
          !MeetingRecordingCoordinator.shared.isRecording,
          !MeetingRecordingCoordinator.shared.isFinalizing,
          ConversationCoordinator.shared.recordingSide == nil,
          !ConversationCoordinator.shared.processing,
          !SharedSettings().isRecording else {
      FeatureDiagnostics.record(.speechModel, .blocked)
      self.variantStates[variant] = .error(message: "Stop recording before downloading a speech model.")
      return
    }
    guard self.enqueueTasks[variant] == nil else { return }
    guard
      !BackgroundDownloadManager.shared.hasActiveDownload(
        variantRawValue: variant.rawValue,
        downloadType: .stt,
      )
    else { return }

    let settings = SharedSettings()
    var variants = settings.downloadInProgressVariants
    variants.insert(variant)
    settings.downloadInProgressVariants = variants
    settings.downloadStartedAt = Date()

    self.variantStates[variant] = .downloading(progress: 0)
    FeatureDiagnostics.record(.speechModel, .queued)

    let generation = UUID()
    self.enqueueGenerations[variant] = generation
    self.enqueueTasks[variant] = Task {
      if ModelStorageManager.isDownloaded(variant) {
        let modelReady = await self.loadModelAfterDownload(variant: variant)
        guard !Task.isCancelled, self.enqueueGenerations[variant] == generation else { return }
        self.enqueueTasks[variant] = nil
        self.enqueueGenerations[variant] = nil
        self.removeVariantFromPersistence(variant)
        if modelReady {
          self.variantStates[variant] = .downloaded
          self.autoSelectIfNeeded(variant: variant)
        }
      } else {
        await self.enqueueDownload(variant: variant, generation: generation)
      }
    }
  }

  func cancelDownload(variant: ModelVariant) {
    FeatureDiagnostics.record(.speechModel, .cancelled)
    self.enqueueGenerations[variant] = nil
    self.enqueueTasks[variant]?.cancel()
    self.enqueueTasks[variant] = nil

    BackgroundDownloadManager.shared.cancelDownload(
      variantRawValue: variant.rawValue,
      downloadType: .stt,
    )

    let retained = ModelStorageManager.isDownloaded(variant)
    self.setInstalled(variant, present: retained)
    if !retained { try? ModelStorageManager.delete(variant) }

    self.variantStates[variant] = retained ? .downloaded : .notDownloaded
    self.removeVariantFromPersistence(variant)
  }

  func deleteModel(variant: ModelVariant) {
    guard self.modelLoader?.isModelInUse != true,
          !SharedSettings().isLLMProcessing,
          !MeetingRecordingCoordinator.shared.isRecording,
          !MeetingRecordingCoordinator.shared.isFinalizing,
          ConversationCoordinator.shared.recordingSide == nil,
          !ConversationCoordinator.shared.processing,
          !SharedSettings().isRecording else {
      FeatureDiagnostics.record(.speechModel, .blocked)
      return
    }
    do {
      try ModelStorageManager.delete(variant)
      FeatureDiagnostics.record(.speechModel, .deleted)
    } catch {
      FeatureDiagnostics.record(.speechModel, .failed)
      let name = variant.rawValue
      DiagnosticLog.write("models: DELETE FAILED \(name): \(error)")
      let retained = ModelStorageManager.isDownloaded(variant)
      self.setInstalled(variant, present: retained)
      if retained {
        self.selectionNotice = "Could not remove the speech model. Try again."
        return
      }
    }

    self.setInstalled(variant, present: false)
    self.variantStates[variant] = .notDownloaded

    let settings = SharedSettings()
    if settings.selectedVariant == variant {
      let otherDownloaded = ModelVariant.allCases.first {
        $0 != variant && self.isDownloaded($0)
      }
      if let other = otherDownloaded {
        settings.selectedVariant = other
        self.selectedVariant = other
      }
    }
    self.syncHasUsableModel()
  }

  func dismissError(variant: ModelVariant) {
    self.variantStates[variant] = .notDownloaded
  }

  func resumeInterruptedDownloadIfNeeded() {
    guard AppGroup.sharedDefaults?.bool(forKey: BackgroundDownloadManager.recoveryNoticeKey) != true
    else { return }
    let settings = SharedSettings()
    let interrupted = settings.downloadInProgressVariants
    guard !interrupted.isEmpty else { return }

    for variant in interrupted {
      if
        BackgroundDownloadManager.shared.hasActiveDownload(
          variantRawValue: variant.rawValue,
          downloadType: .stt,
        )
      {
        continue
      }
      self.removeVariantFromPersistence(variant)
      self.startDownload(variant: variant)
    }
  }

  func checkForInterruptedDownloadOnLaunch() {
    let settings = SharedSettings()
    let interrupted = settings.downloadInProgressVariants
    guard !interrupted.isEmpty else { return }

    let message: LocalizedStringResource = "Download was interrupted. Tap Retry to continue."
    for variant in interrupted {
      guard self.state(for: variant) != .downloaded else {
        continue
      }
      if
        BackgroundDownloadManager.shared.hasActiveDownload(
          variantRawValue: variant.rawValue,
          downloadType: .stt,
        )
      {
        continue
      }
      self.variantStates[variant] = .error(message: message)
    }
    self.clearDownloadPersistence()
    self.syncHasUsableModel()
  }

  func autoSelectIfNeeded(variant: ModelVariant) {
    guard self.modelLoader?.isModelInUse != true, !SharedSettings().isRecording else { return }
    let settings = SharedSettings()
    if !self.isDownloaded(settings.selectedVariant) {
      settings.selectedVariant = variant
      self.selectedVariant = variant
    }
    self.syncHasUsableModel()
  }

  func syncHasUsableModel() {
    let usable = self.hasUsableModel
    let settings = SharedSettings()
    if settings.hasUsableModel != usable { settings.hasUsableModel = usable }
  }

  func resetToNotDownloaded(variant: ModelVariant) {
    self.variantStates[variant] = .notDownloaded
  }

  func removeVariantFromPersistence(_ variant: ModelVariant) {
    let settings = SharedSettings()
    var variants = settings.downloadInProgressVariants
    variants.remove(variant)
    settings.downloadInProgressVariants = variants
    if variants.isEmpty {
      settings.downloadStartedAt = nil
    }
  }

  private func clearDownloadPersistence() {
    let settings = SharedSettings()
    settings.downloadInProgressVariants = []
    settings.downloadStartedAt = nil
  }

  private func migrateFromHuggingFaceIfNeeded() {
    LegacyModelMigration.runIfNeeded()
  }
}


