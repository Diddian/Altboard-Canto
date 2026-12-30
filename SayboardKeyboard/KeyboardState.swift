import Foundation
import UIKit

import QuartzCore
import SwiftUI

struct KeyboardOutputPreview: Equatable {
  enum Kind: Equatable { case inserted, clipboard, notice }
  let text: String
  let kind: Kind
}

@MainActor
final class KeyboardState: ObservableObject {

  @Published var isRecording = false
  @Published var recordingStartedAt: TimeInterval = 0
  @Published var isStartingRecording = false
  @Published var isProcessing = false
  @Published var isSessionActive = false
  @Published var isModelLoading = false
  @Published var hasPreparedModelOnce = false
  @Published var hasUsableModel = false
  @Published var parakeetV3NeedsRedownload = false
  @Published var isMicrophoneAuthorized = false
  @Published var hasFullAccess = false
  @Published var useCustomSpaceBar = false
  @Published var showSettingsKey = true
  @Published var showGlobeKey = false
  @Published var showOutputLanguageButton = true
  @Published var showAIButton = true
  @Published var isTranslationMode = false
  @Published var selectedVariantSupportsTranslation = false
  @Published var selectedVariantSpecializesForNeuralEngine = false
  @Published var audioLevel: Float = 0
  @Published var recentAudioLevels = [Float](repeating: 0, count: 17)
  @Published var isLowDiskSpace = false
  @Published var hasUsableLLMModel = false
  @Published var isLLMProcessing = false
  @Published var llmCustomPrompts = [LLMCustomPrompt]()
  @Published var defaultLLMActionSelection = LLMActionSelection.none
  @Published var longPressLLMAction = LLMActionSelection.none
  @Published var disabledLLMActions = Set<LLMAction>()
  @Published var llmTextHistory = [String]()
  @Published var llmHistoryIndex = -1
  var llmHistorySuffix = ""
  var llmHistoryDocumentIdentifier: UUID?
  var llmHistoryEpoch: UUID?
  @Published var showLLMActions = false
  @Published var hasRecoverableLLMResult = false
  @Published var llmError: LLMError?
  @Published var dictationOutcome: DictationOutcome?
  @Published private(set) var outputPreview: KeyboardOutputPreview?
  @Published var recoverableDictationPreview: String?
  @Published var showsRecoverableDictationReview = false
  @Published var recoverableDictationMayContainLiveText = false
  @Published var recoverableDictationInsertionUncertain = false
  var insertRecoverableDictation: (() -> Void)?
  var copyRecoverableDictation: (() -> Void)?
  var canReviewRecoverableDictation: () -> Bool = { false }
  @Published var liveSourcePreview: String?
  private var finalPreviewGeneration = UUID()
  @Published var voiceProcessingProgress: VoiceProcessingProgress?
  @Published var needsInputModeSwitchKey = false
  @Published var keyboardHapticsEnabled = true
  @Published var documentEpoch = UUID()
  @Published var textContextRevision = 0
  @Published var keyboardAppearanceRevision = 0
  @Published var keyboardTouchRowsRecoveryRevision = 0
  var expectsAlphabeticTouchRows = false
  @Published var hostInputTraits = KeyboardHostInputTraits()
  #if !APPSTORE
  @Published var fieldCaptureStatus = FieldCaptureSession.Status.idle
  @Published private(set) var fieldCaptureEnabled = false
  var showsFieldCaptureControl: Bool {
    (self.fieldCaptureEnabled || self.fieldCaptureStatus == .recording)
      && !self.hostInputTraits.showsAutoFillBar
  }
  #endif
  @Published var keyboardKind = KeyboardKind.standard
  @Published var isDictationLocked = false
  @Published var showsMicHint = false


  var openURLAction: ((URL) -> Void)?

  var configureInputModeListButton: ((UIButton) -> Void)?

  var appearedAt: CFAbsoluteTime = 0

  enum BasicTypingFallbackReason: String, Sendable {
    case fullAccessUnavailable
    case appGroupUnavailable
    case microphoneUnavailable
    case speechModelUnavailable
  }

  var basicTypingFallbackReason: BasicTypingFallbackReason? {
    guard self.keyboardKind != .alphabetic else { return nil }
    if !self.hasFullAccess { return .fullAccessUnavailable }
    if AppGroup.containerURL == nil { return .appGroupUnavailable }
    if !self.isMicrophoneAuthorized { return .microphoneUnavailable }
    if !self.hasUsableModel { return .speechModelUnavailable }
    return nil
  }

