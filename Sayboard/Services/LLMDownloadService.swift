
import Combine
import Foundation
import os

@MainActor
final class LLMDownloadService: ObservableObject {

  init() {
    LLMModelStorageManager.removeOrphanedDirectories()
    self.verifyExistingModels()
    self.subscribeToDownloadEvents()
    self.refreshAutomaticSelection()
    self.subscribeToLanguageChanges()
  }

  @Published var variantStates = [LLMModelVariant: ModelDownloadState]()
  @Published var selectedVariant: LLMModelVariant = SharedSettings().selectedLLMVariant
  @Published private(set) var selectionNotice: LocalizedStringResource?

  var hasUsableModel: Bool {
    self.isDownloaded(SharedSettings().selectedLLMVariant)
  }

  var replacedByUpgrade: LLMModelVariant? {
    guard let replaced = SharedSettings().completedLLMUpgradeFrom else { return nil }
    guard self.isDownloaded(replaced) else {
      SharedSettings().completedLLMUpgradeFrom = nil
      return nil
    }
    return replaced
  }

  func state(for variant: LLMModelVariant) -> ModelDownloadState {
    self.variantStates[variant] ?? .notDownloaded
  }

  func isDownloaded(_ variant: LLMModelVariant) -> Bool {
    self.state(for: variant) == .downloaded
  }

  var recommendedVariant: LLMModelVariant {
    self.recommendedVariant(for: SharedSettings().textProcessingLanguages)
  }

  func recommendedVariant(for languages: [String]) -> LLMModelVariant {
    let coverage = ModelLanguageCoverage(requested: languages)
    let preferred: LLMModelVariant = LLMDevicePolicy.usesChinese(languages)
      ? self.recommendedHereticVariant : .gemma3OneQAT
    if preferred.isSupportedOnCurrentDevice,
       coverage.count(supported: preferred.supportedLanguages) == coverage.codes.count {
      return preferred
    }
    return LLMModelVariant.current.filter { $0.isSupportedOnCurrentDevice }.sorted {
      let left = coverage.score(supported: $0.supportedLanguages)
      let right = coverage.score(supported: $1.supportedLanguages)
      if left != right { return left > right }
      if $0.catalogRank != $1.catalogRank { return $0.catalogRank > $1.catalogRank }
      return $0.rawValue < $1.rawValue
    }.first ?? preferred
  }

  var recommendedHereticVariant: LLMModelVariant {
    .heretic(for: LLMDevicePolicy.recommendedTier(
      physicalBytes: ProcessInfo.processInfo.physicalMemory,
      availableBytes: UInt64(os_proc_available_memory())
    ))
  }

  func preferredLanguagesDidChange() {
    SharedSettings().defaults.set(false, forKey: Self.manualSelectionKey)
    self.refreshAutomaticSelection()
  }

  private func refreshAutomaticSelection() {
    let settings = SharedSettings()
    guard !settings.isLLMProcessing,
          !settings.defaults.bool(forKey: Self.manualSelectionKey),
          LLMDevicePolicy.usesChinese(settings.textProcessingLanguages) else { return }
    let physical = ProcessInfo.processInfo.physicalMemory
    let available = UInt64(os_proc_available_memory())
    let candidates: [LLMModelVariant] = [.hereticLarge, .hereticBalanced, .hereticSmall]
    let installed = candidates.first {
      guard let tier = $0.hereticTier else { return false }
      return self.isDownloaded($0)
        && LLMDevicePolicy.supports(tier, physicalBytes: physical, availableBytes: available)
    }
    if let target = installed ?? (self.hasUsableModel ? nil : self.recommendedVariant) {
      if settings.selectedLLMVariant != target { settings.selectedLLMVariant = target }
      if self.selectedVariant != target { self.selectedVariant = target }
      self.syncHasUsableModel()
    }
  }

  @discardableResult
  func selectVariant(_ variant: LLMModelVariant) -> Bool {
    guard !SharedSettings().isLLMProcessing, !SharedSettings().isDictationLocked else {
      FeatureDiagnostics.record(.textModel, .blocked)
      self.selectionNotice = "Finish your current voice or text operation before switching models."
      return false
    }
    guard self.isDownloaded(variant) else {
      self.selectionNotice = "Install the text model before selecting it."
      return false
    }
    self.selectionNotice = nil
    FeatureDiagnostics.record(.textModel, .selected)
    SharedSettings().defaults.set(true, forKey: Self.manualSelectionKey)
    SharedSettings().selectedLLMVariant = variant
    self.selectedVariant = variant
    self.syncHasUsableModel()
    return true
  }

  func modelFileURL(for variant: LLMModelVariant) -> URL? {
    LLMModelStorageManager.modelFileURL(for: variant)
  }

