import AVFoundation
import Combine
import FluidAudio

import SwiftUI
import UIKit
import Darwin

@MainActor
protocol ModelLoading: AnyObject {
  var isModelInUse: Bool { get }
  func loadModel(variant: ModelVariant, from url: URL) async -> Bool
}

@MainActor
final class SpeechRecognitionService: ObservableObject {

  enum HistoryPracticeStartResult {
    case recording(String)
    case busy, modelRequired, locked, unavailable
  }

  struct HistoryPracticeResult: Equatable {
    let token: String
    let transcription: String?
  }

  @Published private(set) var historyPracticeResult: HistoryPracticeResult?
  private var historyPracticeToken: String?
  private var shouldEndPracticeAudioSession = false

  init() {
    self.setupDarwinObservers()
    self.setupSessionCallbacks()
    self.forwardSessionState()
  }

  static let maxRecordingDuration: TimeInterval = 30 * 60

  @Published var isRecording = false
  @Published var isSessionActive = false
  @Published var historySaveGeneration = 0

  let session = BackgroundAudioSession()
  let whisperService = WhisperKitTranscriptionService()
  let parakeetService = ParakeetTranscriptionService()
  let moonshineService = MoonshineTranscriptionService()
  let qwen3Service = Qwen3TranscriptionService()
  let qwenHKService = HKCantoneseGGUFTranscriptionService()
  let senseVoiceService = SenseVoiceTranscriptionService()
  weak var downloadService: ModelDownloadService?
  weak var llmCoordinator: LLMProcessingCoordinator?

  let settings = SharedSettings()
  let accumulator = AudioBufferAccumulator()
  let audioRecorder = AudioRecorder()
  private(set) var activeDictationToken: String?
  let speechWorkerGate = SpeechWorkerGate()
  private(set) var speechWorkers = 0 {
    didSet { if self.speechWorkers == 0 { self.speechWorkerGate.signal() } }
  }
  @Published private(set) var recognizerOwnership = SpeechModelLoadOwnership()
  private var isReloadingModel = false
  private var modelLoadsInFlight = 0 {
    didSet { if self.modelLoadsInFlight == 0 { self.speechWorkerGate.signal() } }
  }
  private var finalizationTask: Task<Void, Never>?
  private var captureConfirmationTask: Task<Void, Never>?

  var canBeginTextWork: Bool {
    OperationPolicy.canBeginTextWork(
      capturing: self.session.captureOwner != nil || self.isRecording,
      speechWorkers: self.speechWorkers + self.modelLoadsInFlight
    )
  }

  var isModelInUse: Bool {
    self.isRecording || self.isStopping || self.speechWorkers > 0 || self.modelLoadsInFlight > 0 || self.isReloadingModel
      || self.llmCoordinator?.isProcessing == true
      || MeetingRecordingCoordinator.shared.isRecording
      || MeetingRecordingCoordinator.shared.isFinalizing
      || MeetingRecordingCoordinator.shared.translatingRecordID != nil
      || ConversationCoordinator.shared.recordingSide != nil
      || ConversationCoordinator.shared.processing
  }

  var currentTranscription = ""
  var currentAcceptedTranslationCode: String?
  @Published var currentRawTranscription = ""
  var recordingSpokenLanguages = [String]()
  var experimentalLiveTask: Task<Void, Never>?
  @Published var liveDictationStatus = "Idle"
  var currentAudioFileName: String?
  var currentWordBoundaries: (start: Float, end: Float)?

  @Published private(set) var isStopping = false

  var activeLoadState: ModelLoadState {
    let selected = self.settings.selectedVariant
    if self.recognizerOwnership.pending?.variant == selected { return .loading }
    let engine = self.engineLoadState(for: selected)
    if self.recognizerOwnership.readyVariant == selected && engine == .loaded { return .loaded }
    if self.recognizerOwnership.failedVariant == selected {
      if case .error = engine { return engine }
      return .error("Recognizer could not initialize")
    }
    return .unloaded
  }

  private func engineLoadState(for variant: ModelVariant) -> ModelLoadState {
    switch variant.engine {
    case .whisperKit: self.whisperService.loadState
    case .parakeet: self.parakeetService.loadState
    case .moonshine: self.moonshineService.loadState
    case .qwen3:
      variant == .qwen3ASR17BCantoneseHK
        ? self.qwenHKService.loadState : self.qwen3Service.loadState
    case .senseVoice: self.senseVoiceService.loadState
    }
  }

  /// Use the regular AltCanto model and capture owner while keeping this test's text in the app.
  func startHistoryPractice() -> HistoryPracticeStartResult {
    self.settings.synchronize()
    guard UIApplication.shared.applicationState == .active,
          self.settings.isMicrophoneAuthorized else { return .unavailable }
    guard !self.settings.isDictationLocked else { return .locked }
    guard self.historyPracticeToken == nil, self.activeDictationToken == nil,
          self.settings.dictationSessionToken == nil, self.session.captureOwner == nil,
          !self.isModelInUse, !LocalUserDataStore.isExporting else { return .busy }
    guard self.downloadService != nil,
          ModelStorageManager.isDownloaded(self.settings.selectedVariant) else { return .modelRequired }

    let token = UUID().uuidString
    self.historyPracticeResult = nil
    self.historyPracticeToken = token
    self.shouldEndPracticeAudioSession = !self.session.isSessionActive
    self.settings.dictationCancellationRequested = false
    self.settings.dictationSessionToken = token
    self.settings.synchronize()
    self.startCapture()
    guard self.isRecording, self.activeDictationToken == token else {
      self.completeHistoryPractice(token: token)
      return .unavailable
    }
    return .recording(token)
  }