  var requiresBasicTypingFallback: Bool {
    self.basicTypingFallbackReason != nil
  }

  var effectiveTypingKind: KeyboardKind {
    self.requiresBasicTypingFallback ? .alphabetic : self.keyboardKind
  }

  var auxiliaryControlsHidden: Bool {
    self.keyboardKind == .standard
      && (self.isStartingRecording || self.isRecording || self.isProcessing)
  }

  var canUndoLLM: Bool {
    self.llmHistoryDocumentIdentifier != nil && self.llmHistoryIndex > 0
  }

  var canRedoLLM: Bool {
    self.llmHistoryDocumentIdentifier != nil && self.llmHistoryIndex >= 0
      && self.llmHistoryIndex < self.llmTextHistory.count - 1
  }

  var hasLLMHistory: Bool {
    self.llmTextHistory.count > 1
  }

  func showFinalOutputPreview(_ text: String, kind: KeyboardOutputPreview.Kind = .notice) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    let generation = UUID()
    self.finalPreviewGeneration = generation
    self.outputPreview = .init(text: String(trimmed.prefix(100)), kind: kind)
    Task { @MainActor [weak self] in
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      guard let self, self.finalPreviewGeneration == generation else { return }
      self.outputPreview = nil
    }
  }

  // Dismissing an output notice must not clear live transcription, clipboard,
  // pending results or review history. Invalidating its generation also keeps
  // the old five-second timer from dismissing a subsequently shown notice.
  func dismissFinalOutputPreview() {
    self.finalPreviewGeneration = UUID()
    self.outputPreview = nil
  }

  func clearFinalOutputPreview() {
    self.dismissFinalOutputPreview()
    self.liveSourcePreview = nil
  }

  func clearLLMHistory() {
    self.llmTextHistory = []
    self.llmHistoryIndex = -1
    self.llmHistorySuffix = ""
    self.llmHistoryDocumentIdentifier = nil
    self.llmHistoryEpoch = nil
  }

  func bootstrapLayoutSettings() {
    self.settings.synchronize()
    self.syncChromePreferences(synchronize: false)
    self.keyboardKind = self.settings.keyboardKind
    self.keyboardHapticsEnabled = self.settings.keyboardHapticsEnabled
  }

  func syncVoiceSessionReadiness() {
    self.settings.synchronize()
    let ready = VoiceSessionPolicy.isReady(
      active: self.settings.isSessionActive,
      heartbeat: self.settings.mainAppHeartbeat,
      now: Date().timeIntervalSinceReferenceDate
    )
    if ready && !self.isSessionActive { FeatureDiagnostics.record(.voiceSession, .ready) }
    self.isSessionActive = ready
  }

  // A mounted keyboard can refresh its optional keys without touching ongoing
  // dictation, actions already running, typing composition, or saved output.
  func syncChromePreferences(synchronize: Bool = true) {
    if synchronize { self.settings.synchronize() }
    #if !APPSTORE
    let fieldCaptureEnabled = AppGroup.sharedDefaults?.bool(forKey: SharedKey.keyboardFieldCapture) == true
    if self.fieldCaptureEnabled != fieldCaptureEnabled { self.fieldCaptureEnabled = fieldCaptureEnabled }
    #endif
    let showsSettings = self.settings.keyboardShowSettingsKey
    let showsGlobe = self.settings.keyboardShowGlobeKey
    let showsOutput = self.settings.keyboardShowOutputLanguageButton
    let showsAI = self.settings.keyboardShowAIButton
    if self.showSettingsKey != showsSettings { self.showSettingsKey = showsSettings }
    if self.showGlobeKey != showsGlobe { self.showGlobeKey = showsGlobe }
    if self.showOutputLanguageButton != showsOutput { self.showOutputLanguageButton = showsOutput }
    if self.showAIButton != showsAI { self.showAIButton = showsAI }
    if !showsAI {
      if self.showLLMActions { self.showLLMActions = false }
      if self.llmError != nil { self.llmError = nil }
    }
  }

  func refresh() {
    self.settings.synchronize()
    self.isStartingRecording = false
    self.isRecording = false
    self.recordingStartedAt = 0
    self.syncVoiceSessionReadiness()
    self.isProcessing = false
    self.voiceProcessingProgress = nil
    self.syncVoiceProcessingProgress()
    self.isModelLoading = self.settings.isModelLoading
    self.hasPreparedModelOnce = self.settings.hasPreparedModelOnce
    self.hasUsableModel = self.settings.hasUsableModel
    self.parakeetV3NeedsRedownload = self.settings.parakeetV3NeedsRedownload
    self.isMicrophoneAuthorized = self.settings.isMicrophoneAuthorized
    self.useCustomSpaceBar = self.settings.useCustomSpaceBar
    self.syncChromePreferences(synchronize: false)
    self.keyboardKind = self.settings.keyboardKind
    let selectedVariant = self.settings.selectedVariant
    self.selectedVariantSupportsTranslation = selectedVariant.supportsTranslation
    self.selectedVariantSpecializesForNeuralEngine = selectedVariant.specializesForNeuralEngine()
    if !selectedVariant.supportsTranslation {
      self.isTranslationMode = false
      self.settings.isTranslationMode = false
    }
    self.hasUsableLLMModel = self.settings.hasUsableLLMModel
    self.llmCustomPrompts = self.settings.llmCustomPrompts
    self.defaultLLMActionSelection = self.settings.defaultLLMActionSelection
    self.longPressLLMAction = self.settings.longPressLLMAction
    self.disabledLLMActions = self.settings.disabledLLMActions
    self.needsInputModeSwitchKey = self.settings.needsInputModeSwitchKey
    self.keyboardHapticsEnabled = self.settings.keyboardHapticsEnabled
    self.syncDictationLock()
    self.checkDiskSpace()
  }

  func syncVoiceProcessingProgress() {
    self.settings.synchronize()
    guard let update = TranscriptionBridge.readVoiceProgress(),
          update.isCurrent(for: self.settings.dictationSessionToken,
            cancelled: self.settings.dictationCancellationRequested)
    else {
      self.voiceProcessingProgress = nil
      return
    }
    self.voiceProcessingProgress = update
    self.isRecording = false
    self.isStartingRecording = false
    self.recordingStartedAt = 0
    self.stopLevelPolling()
    self.isProcessing = true
  }

  func syncModelLoading() {
    self.settings.synchronize()
    self.isModelLoading = self.settings.isModelLoading
    self.hasPreparedModelOnce = self.settings.hasPreparedModelOnce
  }

  func syncDictationLock() {
    self.settings.synchronize()
    self.isDictationLocked = self.settings.isDictationLocked
    if self.isDictationLocked {
      self.showLLMActions = false
    }
  }

  func syncOnboardingPractice(hostProcessID: Int?) {
    self.showsMicHint = self.settings.showsMicHint(hostProcessID: hostProcessID)
    if self.settings.isOnboardingPracticeHost(hostProcessID)
        || self.settings.isOnboardingKeyboardTestHost(hostProcessID) {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.keyboardShownInPractice)
    }
  }

  func dismissMicHint() {
    guard self.showsMicHint else { return }
    withAnimation(.easeOut(duration: 0.2)) {
      self.showsMicHint = false
    }
    self.settings.isMicHintDismissed = true
  }

  func toggleTranslationMode() {
    self.isTranslationMode.toggle()
    self.settings.isTranslationMode = self.isTranslationMode
  }

  func startLevelPolling() {
    guard self.displayLink == nil else { return }
    self.recentAudioLevels = [Float](repeating: 0, count: 17)
    let target = DisplayLinkTarget { [weak self] in
      guard let self else { return false }
      self.pollAudioLevel()
      return true
    }
    let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 20, preferred: 20)
    link.add(to: .main, forMode: .common)
    target.link = link
    self.displayLinkTarget = target
    self.displayLink = link
  }

  func stopLevelPolling() {
    self.displayLink?.invalidate()
    self.displayLink = nil
    self.displayLinkTarget = nil
    self.audioLevel = 0
    self.recentAudioLevels = [Float](repeating: 0, count: 17)
  }

  private let settings = SharedSettings()
  private let levelBridge = AudioLevelBridge(mode: .reader)
  private var displayLink: CADisplayLink?
  private var displayLinkTarget: DisplayLinkTarget?
  private func checkDiskSpace() {
    self.isLowDiskSpace = DiskSpace.isLow()
  }

  private func pollAudioLevel() {
    let level = max(0, min(1, self.levelBridge.readLevel()))
    self.audioLevel = level
    self.recentAudioLevels.removeFirst()
    self.recentAudioLevels.append(level)
  }

}

private final class DisplayLinkTarget: NSObject {

  init(callback: @escaping () -> Bool) {
    self.callback = callback
  }

  weak var link: CADisplayLink?

  @objc
  func tick() {
    if !self.callback() {
      self.link?.invalidate()
    }
  }

  private let callback: () -> Bool
}