  func verifyExistingModels() {
    var states = self.variantStates
    for variant in LLMModelVariant.allCases {
      switch states[variant] {
      case .downloading, .error:
        continue
      case .downloaded, .notDownloaded, .none:
        break
      }
      if LLMModelStorageManager.isDownloaded(variant) {
        states[variant] = .downloaded
      } else if self.isDownloadInFlight(variant) {
        states[variant] = .downloading(progress: 0)
      } else {
        states[variant] = .notDownloaded
      }
    }
    if states != self.variantStates { self.variantStates = states }
    self.ensureValidSelection()
    self.syncHasUsableModel()
  }

  func startDownload(variant: LLMModelVariant) {
    guard variant.isSupportedOnCurrentDevice, self.enqueueTasks[variant] == nil, !self.isDownloadInFlight(variant) else { return }
    FeatureDiagnostics.record(.textModel, .queued)

    self.variantStates[variant] = .downloading(progress: 0)
    self.addVariantToPersistence(variant)

    self.enqueueTasks[variant] = Task {
      await self.enqueueDownload(variant: variant)
    }
  }

  func cancelDownload(variant: LLMModelVariant) {
    FeatureDiagnostics.record(.textModel, .cancelled)
    self.recordUpgradeDecline(for: variant)
    self.enqueueTasks[variant]?.cancel()
    self.enqueueTasks[variant] = nil

    for type in Self.llmDownloadTypes {
      BackgroundDownloadManager.shared.cancelDownload(
        variantRawValue: variant.rawValue,
        downloadType: type,
      )
    }

    let retained = LLMModelStorageManager.isDownloaded(variant)
    if !retained { try? LLMModelStorageManager.delete(variant) }
    self.variantStates[variant] = retained ? .downloaded : .notDownloaded
    self.removeVariantFromPersistence(variant)
  }

  func deleteModel(variant: LLMModelVariant) {
    guard !SharedSettings().isLLMProcessing, !SharedSettings().isDictationLocked else {
      FeatureDiagnostics.record(.textModel, .blocked)
      return
    }
    self.recordUpgradeDecline(for: variant)
    do {
      try LLMModelStorageManager.delete(variant)
      FeatureDiagnostics.record(.textModel, .deleted)
    } catch {
      guard !Task.isCancelled else { return }
      FeatureDiagnostics.record(.textModel, .failed)
      if LLMModelStorageManager.isDownloaded(variant) {
        self.selectionNotice = "Could not remove the text model. Try again."
        return
      }
    }

    self.variantStates[variant] = .notDownloaded

    let settings = SharedSettings()
    if settings.selectedLLMVariant == variant {
      let otherDownloaded = LLMModelVariant.allCases.first {
        $0 != variant && self.isDownloaded($0)
      }
      if let other = otherDownloaded {
        settings.selectedLLMVariant = other
        self.selectedVariant = other
      }
    }
    self.syncHasUsableModel()
  }

  func dismissError(variant: LLMModelVariant) {
    self.variantStates[variant] = .notDownloaded
  }

  func dismissUpgradeNotice() {
    SharedSettings().completedLLMUpgradeFrom = nil
    self.objectWillChange.send()
  }

  func revertUpgrade() {
    guard let replaced = self.replacedByUpgrade, self.selectVariant(replaced) else { return }
    if let successor = replaced.successor {
      let settings = SharedSettings()
      settings.declinedLLMUpgrades.insert(successor)
    }
    self.dismissUpgradeNotice()
  }

  func deleteReplacedModel() {
    guard let replaced = self.replacedByUpgrade else { return }
    self.deleteModel(variant: replaced)
    self.dismissUpgradeNotice()
  }

  func syncHasUsableModel() {
    let usable = self.hasUsableModel
    let settings = SharedSettings()
    if settings.hasUsableLLMModel != usable { settings.hasUsableLLMModel = usable }
  }

  func checkForInterruptedDownloadOnLaunch() {
    let settings = SharedSettings()
    let interrupted = settings.llmDownloadInProgressVariants
    guard !interrupted.isEmpty else { return }

    let message: LocalizedStringResource = "Download was interrupted. Tap Retry to continue."
    for variant in interrupted {
      guard self.state(for: variant) != .downloaded else {
        self.removeVariantFromPersistence(variant)
        continue
      }
      if self.isDownloadInFlight(variant) {
        continue
      }
      try? LLMModelStorageManager.delete(variant)
      self.variantStates[variant] = .error(message: message)
      self.removeVariantFromPersistence(variant)
    }
  }