  func stopHistoryPractice(token: String) async {
    guard self.ownsHistoryPractice(token), self.activeDictationToken == token, self.isRecording else { return }
    await self.stopRecording()
  }

  func cancelHistoryPractice(token: String) {
    guard self.ownsHistoryPractice(token), self.activeDictationToken == token else { return }
    self.cancelRecording()
  }

  func ownsHistoryPractice(_ token: String?) -> Bool {
    guard let token else { return false }
    return self.historyPracticeToken == token
  }

  private func completeHistoryPractice(token: String?, transcription: String? = nil) {
    guard let token, self.ownsHistoryPractice(token) else { return }
    self.historyPracticeToken = nil
    let endSession = self.shouldEndPracticeAudioSession
    self.shouldEndPracticeAudioSession = false
    if endSession, self.session.captureOwner == nil, self.session.isSessionActive {
      self.session.endSession()
    }
    self.historyPracticeResult = HistoryPracticeResult(token: token, transcription: transcription)
  }

  func clearHistoryPracticeResult(token: String) {
    guard self.historyPracticeResult?.token == token else { return }
    self.historyPracticeResult = nil
  }

  func startRecording() {
    guard self.activeLoadState == .loaded else {
      self.rejectUnacceptedDictationRequest(reason: .modelLoadFailed)
      return
    }
    self.startCapture()
  }

  private func rejectUnacceptedDictationRequest(
    reason: FeatureDiagnostics.FailureReason? = nil,
    outcome: DictationOutcome? = .activationFailed
  ) {
    self.settings.synchronize()
    guard DictationCapturePolicy.canRejectUnacceptedRequest(
      activeToken: self.activeDictationToken, recording: self.isRecording,
      finalizing: self.isStopping, ownsCapture: self.session.captureOwner == .dictation
    ), !self.settings.dictationCancellationRequested,
      let token = self.settings.dictationSessionToken else { return }
    self.settings.isRecording = false
    self.settings.recordingStartedAt = 0
    self.settings.keyboardRequestedDictation = false
    self.settings.setLastDictationOutcome(outcome, for: token)
    self.settings.dictationSessionToken = nil
    self.settings.synchronize()
    MicrophoneHoldStopIntent.clear(defaults: self.settings.defaults)
    if TranscriptionBridge.readVoiceProgress()?.sessionToken == token {
      TranscriptionBridge.clearVoiceProgress()
    }
    FeatureDiagnostics.record(.speech, .rejected,
      failureReason: reason, operationID: token, phase: .rejected)
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
  }

  func startCapture() {
    self.settings.synchronize()
    guard !self.settings.dictationCancellationRequested,
          self.settings.dictationSessionToken == nil
            || self.settings.dictationSessionToken != TranscriptionBridge.cancellationToken()
    else { return }
    let micAuth = self.settings.isMicrophoneAuthorized

    guard !LocalUserDataStore.isExporting,
          !self.isRecording, !self.isStopping,
          !MeetingRecordingCoordinator.shared.isRecording,
          !MeetingRecordingCoordinator.shared.isFinalizing,
          ConversationCoordinator.shared.recordingSide == nil,
          !ConversationCoordinator.shared.processing,
          MeetingRecordingCoordinator.shared.translatingRecordID == nil else {
      self.rejectUnacceptedDictationRequest(reason: .busy)
      return
    }
    guard micAuth else {
      FeatureDiagnostics.record(.speech, .blocked)
      self.errorMessage = "Microphone access is required for voice input."
      self.rejectUnacceptedDictationRequest(reason: .audioCaptureUnavailable)
      return
    }

    self.errorMessage = nil
    self.currentTranscription = ""
    self.currentAcceptedTranslationCode = nil
    self.currentRawTranscription = ""
    self.currentWordBoundaries = nil
    self.recordingSpokenLanguages = self.settings.preferredSpokenLanguages
    self.settings.lastVoiceOutputProcessed = false
    self.settings.setLastDictationOutcome(nil, for: self.settings.dictationSessionToken)
    if self.settings.dictationSessionToken == nil {
      self.settings.dictationSessionToken = UUID().uuidString
    }
    self.activeDictationToken = self.settings.dictationSessionToken
    self.settings.isRecording = false
    self.settings.recordingStartedAt = 0
    let isHistoryPractice = self.ownsHistoryPractice(self.activeDictationToken)
    if !isHistoryPractice {
      TranscriptionBridge.clearTranscription()
      TranscriptionBridge.clearVoiceProgress()
      ExperimentalLiveTranscription.clear()
    }
    self.currentAudioFileName = HistoryCapturePolicy.allowsAudioRecording(
      isPractice: isHistoryPractice, retainsVoiceNotes: self.settings.retentionPolicy != .never
    ) ? "\(UUID().uuidString).caf" : nil

    let sessionStartedHere = !self.session.isSessionHealthy
    FeatureDiagnostics.record(.speechAudio,
      sessionStartedHere ? .fallback : .selected,
      failureReason: sessionStartedHere ? .coldAudioSessionStart : nil,
      operationID: self.activeDictationToken)
    guard self.ensureSessionActive() else {
      FeatureDiagnostics.record(.speech, .failed, failureReason: .audioCaptureUnavailable,
        operationID: self.activeDictationToken, phase: .failed)
      self.currentAudioFileName = nil
      self.settings.setLastDictationOutcome(.activationFailed, for: self.activeDictationToken)
      self.settings.dictationSessionToken = nil
      self.activeDictationToken = nil
      self.settings.synchronize()
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      return
    }

    self.accumulator.reset()
    do {
      try self.startAudioCapture()
    } catch {
      FeatureDiagnostics.record(.speech, .failed, failureReason: .audioCaptureUnavailable,
        operationID: self.activeDictationToken, phase: .failed)
      self.errorMessage = error.localizedDescription
      self.settings.setLastDictationOutcome(.activationFailed, for: self.activeDictationToken)
      if let recording = self.audioRecorder.stopRecording() {
        try? FileManager.default.removeItem(at: recording.url)
      }
      self.currentAudioFileName = nil
      self.settings.dictationSessionToken = nil
      self.activeDictationToken = nil
      self.accumulator.reset()
      self.session.endCapture(owner: .dictation)
      if sessionStartedHere { self.session.endSession() }
      self.settings.synchronize()
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      return
    }

    self.isRecording = true
    self.settings.recordingStartedAt = Date().timeIntervalSinceReferenceDate
    self.settings.synchronize()
    self.armMaxDurationTimer()
    self.awaitCaptureConfirmation()
  }

  private func awaitCaptureConfirmation() {
    self.captureConfirmationTask?.cancel()
    guard let token = self.activeDictationToken else { return }
    let startedAt = CFAbsoluteTimeGetCurrent()
    FeatureDiagnostics.record(.speechAudio, .queued,
      operationID: token, phase: .accepted)
    self.captureConfirmationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      defer {
        if self.activeDictationToken == token { self.captureConfirmationTask = nil }
      }
      while !Task.isCancelled {
        guard self.isRecording, !self.isStopping,
              self.activeDictationToken == token else { return }
        self.settings.synchronize()
        if self.settings.dictationCancellationRequested
            || TranscriptionBridge.cancellationToken() == token {
          self.cancelRecording()
          return
        }
        guard DictationRequestPolicy.isCurrent(
          started: token, current: self.settings.dictationSessionToken,
          cancelled: self.settings.dictationCancellationRequested
        ) else {
          self.failUnconfirmedCapture(token: token, reason: .audioCaptureUnavailable)
          return
        }
        if self.settings.isRecording { return }
        switch self.session.captureConfirmation(
          owner: .dictation, elapsed: CFAbsoluteTimeGetCurrent() - startedAt
        ) {
        case .confirmed:
          self.acknowledgeCaptureIfReady()
          return
        case .unavailable:
          self.failUnconfirmedCapture(token: token, reason: .audioCaptureUnavailable)
          return
        case .timedOut:
          self.failUnconfirmedCapture(token: token, reason: .audioCaptureUnconfirmed)
          return
        case .waiting:
          do { try await Task.sleep(for: .milliseconds(50)) }
          catch { return }
        }
      }
    }
  }

  private func acknowledgeCaptureIfReady() {
    self.settings.synchronize()
    guard self.isRecording, !self.isStopping,
          let token = self.activeDictationToken,
          DictationRequestPolicy.isCurrent(
            started: token, current: self.settings.dictationSessionToken,
            cancelled: self.settings.dictationCancellationRequested
          ), token != TranscriptionBridge.cancellationToken(),
          self.session.captureConfirmation(owner: .dictation) == .confirmed else { return }
    let firstAcknowledgment = !self.settings.isRecording
    // A stop queued before the first capture acknowledgment is not a
    // completed recording. Never decode the first silent buffer just to stop.
    if firstAcknowledgment, MicrophoneHoldStopIntent.isRequested(
      for: token, defaults: self.settings.defaults
    ) {
      self.failUnconfirmedCapture(token: token, reason: .audioCaptureUnconfirmed)
      return
    }
    self.settings.isRecording = true
    self.settings.synchronize()
    if firstAcknowledgment {
      LiveDictationLatency.mark(.audioCaptured, token: token)
      FeatureDiagnostics.record(.speech, .started,
        operationID: token, phase: .running)
    }
    let isHistoryPractice = self.ownsHistoryPractice(token)
    if !isHistoryPractice {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStarted)
    }
    if firstAcknowledgment {
      self.scheduleRecognizerAfterCapture(token: token)
      if !isHistoryPractice { self.startExperimentalLiveIfNeeded() }
    }
    if MicrophoneHoldStopIntent.consume(
      for: self.settings.dictationSessionToken, defaults: self.settings.defaults
    ) {
      Task { @MainActor [weak self] in
        guard let self, self.isRecording, self.activeDictationToken == token else { return }
        await self.stopRecording()
      }
    }
  }

  private func failUnconfirmedCapture(
    token: String, reason: FeatureDiagnostics.FailureReason
  ) {
    guard self.activeDictationToken == token, self.isRecording, !self.isStopping else { return }
    self.captureConfirmationTask?.cancel()
    self.captureConfirmationTask = nil
    self.cancelMaxDurationTimer()
    self.isRecording = false
    let isHistoryPractice = self.ownsHistoryPractice(token)
    let canEndSession = self.session.captureOwner == nil || self.session.captureOwner == .dictation
    self.session.endCapture(owner: .dictation)
    self.saveHistoryRecord(preserveUntranscribedAudio: true)
    self.accumulator.reset()
    self.activeDictationToken = nil
    self.settings.synchronize()
    if self.settings.dictationSessionToken == token {
      self.settings.isRecording = false
      self.settings.recordingStartedAt = 0
      self.settings.setLastDictationOutcome(.activationFailed, for: token)
      self.settings.dictationSessionToken = nil
      self.settings.keyboardRequestedDictation = false
      self.settings.synchronize()
      MicrophoneHoldStopIntent.clear(defaults: self.settings.defaults)
      TranscriptionBridge.clearVoiceProgress()
    }
    if isHistoryPractice {
      self.completeHistoryPractice(token: token)
    } else if canEndSession {
      self.session.endSession()
    }
    FeatureDiagnostics.record(.speechAudio, .failed,
      failureReason: reason, operationID: token, phase: .failed)
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
  }

  private func scheduleRecognizerAfterCapture(token: String) {
    guard self.activeLoadState == .unloaded else { return }
    let variant = self.settings.selectedVariant
    Task { @MainActor [weak self] in
      guard let self else { return }
      let deadline = ContinuousClock.now.advanced(by: .seconds(15))
      while self.isRecording, self.activeDictationToken == token,
            self.speechWorkers > 0 || self.modelLoadsInFlight > 0 || self.llmCoordinator?.isProcessing == true {
        guard await self.speechWorkerGate.wait(until: deadline) else {
          if self.isRecording && self.activeDictationToken == token {
            FeatureDiagnostics.record(.liveDictation, .timedOut, operationID: token)
          }
          return
        }
      }
      guard self.isRecording, self.activeDictationToken == token,
            self.settings.selectedVariant == variant, self.activeLoadState == .unloaded,
            let downloads = self.downloadService else { return }

      if variant.engine == .qwen3 {
        await self.releaseInactiveSpeechEnginesForQwen()
      } else {
        downloads.verifyExistingModels()
      }
      guard self.isRecording, self.activeDictationToken == token,
            self.settings.selectedVariant == variant, self.activeLoadState == .unloaded,
            self.speechWorkers == 0, self.modelLoadsInFlight == 0,
            self.llmCoordinator?.isProcessing != true else { return }
      let availableMB = Int(os_proc_available_memory() / 1_048_576)
      let wantsLive = self.settings.experimentalLiveDictationEnabled
      let minimumMB = LiveWarmupMemoryPolicy.requiredAvailableMB(
        requirementMB: variant.ramRequirementMB, wantsLive: wantsLive
      )
      guard variant.engine != .qwen3 || LiveWarmupMemoryPolicy.allowsWarmup(
        availableMB: availableMB, requirementMB: variant.ramRequirementMB,
        wantsLive: wantsLive
      ) else {
        if wantsLive {
          self.liveDictationStatus = "Insufficient memory to warm Qwen while recording"
          FeatureDiagnostics.record(.liveDictation, .fallback,
            failureReason: .insufficientMemory)
        }
        DictationBreadcrumb.record(
          "qwen: deferred warmup (available \(availableMB)MB, budget \(minimumMB)MB)"
        )
        return
      }

      DictationBreadcrumb.record(
        "speech: warming during active recording (available \(availableMB)MB)"
      )
      self.settings.isModelLoading = true
      if wantsLive { self.liveDictationStatus = "Loading speech model" }
      defer { self.settings.isModelLoading = false }
      await self.loadModelIfAvailable(downloadService: downloads)
      guard self.activeDictationToken == token else { return }
      if wantsLive {
        self.liveDictationStatus = self.activeLoadState == .loaded
          ? "Recognizer ready" : "Recognizer could not load"
        if self.activeLoadState != .loaded {
          FeatureDiagnostics.record(.liveDictation, .fallback,
            failureReason: .modelLoadFailed)
        }
      }
      DictationBreadcrumb.record(
        "speech: concurrent warmup ended in state \(String(describing: self.activeLoadState))"
      )
    }
  }

  private func releaseInactiveSpeechEnginesForQwen() async {
    guard self.isRecording, self.speechWorkers == 0,
          self.modelLoadsInFlight == 0,
          self.settings.selectedVariant.engine == .qwen3 else { return }
    if self.whisperService.loadState == .loaded { await self.whisperService.unloadModel() }
    if self.parakeetService.loadState == .loaded { await self.parakeetService.unloadModel() }
    if self.moonshineService.loadState == .loaded { self.moonshineService.unloadModel() }
    if self.senseVoiceService.loadState == .loaded { self.senseVoiceService.unloadModel() }
    if self.settings.selectedVariant == .qwen3ASR17BCantoneseHK {
      if self.qwen3Service.loadState == .loaded { self.qwen3Service.unloadModel() }
    } else if self.qwenHKService.loadState == .loaded {
      self.qwenHKService.unloadModel()
    }
  }

  func stopRecording() async {

    guard !self.isStopping else {
      return
    }
    guard self.isRecording else {
      if MicrophoneHoldStopIntent.isRequested(
        for: self.settings.dictationSessionToken, defaults: self.settings.defaults
      ) { return }
      self.settings.isRecording = false
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      return
    }
    self.settings.synchronize()
    if self.captureConfirmationTask != nil, !self.settings.isRecording,
       let token = self.activeDictationToken {
      self.failUnconfirmedCapture(token: token, reason: .audioCaptureUnconfirmed)
      return
    }
    self.isRecording = false
    self.captureConfirmationTask?.cancel()
    self.captureConfirmationTask = nil
    FeatureDiagnostics.record(.speech, .stopped,
      operationID: self.activeDictationToken, phase: .accepted)
    self.settings.isRecording = false
    self.settings.recordingStartedAt = 0
    self.isStopping = true
    let finalizationToken = self.activeDictationToken
    MicrophoneHoldStopIntent.clear(defaults: self.settings.defaults)
    self.settings.synchronize()
    if !self.ownsHistoryPractice(finalizationToken) {
      TranscriptionBridge.writeVoiceProgress(.stoppingAudio)
    }
    self.cancelMaxDurationTimer()
    self.session.endCapture(owner: .dictation)
    let task = Task { @MainActor in
      await self.finishRecording(token: finalizationToken)
    }
    self.finalizationTask = task
    await task.value
  }

  private func finishRecording(token finalizationToken: String?) async {
    let isHistoryPractice = self.ownsHistoryPractice(finalizationToken)
    var practiceTranscript: String?
    defer {
      if self.activeDictationToken == finalizationToken {
        self.isStopping = false
        self.activeDictationToken = nil
        self.finalizationTask = nil
      }
      if isHistoryPractice {
        self.completeHistoryPractice(token: finalizationToken, transcription: practiceTranscript)
      }
    }
    guard self.isCurrentDictation(finalizationToken) else { return }
    let finalizationStartedAt = CFAbsoluteTimeGetCurrent()
    let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "VoiceFinalization") {
      DictationBreadcrumb.record("voice: background finalization time expired")
    }
    defer {
      if backgroundTask != .invalid { UIApplication.shared.endBackgroundTask(backgroundTask) }
    }
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(15))
    let liveStopped = await self.stopExperimentalLive()
    guard self.isCurrentDictation(finalizationToken) else { return }
    if !liveStopped && self.speechWorkers > 0 {
      FeatureDiagnostics.record(.speechFinalization, .slow, operationID: finalizationToken)
    }
    let savedSamples = self.accumulator.consumeAll()
    let stylingHost = isHistoryPractice ? nil : OnboardingTextEntry.stylingHost(self.settings.hostBundleId)

    while (self.speechWorkers > 0 || self.llmCoordinator?.isProcessing == true),
          clock.now < deadline {
      let changed = await self.speechWorkerGate.wait(until: deadline)
      guard self.isCurrentDictation(finalizationToken) else { return }
      if !changed { break }
    }

    if self.speechWorkers > 0 || self.llmCoordinator?.isProcessing == true {
      // A partial preview is not a completed transcript or a translation.
      self.settings.setLastDictationOutcome(.processingFailed, for: finalizationToken)
      FeatureDiagnostics.record(.speech, .failed, failureReason: .busy,
        operationID: finalizationToken, phase: .failed)
    } else {
      if self.activeLoadState != .loaded {
        if !isHistoryPractice { TranscriptionBridge.writeVoiceProgress(.loadingRecognizer) }
        if self.activeLoadState == .loading {
          await self.awaitModelLoad()
        } else if let downloadService {
          downloadService.verifyExistingModels()
          await self.loadModelIfAvailable(downloadService: downloadService)
        }
      }
      guard self.isCurrentDictation(finalizationToken) else { return }
      if !isHistoryPractice { TranscriptionBridge.writeVoiceProgress(.transcribing) }
      await self.runFinalTranscription(samples: savedSamples, stylingHost: stylingHost)
      guard self.isCurrentDictation(finalizationToken) else { return }
    }
    if !isHistoryPractice { ExperimentalLiveTranscription.clear() }
    if !isHistoryPractice, self.settings.lastDictationOutcome == nil,
       !TranscriptionBridge.writeTranscription(self.currentTranscription, token: finalizationToken) {
      self.settings.setLastDictationOutcome(.processingFailed, for: finalizationToken)
    }
    guard self.isCurrentDictation(finalizationToken) else { return }
    let finalizationEvent: FeatureDiagnostics.Event
    switch self.settings.lastDictationOutcome {
    case nil: finalizationEvent = .completed
    case .some(.noSpeech): finalizationEvent = .noSpeech
    default: finalizationEvent = .failed
    }
    FeatureDiagnostics.record(.speechFinalization, finalizationEvent,
      durationMs: Int((CFAbsoluteTimeGetCurrent() - finalizationStartedAt) * 1_000),
      operationID: finalizationToken)

    let retainUndecodedAudio = self.settings.lastDictationOutcome == .engineFailed
      || self.settings.lastDictationOutcome == .processingFailed
    self.isStopping = false
    self.settings.isRecording = false
    self.settings.dictationSessionToken = nil
    self.settings.synchronize()
    if !isHistoryPractice { TranscriptionBridge.clearVoiceProgress() }
    if finalizationEvent == .completed {
      if isHistoryPractice {
        practiceTranscript = self.currentTranscription
      } else {
        TranscriptionBridge.postDarwinNotification(DarwinNotificationName.transcriptionReady)
      }
    }
    if !isHistoryPractice {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
    }

    if finalizationEvent == .completed {
      self.settings.chargeFreeWords(WordCounter.count(self.currentTranscription))
    }
    self.saveHistoryRecord(preserveUntranscribedAudio: retainUndecodedAudio)
  }

  func cancelRecording() {
    guard let token = self.activeDictationToken,
          self.isRecording || self.isStopping else { return }
    let isHistoryPractice = self.ownsHistoryPractice(token)
    FeatureDiagnostics.record(.speech, .cancelled, operationID: token, phase: .cancelled)
    self.finalizationTask?.cancel()
    self.finalizationTask = nil
    self.captureConfirmationTask?.cancel()
    self.captureConfirmationTask = nil
    self.experimentalLiveTask?.cancel()
    self.experimentalLiveTask = nil
    if !isHistoryPractice { ExperimentalLiveTranscription.clear() }
    self.cancelMaxDurationTimer()
    self.session.endCapture(owner: .dictation)
    if let recording = self.audioRecorder.stopRecording() {
      try? FileManager.default.removeItem(at: recording.url)
    }
    self.accumulator.reset()
    self.activeDictationToken = nil
    self.isRecording = false
    self.isStopping = false
    self.liveDictationStatus = "Cancelled"
    self.currentTranscription = ""
    self.currentAcceptedTranslationCode = nil
    self.currentRawTranscription = ""
    self.currentAudioFileName = nil

    self.settings.synchronize()
    if self.settings.dictationSessionToken == token {
      MicrophoneHoldStopIntent.clear(defaults: self.settings.defaults)
      self.settings.isRecording = false
      self.settings.recordingStartedAt = 0
      self.settings.keyboardRequestedDictation = false
      self.settings.dictationCancellationRequested = true
      self.settings.dictationSessionToken = nil
      self.settings.synchronize()
    }
    if TranscriptionBridge.readVoiceProgress()?.sessionToken == token {
      TranscriptionBridge.clearVoiceProgress()
    }
    if let delivery = TranscriptionBridge.readDelivery(
      matching: token, allowAnyDestination: true, includeUncommitted: true
    ) {
      TranscriptionBridge.acknowledgeDelivery(delivery.resultID)
    }
    self.completeHistoryPractice(token: token)
    if !isHistoryPractice {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
    }
  }

  func transcribeSamples(_ samples: [Float]) async -> TranscriptionResult {
    guard self.llmCoordinator?.isProcessing != true, self.speechWorkers == 0 else {
      FeatureDiagnostics.record(.speechDecode, .blocked, failureReason: .busy)
      return .failed("Speech model is busy")
    }
    self.speechWorkers += 1
    defer { self.speechWorkers -= 1 }
    switch self.settings.selectedVariant.engine {
    case .whisperKit:
      return await self.whisperService.transcribe(audioSamples: samples)
    case .parakeet:
      return await self.parakeetService.transcribe(audioSamples: samples)
    case .moonshine:
      return await self.moonshineService.transcribe(audioSamples: samples)
    case .qwen3:
      if self.settings.selectedVariant == .qwen3ASR17BCantoneseHK {
        return await self.qwenHKService.transcribe(audioSamples: samples)
      }
      return await self.qwen3Service.transcribe(audioSamples: samples)
    case .senseVoice:
      return await self.senseVoiceService.transcribe(audioSamples: samples)
    }
  }

  func loadModelIfAvailable(downloadService: ModelDownloadService) async {
    let selected = self.settings.selectedVariant
    guard let url = downloadService.activeModelFolderURL else { return }
    _ = await self.loadModel(variant: selected, from: url)
  }

  func reloadModel(variant: ModelVariant, folderURL: URL?) async -> Bool {
    guard !self.isReloadingModel, self.settings.selectedVariant == variant else { return false }
    if self.recognizerOwnership.readyVariant == variant && self.engineLoadState(for: variant) == .loaded {
      return true
    }
    self.isReloadingModel = true
    defer { self.isReloadingModel = false }
    let parkedAudio = variant.engine == .qwen3 && !self.isRecording
      && self.session.suspendForModelLoad()
    defer {
      if parkedAudio {
        self.restoreParkedAudioSession(allowed: !self.isRecording)
      }
    }
    await self.unloadAllEngines()
    guard !Task.isCancelled, self.settings.selectedVariant == variant, let folderURL else { return false }
    return await self.loadModel(variant: variant, from: folderURL)
  }

  private func restoreParkedAudioSession(
    allowed: Bool, operationID: String? = nil
  ) {
    guard let restored = self.session.restoreAfterModelLoad(allowed: allowed)
    else { return }
    FeatureDiagnostics.record(.speechAudio, restored ? .resumed : .failed,
      failureReason: restored ? nil : .audioSessionRestoreFailed,
      operationID: operationID)
  }

  func unloadForLLMProcessing() async -> Bool {
    guard self.canBeginTextWork else { return false }
    await self.unloadAllEngines()
    return true
  }

  func deactivateCompletely() async {
    self.llmCoordinator?.releaseIdleVoiceModel()
    self.session.endSession()
    await self.unloadAllEngines()
  }

  func startRecordingAfterModelLoad() async {
    self.settings.synchronize()
    guard !self.settings.dictationCancellationRequested,
          !self.isRecording, !self.isStopping else { return }
    self.startCapture()
  }

  private var errorMessage: String?
  private var sessionCancellable: AnyCancellable?

  private var requestStartObserver: DarwinNotificationObserver?
  private var requestStopObserver: DarwinNotificationObserver?
  private var requestCancelObserver: DarwinNotificationObserver?
  private var sessionStatusObserver: DarwinNotificationObserver?
  private var keyboardVoiceActivityObserver: DarwinNotificationObserver?

  private var maxDurationTimer: Timer?

  private func armMaxDurationTimer() {
    self.maxDurationTimer?.invalidate()
    let cap = Self.maxRecordingDuration
    self.maxDurationTimer = Timer.scheduledTimer(
      withTimeInterval: cap,
      repeats: false,
    ) { [weak self] _ in
      Task { @MainActor [weak self] in await self?.stopRecording() }
    }
  }

  private func cancelMaxDurationTimer() {
    self.maxDurationTimer?.invalidate()
    self.maxDurationTimer = nil
  }

  private func awaitModelLoad() async {
    let variant = self.settings.selectedVariant
    let request = self.recognizerOwnership.pending
    switch variant.engine {
    case .whisperKit:
      await self.whisperService.waitForLoad()
    case .parakeet:
      await self.parakeetService.waitForLoad()
    case .moonshine:
      await self.moonshineService.waitForLoad()
    case .qwen3:
      if variant == .qwen3ASR17BCantoneseHK {
        await self.qwenHKService.waitForLoad()
      } else {
        await self.qwen3Service.waitForLoad()
      }
    case .senseVoice:
      await self.senseVoiceService.waitForLoad()
    }
    if let request, request.variant == variant, !Task.isCancelled {
      _ = self.recognizerOwnership.complete(request, loaded: self.engineLoadState(for: variant) == .loaded)
    }
  }

  private func parakeetModelVersion(for variant: ModelVariant) -> AsrModelVersion {
    switch variant {
    case .parakeetV2: .v2
    case .parakeetV3: .v3
    default: .v3
    }
  }

  private func unloadAllEngines() async {
    self.recognizerOwnership.clear()
    await self.whisperService.unloadModel()
    await self.parakeetService.unloadModel()
    self.moonshineService.unloadModel()
    self.qwen3Service.unloadModel()
    self.qwenHKService.unloadModel()
    self.senseVoiceService.unloadModel()
  }

  private func ensureSessionActive() -> Bool {
    guard !self.session.isSessionHealthy else {
      return true
    }
    do {
      try self.session.startSession()
      return self.session.isSessionHealthy
    } catch {
      self.errorMessage = String(
        localized: "Failed to configure audio session.",
        comment: "Error when audio session setup fails",
      )
      return false
    }
  }

  private func startAudioCapture() throws {
    let inputNode = self.session.audioEngine.inputNode
    let recordingFormat = inputNode.outputFormat(forBus: 0)

    // Recheck the App Group preference at the actual file-opening boundary.
    // The hardware tap still captures in-memory samples for transcription.
    self.settings.synchronize()
    if self.settings.retentionPolicy == .never {
      self.currentAudioFileName = nil
    }
    if let fileName = self.currentAudioFileName,
       self.audioRecorder.startRecording(fileName: fileName, format: recordingFormat) == nil {
      // The in-memory recognizer still runs. Keep the history attempt eligible
      // but remove any incomplete file the recorder created before failing.
      if let incomplete = HistoryStore.shared.audioFileURL(for: fileName) {
        try? FileManager.default.removeItem(at: incomplete)
      }
      FeatureDiagnostics.record(.speech, .fallback)
    }

    try self.session.beginCapture(owner: .dictation, accumulator: self.accumulator, recorder: self.audioRecorder)
    if self.settings.selectedVariant.engine == .parakeet,
       self.speechWorkers == 0, self.llmCoordinator?.isProcessing != true {
      self.parakeetService.warmUpIfEvicted()
    }
  }

}