  func resumeInterruptedDownloadIfNeeded() {
    guard AppGroup.sharedDefaults?.bool(forKey: BackgroundDownloadManager.recoveryNoticeKey) != true
    else { return }
    let settings = SharedSettings()
    let interrupted = settings.llmDownloadInProgressVariants
    guard !interrupted.isEmpty else { return }

    for variant in interrupted {
      if self.isDownloadInFlight(variant) {
        continue
      }
      self.removeVariantFromPersistence(variant)
      self.startDownload(variant: variant)
    }
  }

  private static let manualSelectionKey = "llm.manualModelSelection.v1"
  private static let llmDownloadTypes: [DownloadType] = [.llm, .llmUpgrade]

  private var cachedManifest: ModelManifest?
  private var eventCancellable: AnyCancellable?
  private var languageCancellable: AnyCancellable?
  private var observedLanguages = SharedSettings().textProcessingLanguages
  private var observedProcessing = SharedSettings().isLLMProcessing

  private func subscribeToLanguageChanges() {
    self.languageCancellable = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in
        guard let self else { return }
        let settings = SharedSettings()
        let finishedProcessing = self.observedProcessing && !settings.isLLMProcessing
        self.observedProcessing = settings.isLLMProcessing
        if finishedProcessing { self.refreshAutomaticSelection() }
        let languages = settings.textProcessingLanguages
        guard languages != self.observedLanguages else { return }
        self.observedLanguages = languages
        self.preferredLanguagesDidChange()
      }
  }
  private var enqueueTasks = [LLMModelVariant: Task<Void, Never>]()

  private func subscribeToDownloadEvents() {
    self.eventCancellable = BackgroundDownloadManager.shared.eventSubject
      .filter { event in
        switch event {
        case .progress(let type, _, _), .completed(let type, _, _), .failed(let type, _, _):
          type == .llm || type == .llmUpgrade
        }
      }
      .receive(on: DispatchQueue.main)
      .sink { [weak self] event in
        self?.handleDownloadEvent(event)
      }
  }

  private func handleDownloadEvent(_ event: DownloadEvent) {
    switch event {
    case .progress(_, let variantRawValue, let fraction):
      guard let variant = LLMModelVariant(rawValue: variantRawValue) else { return }
      let capped = min(max(fraction, 0), 1) * ModelDownloadService.downloadProgressCeiling
      self.variantStates[variant] = .downloading(progress: capped)

    case .completed(let type, let variantRawValue, _):
      guard let variant = LLMModelVariant(rawValue: variantRawValue) else { return }
      FeatureDiagnostics.record(.textModel, .downloaded)
      self.enqueueTasks[variant] = nil
      guard LLMModelStorageManager.isDownloaded(variant) else {
        self.variantStates[variant] = .error(message: "Installed model failed verification. Tap Retry.")
        self.removeVariantFromPersistence(variant)
        FeatureDiagnostics.record(.textModel, .failed)
        return
      }
      self.variantStates[variant] = .downloaded
      self.removeVariantFromPersistence(variant)
      // An existing installation or in-flight upgrade never changes selection
      // automatically merely because another verified model finished downloading.
      if type != .llmUpgrade { self.autoSelectIfNeeded(variant: variant) }
      self.syncHasUsableModel()

    case .failed(_, let variantRawValue, let error):
      guard let variant = LLMModelVariant(rawValue: variantRawValue) else { return }
      FeatureDiagnostics.record(.textModel, .failed)
      self.enqueueTasks[variant] = nil
      self.variantStates[variant] = .error(message: localizedDownloadError(error))
      self.removeVariantFromPersistence(variant)
    }
  }

  private func enqueueDownload(variant: LLMModelVariant, downloadType: DownloadType = .llm) async {
    do {
      let entry: LLMModelEntry
      if let pinned = HereticModelCatalog.entry(for: variant) {
        entry = pinned
      } else {
        let manifest = try await self.fetchManifest()
        guard let remote = manifest.llmEntry(for: variant) else {
          throw R2DownloadError.manifestMissingVariant(variant.rawValue)
        }
        entry = remote
      }
      guard entry.isValidatedDownloadMetadata else {
        throw URLError(.badServerResponse)
      }
      guard entry.isLoadableByThisBuild else {
        DiagnosticLog.write("llm: \(variant.rawValue) needs llama.cpp > \(LlamaRuntime.buildNumber)")
        throw R2DownloadError.appTooOldForModel
      }

      let peakRequired = ModelDiskReserve.requiredBytes(peak: entry.peakDiskBytes)
      let settledRequired = downloadType == .llmUpgrade
        ? entry.sizeBytes + ModelDiskReserve.unattendedFloorBytes
        : 0
      let requiredBytes = max(peakRequired, settledRequired)
      if let available = ModelDiskReserve.availableBytes(), available < requiredBytes {
        throw R2DownloadError.insufficientDiskSpace
      }

      try LLMModelStorageManager.ensureRootExists()
      let destDir = LLMModelStorageManager.directory(for: variant)

      let metadata = DownloadMetadata(
        downloadType: downloadType,
        variantRawValue: variant.rawValue,
        expectedSHA256: entry.sha256,
        sourceURL: entry.url,
        destinationDirectory: destDir,
        sizeBytes: entry.sizeBytes,
      )

      try Task.checkCancellation()
      BackgroundDownloadManager.shared.enqueueDownload(metadata: metadata)
    } catch {
      guard !Task.isCancelled else { return }
      self.enqueueTasks[variant] = nil
      FeatureDiagnostics.record(.textModel, .failed)
      if downloadType == .llmUpgrade, case R2DownloadError.insufficientDiskSpace = error {
        self.variantStates[variant] = .notDownloaded
        self.removeVariantFromPersistence(variant)
        return
      }
      self.variantStates[variant] = .error(message: localizedDownloadError(error))
      self.removeVariantFromPersistence(variant)
    }
  }

  private func recordUpgradeDecline(for variant: LLMModelVariant) {
    guard let predecessor = LLMModelVariant.allCases.first(where: { $0.successor == variant }) else { return }
    guard self.isDownloaded(predecessor) else { return }
    let settings = SharedSettings()
    settings.declinedLLMUpgrades.insert(variant)
  }

  func requestValidatedDiscoveryDownload(_ variant: LLMModelVariant) {
    guard !SharedSettings().isDictationLocked, !SharedSettings().isLLMProcessing,
          variant.isSupportedOnCurrentDevice, !self.isDownloaded(variant),
          self.enqueueTasks[variant] == nil, !self.isDownloadInFlight(variant),
          let pinned = HereticModelCatalog.entry(for: variant),
          pinned.isValidatedDownloadMetadata, pinned.isLoadableByThisBuild
    else { return }
    // A publisher discovery must not alter even an uninstalled saved selection.
    // Reuse the non-selecting upgrade delivery path and immutable pinned entry.
    self.variantStates[variant] = .downloading(progress: 0)
    self.addVariantToPersistence(variant)
    self.enqueueTasks[variant] = Task {
      await self.enqueueDownload(variant: variant, downloadType: .llmUpgrade)
    }
  }

  func requestValidatedUpdate(from current: LLMModelVariant) {
    guard !SharedSettings().isDictationLocked,
          !SharedSettings().isLLMProcessing,
          self.isDownloaded(current), let successor = current.successor,
          successor.isSupportedOnCurrentDevice, !self.isDownloaded(successor),
          self.enqueueTasks[successor] == nil, !self.isDownloadInFlight(successor)
    else { return }
    // Existing enqueue path checks the pinned/known remote manifest entry,
    // hash, runtime and storage before download. Never install arbitrary discovery rows.
    self.variantStates[successor] = .downloading(progress: 0)
    self.addVariantToPersistence(successor)
    self.enqueueTasks[successor] = Task {
      await self.enqueueDownload(variant: successor, downloadType: .llmUpgrade)
    }
  }

  private func ensureValidSelection() {
    let settings = SharedSettings()
    let current = settings.selectedLLMVariant
    guard !self.isDownloaded(current) else {
      if self.selectedVariant != current { self.selectedVariant = current }
      return
    }
    if let downloaded = LLMModelVariant.allCases.first(where: { isDownloaded($0) }) {
      settings.selectedLLMVariant = downloaded
      self.selectedVariant = downloaded
    }
  }

  private func fetchManifest() async throws -> ModelManifest {
    if let cached = self.cachedManifest {
      return cached
    }
    let manifest = try await ManifestFetcher.fetch()
    self.cachedManifest = manifest
    return manifest
  }

  private func autoSelectIfNeeded(variant: LLMModelVariant) {
    let settings = SharedSettings()
    if !self.isDownloaded(settings.selectedLLMVariant) {
      settings.selectedLLMVariant = variant
      self.selectedVariant = variant
    }
    self.refreshAutomaticSelection()
    self.syncHasUsableModel()
  }

  private func isDownloadInFlight(_ variant: LLMModelVariant) -> Bool {
    Self.llmDownloadTypes.contains { type in
      BackgroundDownloadManager.shared.hasActiveDownload(
        variantRawValue: variant.rawValue,
        downloadType: type,
      )
    }
  }

  private func addVariantToPersistence(_ variant: LLMModelVariant) {
    let settings = SharedSettings()
    var variants = settings.llmDownloadInProgressVariants
    variants.insert(variant)
    settings.llmDownloadInProgressVariants = variants
  }

  private func removeVariantFromPersistence(_ variant: LLMModelVariant) {
    let settings = SharedSettings()
    var variants = settings.llmDownloadInProgressVariants
    variants.remove(variant)
    settings.llmDownloadInProgressVariants = variants
  }
}