extension SpeechRecognitionService {

  func setupDarwinObservers() {
    self.setupDictationObservers()
    self.keyboardVoiceActivityObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.keyboardVoiceActivityChanged
    ) { [weak self] in
      Task { @MainActor [weak self] in self?.session.keyboardActivityDidChange() }
    }
    self.sessionStatusObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestSessionStatus
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        let healthy = self.session.isSessionHealthy
        if healthy {
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.sessionStarted)
        }
        if self.isStopping {
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.voiceProgressUpdated)
        } else if self.isRecording {
          self.acknowledgeCaptureIfReady()
        }
      }
    }
  }

  func setupSessionCallbacks() {
    self.session.onInterruptionBegan = { [weak self] in
      Task { @MainActor [weak self] in
        if MeetingRecordingCoordinator.shared.isRecording {
          MeetingRecordingCoordinator.shared.stop(interrupted: true)
        } else if ConversationCoordinator.shared.recordingSide != nil, let self {
          await ConversationCoordinator.shared.stop(using: self, interrupted: true)
        } else {
          await self?.stopRecording()
        }
      }
    }
    self.session.onSessionEnded = { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.llmCoordinator?.releaseIdleVoiceModel()
        if ConversationCoordinator.shared.recordingSide != nil {
          await ConversationCoordinator.shared.stop(using: self, interrupted: true)
        } else if self.isRecording {
          await self.stopRecording()
        }
      }
    }
  }

  func forwardSessionState() {
    self.sessionCancellable = self.session.$isSessionActive
      .receive(on: DispatchQueue.main)
      .sink { [weak self] active in
        self?.isSessionActive = active
      }
  }

  private func hasValidSessionToken(caller _: String) -> Bool {
    let tokenSettings = SharedSettings()
    tokenSettings.synchronize()
    guard tokenSettings.dictationSessionToken != nil else {
      return false
    }
    return true
  }

  private func setupDictationObservers() {
    self.requestStartObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestStartDictation
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else {
          return
        }
        guard self.hasValidSessionToken(caller: "requestStartDictation") else { return }
        self.settings.synchronize()
        if let active = self.activeDictationToken,
           active != self.settings.dictationSessionToken
             || active == TranscriptionBridge.cancellationToken() {
          self.cancelRecording()
        }
        guard !self.settings.dictationCancellationRequested else { return }
        guard self.session.isSessionHealthy
                || UIApplication.shared.applicationState != .background else {
          FeatureDiagnostics.record(.speechAudio, .fallback,
            failureReason: .coldAudioSessionStart,
            operationID: self.settings.dictationSessionToken, phase: .accepted)
          return
        }
        guard !self.settings.isDictationLocked else {
          self.rejectUnacceptedDictationRequest(outcome: nil)
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationLockChanged)
          return
        }
        if self.isRecording {
          guard self.activeDictationToken == self.settings.dictationSessionToken else {
            FeatureDiagnostics.record(.speech, .rejected)
            return
          }
          self.acknowledgeCaptureIfReady()
          return
        }
        await self.startRecordingAfterModelLoad()
      }
    }

    self.requestCancelObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestCancelDictation
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self, OperationPolicy.ownsCancellation(
          requested: TranscriptionBridge.cancellationToken(), active: self.activeDictationToken
        ) else { return }
        self.cancelRecording()
      }
    }

    self.requestStopObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestStopDictation
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else {
          return
        }
        guard OperationPolicy.ownsCancellation(
          requested: TranscriptionBridge.stopToken(), active: self.activeDictationToken
        ) else { return }
        if DictationCapturePolicy.shouldDeferRequestedStop(
          confirmation: self.session.captureConfirmation(owner: .dictation),
          awaitingConfirmation: self.isRecording && !self.isStopping
            && self.captureConfirmationTask != nil
        ) {
          MicrophoneHoldStopIntent.request(
            for: self.activeDictationToken, defaults: self.settings.defaults
          )
          FeatureDiagnostics.record(.speech, .queued,
            operationID: self.activeDictationToken, phase: .accepted)
          return
        }
        await self.stopRecording()
      }
    }
  }

}

extension SpeechRecognitionService: ModelLoading {

  func loadModel(variant: ModelVariant, from url: URL) async -> Bool {
    guard self.llmCoordinator?.isProcessing != true, !Task.isCancelled else { return false }
    if self.recognizerOwnership.readyVariant == variant && self.engineLoadState(for: variant) == .loaded {
      return true
    }
    guard let request = self.recognizerOwnership.begin(variant) else { return false }
    self.llmCoordinator?.releaseIdleVoiceModel()
    self.modelLoadsInFlight += 1
    defer { self.modelLoadsInFlight -= 1 }
    switch variant.engine {
    case .whisperKit:
      await self.whisperService.loadModel(variant: variant, from: url.path)
    case .parakeet:
      let version = self.parakeetModelVersion(for: variant)
      await self.parakeetService.loadModel(from: url, version: version)
      if self.isRecording { self.parakeetService.warmUpIfEvicted() }
    case .qwen3:
      if variant == .qwen3ASR17BCantoneseHK {
        await self.qwenHKService.loadModel(from: url)
      } else {
        await self.qwen3Service.loadModel(from: url)
      }
    case .senseVoice:
      await self.senseVoiceService.loadModel(from: url)
    case .moonshine:
      guard let arch = variant.moonshineModelArch else {
        return self.recognizerOwnership.complete(request, loaded: false)
      }
      await self.moonshineService.loadModel(from: url.path, archName: arch)
    }
    let ready = self.recognizerOwnership.complete(request,
      loaded: !Task.isCancelled && self.engineLoadState(for: variant) == .loaded)
    if ready { self.downloadService?.recognizerDidLoad(variant) }
    return ready
  }
}


