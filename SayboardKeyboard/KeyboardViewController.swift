
import ObjectiveC

import SwiftUI
import UIKit

extension UIInputView: @retroactive UIInputViewAudioFeedback {
  public var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardViewController: UIInputViewController {

  static var llmCompleteObserver: DarwinNotificationObserver?
  static var llmFailedObserver: DarwinNotificationObserver?
  static var llmStartedObserver: DarwinNotificationObserver?
  nonisolated(unsafe) static weak var activeInstance: KeyboardViewController?

  var llmOriginalText = ""
  var isPerformingHistoryNavigation = false
  var pendingAutoActionText: String?
  var llmSelectedText: String?
  var llmDirectSelectedText: String?
  var dictationRequestToken: String?
  var dictationDocumentID: UUID?
  var llmRequestID: UUID?
  var llmSourceDeliveryID: UUID?
  var llmDictationRequestToken: String?
  var llmDocumentIdentifier: UUID?
  var llmSelectionContextBefore: String?
  var llmSelectionContextAfter: String?
  var llmClipboardOnly = false
  var pendingManualLLMAction: (action: LLMAction, customPromptId: UUID?)?
  var previousSpaceTap: PeriodShortcut.Tap?
  var lastTouchDocumentID: UUID?
  var cursorPreferredColumn: Int?
  var cursorPreferredDocumentID: UUID?
  // Do not store host context or send this receipt to any logger or learning store.
  private var localLatinReceipt: LocalLatinPrefix?
  private var localLatinMutationDepth = 0
  private var receivedLocalLatinTextChange = false
  private var localLatinTextChangeDeadline: TimeInterval?
  private var dictationFocus: DictationRequestPolicy.Focus?
  private var liveDraft: LiveHostDraft?
  private var recoverableDictationID: UUID?
  private var recoverableDictationFieldAllowed = false
  var liveTranscriptionRevision = 0

  let keyboardState = KeyboardState()
  #if !APPSTORE
  private var fieldCapture: FieldCaptureSession?
  private var fieldCaptureEpoch: UUID?
  private var fieldCaptureDocumentID: UUID?
  private var fieldCaptureTimeout: Task<Void, Never>?
  #endif
  private let keyboardTraceSession = String(UUID().uuidString.prefix(8))
  private var lastTracedLayoutKey = ""
  private var renderProbeGeneration = 0
  private var missingRowsRefreshAttempted = false
  private var lastObservedHostHasText: Bool?
  private var documentIdentifierUnavailableReported = false
  private var memoryWatchTimer: Timer?
  private var firstLoadForBuild: Bool?
  private var lastObservedDocumentInputModeLanguage: String?
  private var initialStateReady = false

  var processingTimeoutTimer: Timer?
  var processingTimeoutGeneration = UUID()
  var processingStartTime: Date?
  var receivedPingDuringProcessing = false
  var dictationStartupTimer: Timer?
  var dictationStartupGeneration = UUID()
  var dictationStartupVisible = false
  var voiceSessionActivityTimer: Timer?
  var voiceSessionActivityOwner = UUID()

  override func loadView() {
    self.traceFirstKeyboardLoad()
    super.loadView()
    view.backgroundColor = .clear
    view.isOpaque = false
    view.clipsToBounds = true

    if let inputView = view as? UIInputView {
      inputView.allowsSelfSizing = true
    }
    self.recordKeyboardTrace(.inputViewLoaded)
  }

  override func updateViewConstraints() {
    super.updateViewConstraints()
    if self.heightConstraint == nil {
      for constraint in view.constraintsAffectingLayout(for: .vertical) {
        constraint.priority = .defaultHigh
      }
      let kind = self.keyboardState.effectiveTypingKind
      let initialHeight = KeyboardMetrics.totalHeight(actionBarVisible: false, kind: kind)
      let hc = view.heightAnchor.constraint(equalToConstant: initialHeight)
      hc.priority = UILayoutPriority(rawValue: 999)
      hc.isActive = true
      self.heightConstraint = hc
    }
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.hasDictationKey = true
    self.keyboardState.bootstrapLayoutSettings()
    self.keyboardState.canReviewRecoverableDictation = { [weak self] in
      self?.canOfferSavedDictationInCurrentField == true
    }
    self.keyboardState.insertRecoverableDictation = { [weak self] in
      self?.insertSavedDictationByUser()
    }
    self.keyboardState.copyRecoverableDictation = { [weak self] in
      self?.copySelectedSavedDictationByUser()
    }
    self.keyboardState.configureInputModeListButton = { [weak self] button in
      guard let self else { return }
      button.removeTarget(self, action: #selector(handleInputModeList(from:with:)),
                          for: .allTouchEvents)
      FeatureDiagnostics.record(.keyboardGlobe, .completed)
      button.addTarget(
        self, action: #selector(handleInputModeList(from:with:)),
        for: .allTouchEvents
      )
    }
    Self.activeInstance = self
    self.setupTranscriptionObserver()
    self.setupExperimentalLiveObserver()
    self.setupVoiceProgressObserver()
    self.setupSessionObservers()
    self.setupForegroundObserver()
    self.setupChromePreferencesObserver()
    self.setupInputModeObserver()
    self.setupLLMObservers()
    self.setupDictationLockObserver()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.previousSpaceTap = nil
    self.clearLocalLatinPrefix()
    Self.activeInstance = self
    SharedSettings().defaults.set(true, forKey: "canto.keyboardOpenedAtLeastOnce")
    SharedSettings().synchronize()
    self.keyboardState.refresh()
    self.refreshRecoverableLLMResult()
    self.syncFullAccessIfChanged()
    self.initialStateReady = true
    if self.hostingController == nil {
      self.setupKeyboardView()
    }
    let document = self.availableDocumentIdentifier()
    if document == nil || self.lastTouchDocumentID != document {
      self.keyboardState.documentEpoch = UUID()
      KeyboardTouchLearning.shared.invalidate()
    }
    self.lastTouchDocumentID = document
    self.recoverActiveDictationAfterReentry()
    self.refreshHostInputTraits()
    self.lastObservedHostHasText = self.textDocumentProxy.hasText
    self.keyboardState.keyboardAppearanceRevision &+= 1
    self.missingRowsRefreshAttempted = false
    KeyboardHaptics.prepare(owner: self.keyboardState)
    if self.keyboardState.isRecording {
      self.keyboardState.startLevelPolling()
    } else if !self.keyboardState.isProcessing {
      self.keyboardState.stopLevelPolling()
    }
    self.keyboardState.isTranslationMode = SharedSettings().isTranslationMode
    self.updateKeyboardHeight(actionBarVisible: false)
    self.pingValidator.startIfNeeded(for: self.keyboardState)
    self.pingMainAppForSessionStatus()
    self.keyboardState.appearedAt = CFAbsoluteTimeGetCurrent()
    self.resumeProcessingTimeoutIfNeeded()
    saveHostBundleId()
    self.keyboardState.syncOnboardingPractice(hostProcessID: self.hostProcess?.pid)
    self.hasDeferredAppearanceInsert = true
    self.lastObservedDocumentInputModeLanguage = self.textDocumentProxy.documentInputMode?.primaryLanguage
    self.recordKeyboardTrace(.willAppear)
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    #if !APPSTORE
    self.finishFieldCapture(.hidden)
    #endif
    self.previousSpaceTap = nil
    self.clearLocalLatinPrefix()
    self.dictationStartupVisible = false
    self.pauseDictationStartup()
    self.stopVoiceSessionActivity()
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = nil
    self.warmStartSessionAcknowledged = false
    self.pingValidator.cancel()
    self.pauseProcessingTimeout()
    self.stopMemoryWatch()
    KeyboardHaptics.suspend(owner: self.keyboardState)
    self.renderProbeGeneration &+= 1
    KeyboardTouchLearning.shared.invalidate()
    self.dictationFocus = nil
    self.keyboardState.stopLevelPolling()
    self.recordKeyboardTrace(.willDisappear)
  }

  override func didReceiveMemoryWarning() {
    self.recordKeyboardTrace(.memoryWarning)
    super.didReceiveMemoryWarning()
  }

  private func startMemoryWatch() {
    #if !APPSTORE
    guard self.memoryWatchTimer == nil else { return }
    self.memoryWatchTimer = Timer.scheduledTimer(
      timeInterval: 8, target: self, selector: #selector(sampleMemoryWhileVisible),
      userInfo: nil, repeats: true
    )
    #endif
  }

  private func stopMemoryWatch() {
    self.memoryWatchTimer?.invalidate()
    self.memoryWatchTimer = nil
  }

  @objc private func sampleMemoryWhileVisible() {
    guard self.viewIfLoaded?.window != nil else { return }
    self.recordKeyboardTrace(.memorySample)
  }

  private func recordKeyboardTrace(
    _ event: KeyboardLifecycleTrace.Event,
    renderProbe: KeyboardLifecycleTrace.RenderProbe? = nil
  ) {
    let bounds = self.viewIfLoaded?.bounds ?? .zero
    KeyboardLifecycleTrace.record(
      event, session: self.keyboardTraceSession,
      requestedMode: self.keyboardState.keyboardKind,
      effectiveMode: self.keyboardState.effectiveTypingKind,
      fallbackReason: self.initialStateReady
        ? self.keyboardState.basicTypingFallbackReason?.rawValue : nil,
      viewWidth: bounds.width, viewHeight: bounds.height,
      hostWidth: self.hostGeometry.size.width,
      hostHeight: self.hostGeometry.size.height,
      hostingMounted: self.hostingController != nil,
      hostingInWindow: self.hostingController?.viewIfLoaded?.window != nil,
      nativeSwitchRequired: self.needsInputModeSwitchKey,
      fullAccess: self.keyboardState.hasFullAccess,
      hostBundleHint: SharedSettings().hostBundleId,
      firstLoadForBuild: self.firstLoadForBuild,
      startupReady: self.initialStateReady,
      inputModeProbe: self.inputModeProbe(for: event),
      renderProbe: renderProbe
    )
  }


  private func traceFirstKeyboardLoad() {
    #if !APPSTORE
    let build = Bundle.main.infoDictionary?["AltboardBuildSHA"] as? String
    let defaults = AppGroup.sharedDefaults
    let marker = "canto.keyboardDiagnostics.firstLoadBuildSHA"
    if let build, !build.isEmpty, let defaults {
      self.firstLoadForBuild = defaults.string(forKey: marker) != build
    }
    self.recordKeyboardTrace(.loadViewStarting)
    if self.firstLoadForBuild == true, let build, let defaults {
      defaults.set(build, forKey: marker)
      defaults.synchronize()
    }
    #endif
  }

  private func inputModeProbe(
    for event: KeyboardLifecycleTrace.Event
  ) -> KeyboardLifecycleTrace.InputModeProbe? {
    #if !APPSTORE
    switch event {
    case .willAppear, .didAppear, .willDisappear, .didDisappear,
         .documentChanged, .inputModeChanged:
      let mode = self.textDocumentProxy.documentInputMode
      let available = UITextInputMode.activeInputModes
        .compactMap { Self.safeLanguageTag($0.primaryLanguage) }
      return .init(
        documentModePresent: mode != nil,
        documentLanguage: Self.safeLanguageTag(mode?.primaryLanguage),
        extensionLanguage: Self.safeLanguageTag(self.primaryLanguage),
        availableLanguages: Array(available.prefix(16)),
        requestedKeyboardType: self.textDocumentProxy.keyboardType?.rawValue ?? -1
      )
    default:
      return nil
    }
    #else
    return nil
    #endif
  }

  private static func safeLanguageTag(_ value: String?) -> String? {
    guard let value, (1...35).contains(value.utf8.count) else { return nil }
    let allowed = value.utf8.allSatisfy { byte in
      (65...90).contains(byte) || (97...122).contains(byte)
        || (48...57).contains(byte) || byte == 45
    }
    return allowed ? value : nil
  }

  private func scheduleRenderCheckpoint(checkpoint: String) {
    #if !APPSTORE
    self.renderProbeGeneration &+= 1
    let generation = self.renderProbeGeneration
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
      guard let self, self.renderProbeGeneration == generation else { return }
      self.captureRenderCheckpoint(checkpoint: checkpoint)
    }
    #endif
  }

  private static func traceDimension(_ value: CGFloat) -> Int {
    guard value.isFinite else { return -1 }
    return max(-1, min(4_096, Int(value.rounded())))
  }

  private static func traceAlpha(_ value: CGFloat) -> Int {
    guard value.isFinite else { return -1 }
    return max(0, min(100, Int((value * 100).rounded())))
  }

  private func captureRenderCheckpoint(checkpoint: String) {
    #if !APPSTORE
    guard let input = self.viewIfLoaded else { return }
    let hosted = self.hostingController?.viewIfLoaded
    let hostingFrame = hosted.map { $0.convert($0.bounds, to: input) } ?? .zero
    var stack: [UIView] = hosted.map { [$0] } ?? []
    var scanned = 0
    var touchCount = 0
    var touchInWindow = 0
    var touchHitCount = 0

    while let node = stack.popLast(), scanned < 256 {
      scanned += 1
      if let touch = node as? ImmediateKeyTouchView {
        touchCount += 1
        if touch.window != nil && touch.bounds.width > 1 && touch.bounds.height > 1 {
          touchInWindow += 1
          let point = touch.convert(
            CGPoint(x: touch.bounds.midX, y: touch.bounds.midY), to: input
          )
          if input.bounds.contains(point),
             let target = input.hitTest(point, with: nil),
             (target === touch || target.isDescendant(of: touch)) {
            touchHitCount += 1
          }
        }
      }
      stack.append(contentsOf: node.subviews)
    }
    let expectedHeight = KeyboardMetrics.totalHeight(
      actionBarVisible: self.actionBarVisible, kind: self.keyboardState.effectiveTypingKind
    )
    let probe = KeyboardLifecycleTrace.RenderProbe(
      checkpoint: checkpoint,
      expectedHeight: Self.traceDimension(expectedHeight),
      inputWidth: Self.traceDimension(input.bounds.width),
      inputHeight: Self.traceDimension(input.bounds.height),
      hostingWidth: Self.traceDimension(hosted?.bounds.width ?? 0),
      hostingHeight: Self.traceDimension(hosted?.bounds.height ?? 0),
      geometryWidth: Self.traceDimension(self.hostGeometry.size.width),
      geometryHeight: Self.traceDimension(self.hostGeometry.size.height),
      inputAlphaPercent: Self.traceAlpha(input.alpha),
      hostingAlphaPercent: Self.traceAlpha(hosted?.alpha ?? 0),
      inputHidden: input.isHidden,
      hostingHidden: hosted?.isHidden ?? true,
      hostingInWindow: hosted?.window != nil,
      hostingIntersectsInput: hosted != nil && input.bounds.intersects(hostingFrame),
      visitedSubviews: scanned,
      scanLimited: !stack.isEmpty,
      hostingLayerCount: hosted?.layer.sublayers?.count ?? 0,
      touchSurfaceCount: touchCount,
      touchSurfacesInWindow: touchInWindow,
      touchHitTestCount: touchHitCount,
      letterRowsExpected: self.keyboardState.expectsAlphabeticTouchRows
    )
    let missingRows = probe.letterRowsExpected && !probe.scanLimited
      && probe.hostingInWindow && probe.inputHeight >= 30
      && touchInWindow < 3
    let heightMismatch = probe.hostingInWindow && probe.inputHeight >= 30
      && (abs(probe.inputHeight - probe.expectedHeight) > 2
        || abs(probe.hostingHeight - probe.expectedHeight) > 2)
    let suspicious = !probe.hostingInWindow || probe.inputHidden
      || probe.hostingHidden || probe.inputAlphaPercent < 1
      || probe.hostingAlphaPercent < 1 || !probe.hostingIntersectsInput
      || probe.inputHeight < 30 || probe.hostingHeight < 30 || heightMismatch
      || (touchInWindow > 0 && touchHitCount == 0) || missingRows
    self.recordKeyboardTrace(
      suspicious ? .renderSuspicious : .renderCheckpoint, renderProbe: probe
    )
    if missingRows && !self.missingRowsRefreshAttempted {
      self.missingRowsRefreshAttempted = true
      self.keyboardState.keyboardTouchRowsRecoveryRevision &+= 1
      hosted?.setNeedsLayout()
      hosted?.setNeedsDisplay()
      self.view.setNeedsLayout()
      self.recordKeyboardTrace(.renderRefreshRequested)
      self.scheduleRenderCheckpoint(checkpoint: "afterMissingRowsRefresh")
    }
    #endif
  }

  private static let manualRecoveryWindow: TimeInterval = 60 * 60

  private var canOfferSavedDictationInCurrentField: Bool {
    guard self.dictationStartupVisible, self.viewIfLoaded?.window != nil else { return false }
    let proxy = self.textDocumentProxy
    let contentType = proxy.textContentType
    guard self.suggestionContextAllowed(in: proxy, requireManual: true) else { return false }
    return DictationRecoveryPolicy.canInsertInField(
      isSecure: proxy.isSecureTextEntry != false,
      isPasswordField: contentType == .password || contentType == .newPassword,
      hasSelection: proxy.selectedText?.isEmpty == false
    )
  }

  private func refreshRecoverableDictationOnFieldEligibilityChange() {
    if !self.canOfferSavedDictationInCurrentField {
      self.keyboardState.liveSourcePreview = nil
      self.keyboardState.showsRecoverableDictationReview = false
    }
    guard self.canOfferSavedDictationInCurrentField != self.recoverableDictationFieldAllowed
    else { return }
    self.refreshRecoverableDictation()
  }

  private func refreshRecoverableDictation() {
    self.recoverableDictationFieldAllowed = self.canOfferSavedDictationInCurrentField
    let pending = self.recoverableDictationFieldAllowed ? TranscriptionBridge.readRecoverableDelivery(
      maxAgeSeconds: Self.manualRecoveryWindow, isOwnedByAI: LLMBridge.ownsDelivery
    ) : nil
    if self.recoverableDictationID != pending?.resultID {
      self.keyboardState.showsRecoverableDictationReview = false
    }
    self.recoverableDictationID = pending?.resultID
    let excerpt = pending?.text.trimmingCharacters(in: .whitespacesAndNewlines)
    self.keyboardState.recoverableDictationPreview = excerpt.flatMap { $0.isEmpty ? nil : $0 }
    self.keyboardState.recoverableDictationInsertionUncertain = pending.map {
      ExperimentalLiveTranscription.hasHostInsertionStarted(for: $0.resultID.uuidString)
    } ?? false
    self.keyboardState.recoverableDictationMayContainLiveText = pending.map {
      ExperimentalLiveTranscription.hasHostInsertionStarted(for: $0.sessionToken)
    } ?? false
  }

  private func insertSavedDictationByUser() {
    let settings = SharedSettings()
    settings.synchronize()
    guard self.canOfferSavedDictationInCurrentField,
          !settings.isRecording, !self.keyboardState.isRecording,
          !self.keyboardState.isStartingRecording, !self.keyboardState.isProcessing,
          let delivery = TranscriptionBridge.readRecoverableDelivery(
            maxAgeSeconds: Self.manualRecoveryWindow, isOwnedByAI: LLMBridge.ownsDelivery
          ),
          self.recoverableDictationID == delivery.resultID,
          !LLMBridge.ownsDelivery(delivery.resultID),
          TranscriptionBridge.cancellationToken() != delivery.sessionToken,
          !delivery.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      FeatureDiagnostics.record(.bridge, .rejected,
        failureReason: .destinationUnavailable)
      self.refreshRecoverableDictation()
      return
    }
    guard self.insertFinalDictationWithReceipt(delivery, automatic: false) == .confirmed else {
      self.refreshRecoverableDictation()
      return
    }
    FeatureDiagnostics.record(.bridge, .resumed,
      operationID: delivery.sessionToken, phase: .completed)
    self.keyboardState.dismissFinalOutputPreview()
    self.keyboardState.showsRecoverableDictationReview = false
    self.refreshRecoverableDictation()
  }

  private func copySelectedSavedDictationByUser() {
    let settings = SharedSettings()
    settings.synchronize()
    guard self.canOfferSavedDictationInCurrentField, !settings.isRecording,
          !self.keyboardState.isRecording, !self.keyboardState.isProcessing,
          !self.keyboardState.isStartingRecording,
          let delivery = TranscriptionBridge.readRecoverableDelivery(
            maxAgeSeconds: Self.manualRecoveryWindow, isOwnedByAI: LLMBridge.ownsDelivery
          ), self.recoverableDictationID == delivery.resultID,
          TranscriptionBridge.cancellationToken() != delivery.sessionToken else { return }
    UIPasteboard.general.string = delivery.text
    guard UIPasteboard.general.string == delivery.text else {
      self.keyboardState.showFinalOutputPreview("Copy failed. Original dictation remains saved.", kind: .clipboard)
      return
    }
    let acknowledged = TranscriptionBridge.acknowledgeDelivery(delivery.resultID)
    self.keyboardState.showsRecoverableDictationReview = false
    self.keyboardState.showFinalOutputPreview(acknowledged ? "Saved dictation copied. Paste where intended." : "Result copied. Cleanup pending; retry later.", kind: .clipboard)
    self.refreshRecoverableDictation()
    self.refreshRecoverableLLMResult()
  }

  private func insertFinalDictationWithReceipt(_ delivery: DictationDelivery,
    automatic: Bool) -> FinalDictationDeliveryGate.Outcome {
    guard let focus = self.currentDictationFocus(),
          !automatic || self.dictationFocus?.matches(focus) == true,
          TranscriptionBridge.cancellationToken() != delivery.sessionToken,
          !LLMBridge.ownsDelivery(delivery.resultID) else { return .notAttempted }
    let proxy = self.textDocumentProxy
    let isAddressField = proxy.keyboardType == .URL || proxy.keyboardType == .emailAddress
    let separators = DictationSpacing.separators(for: delivery.text,
      before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput,
      isAddressField: isAddressField)
    guard focus.matches(self.currentDictationFocus()) else { return .notAttempted }
    let payload = separators.leading + delivery.text + separators.trailing
    let expected = focus.appending(payload)
    let outcome = FinalDictationDeliveryGate.attempt(before: focus, expected: expected,
      claim: { ExperimentalLiveTranscription.claimHostInsertion(for: delivery.resultID.uuidString) },
      write: {
        if automatic { self.dictationFocus = expected }
        proxy.insertText(payload)
        self.previousSpaceTap = nil
        self.refreshHostInputTraits()
      }, verify: { self.currentDictationFocus() },
      acknowledge: { TranscriptionBridge.acknowledgeDelivery(delivery.resultID) })
    if automatic { self.dictationFocus = nil }
    if outcome != .confirmed {
      FeatureDiagnostics.record(.bridge, .fallback, failureReason: .awaitingUserInsertion,
        operationID: delivery.sessionToken)
      self.refreshRecoverableDictation()
    }
    return outcome
  }

  private func currentDictationFocus() -> DictationRequestPolicy.Focus? {
    let proxy = self.textDocumentProxy
    guard self.dictationStartupVisible, self.viewIfLoaded?.window != nil,
          self.suggestionContextAllowed(in: proxy, requireManual: true),
          proxy.isSecureTextEntry == false, proxy.selectedText?.isEmpty != false,
          let document = self.availableDocumentIdentifier() else { return nil }
    let before = proxy.documentContextBeforeInput, after = proxy.documentContextAfterInput
    guard before != nil || after != nil || !proxy.hasText else { return nil }
    return DictationRequestPolicy.Focus(
      document: document, epoch: self.keyboardState.documentEpoch,
      before: before, after: after
    )
  }

  /// Only completed non-overlapping recognition segments, never provisional
  /// rewrite/translation output. One in-memory owner plus a durable receipt
  /// prevents duplicate text after an uncertain host mutation or process death.
  func appendVerifiedLiveSegment(_ cumulative: String, token: String) {
    let settings = SharedSettings()
    guard !settings.voiceOutputConfiguration.needsLLM,
          !self.keyboardState.defaultLLMActionSelection.isSet,
          self.dictationRequestToken == token, settings.dictationSessionToken == token,
          settings.isRecording, !settings.dictationCancellationRequested,
          TranscriptionBridge.cancellationToken() != token,
          let current = self.currentDictationFocus(),
          self.dictationFocus?.matches(current) == true,
          self.dictationDocumentID == current.document,
          settings.dictationDestinationEpoch == current.epoch,
          DictationRequestPolicy.isSameDestination(
            sessionToken: token, document: current.document,
            fingerprint: settings.dictationDestinationFingerprint
          ) else { return }
    let proxy = self.textDocumentProxy
    let first = self.liveDraft == nil
    // An initially empty verified composer or a positively known trailing
    // caret may accept live text. Missing context in a nonempty field is not
    // proof that the caret is at its end. Subsequent owned appends still
    // require the exact verified focus receipt.
    let before = proxy.documentContextBeforeInput
    let after = proxy.documentContextAfterInput
    guard before != nil || !proxy.hasText,
          after?.isEmpty == true || (after == nil && (!first || !proxy.hasText)) else { return }
    var draft = self.liveDraft ?? LiveHostDraft(token: token)
    guard let suffix = draft.suffix(for: cumulative, token: token), !suffix.isEmpty else { return }
    let leading = first ? DictationSpacing.separators(
      for: suffix, before: proxy.documentContextBeforeInput,
      after: proxy.documentContextAfterInput, isAddressField: false
    ).leading : ""
    let payload = leading + suffix
    let expected = current.appending(payload)
    if first {
      guard ExperimentalLiveTranscription.claimHostInsertion(for: token) else { return }
    }
    // Reserve in memory before invoking UIKit (callbacks may synchronously fire).
    self.liveDraft = draft
    self.dictationFocus = expected
    proxy.insertText(payload)
    self.refreshHostInputTraits()
    guard expected.matches(self.currentDictationFocus()) else {
      self.dictationFocus = nil
      return
    }
    self.dictationFocus = expected
    draft.confirm(cumulative, token: token)
    self.liveDraft = draft
    if first { LiveDictationLatency.mark(.firstHostInsert, token: token) }
  }

  private func finishVerifiedLiveDraft(_ delivery: DictationDelivery) -> Bool {
    guard var draft = self.liveDraft, !draft.source.isEmpty,
          let suffix = draft.suffix(for: delivery.text, token: delivery.sessionToken),
          let current = self.currentDictationFocus(),
          self.dictationFocus?.matches(current) == true else { return false }
    // Retain a divergent or uncertain final transcript for explicit recovery.
    // The existing durable live-insert claim already prevents automatic replay
    // after interruption; do not remove the final delivery before verifying
    // its owned suffix actually reached this caret.
    if !suffix.isEmpty {
      let expected = current.appending(suffix)
      self.dictationFocus = expected
      self.textDocumentProxy.insertText(suffix)
      self.refreshHostInputTraits()
      guard expected.matches(self.currentDictationFocus()) else {
        self.dictationFocus = nil
        return false
      }
      draft.confirm(delivery.text, token: delivery.sessionToken)
      self.liveDraft = draft
      self.dictationFocus = expected
    }
    guard TranscriptionBridge.acknowledgeDelivery(delivery.resultID) else { return false }
    self.dictationFocus = nil
    self.liveDraft = nil
    self.keyboardState.dismissFinalOutputPreview()
    FeatureDiagnostics.record(.bridge, .completed, operationID: delivery.sessionToken, phase: .completed)
    return true
  }

  private func invalidateChangedDictationFocus() {
    if let focus = self.dictationFocus, focus != self.currentDictationFocus() {
      self.dictationFocus = nil
    }
  }

  func dictationAutoActionStillFocused(token: String?) -> Bool {
    guard let token, token == self.dictationRequestToken,
          token != TranscriptionBridge.cancellationToken() else { return false }
    return self.dictationFocus?.matches(self.currentDictationFocus()) == true
  }

  @discardableResult
  func insertTranscribedText() -> Bool {
    guard self.dictationStartupVisible, self.viewIfLoaded?.window != nil else { return false }
    defer { self.refreshRecoverableDictation() }
    let delivery = self.dictationRequestToken.flatMap { token in
      TranscriptionBridge.readDelivery(matching: token,
        destinationEpoch: self.keyboardState.documentEpoch)
        ?? TranscriptionBridge.readDelivery(matching: token, allowAnyDestination: true)
    }
    guard let delivery, !delivery.text.isEmpty else {
      DiagnosticLog.write("keyboard: NO TEXT available to insert")
      let settings = SharedSettings()
      settings.synchronize()
      if settings.dictationSessionToken == nil,
         let outcome = settings.lastDictationOutcome(for: self.dictationRequestToken) {
        self.keyboardState.dictationOutcome = outcome
      }
      return false
    }
    defer { self.refreshRecoverableLLMResult() }
    let text = delivery.text
    let settings = SharedSettings()
    settings.synchronize()
    let currentDocument = self.availableDocumentIdentifier()
    let matchesDocument = delivery.canInsert(
      requestToken: self.dictationRequestToken,
      currentEpoch: self.keyboardState.documentEpoch
    ) && self.dictationDocumentID != nil
      && currentDocument == self.dictationDocumentID
      && self.dictationFocus?.matches(self.currentDictationFocus()) == true
      && DictationRequestPolicy.isSameDestination(
        sessionToken: self.dictationRequestToken, document: currentDocument,
        fingerprint: settings.dictationDestinationFingerprint
      )
    guard !settings.dictationCancellationRequested,
          TranscriptionBridge.cancellationToken() != delivery.sessionToken,
          matchesDocument else {
      let reason: FeatureDiagnostics.FailureReason = currentDocument == nil
        ? .destinationUnavailable
        : (self.dictationDocumentID == nil ? .destinationOwnerLost : .destinationChanged)
      FeatureDiagnostics.record(.bridge, .rejected,
        failureReason: reason,
        operationID: delivery.sessionToken, phase: .rejected)
      return true
    }
    if ExperimentalLiveTranscription.hasHostInsertionStarted(for: delivery.sessionToken) {
      if self.finishVerifiedLiveDraft(delivery) { return true }
      FeatureDiagnostics.record(.bridge, .fallback,
        failureReason: .awaitingUserInsertion, operationID: delivery.sessionToken)
      return true
    }
    FeatureDiagnostics.record(.bridge, .started)
    self.keyboardState.dictationOutcome = nil
    if !self.isPerformingHistoryNavigation {
      self.keyboardState.clearLLMHistory()
    }

    if LLMBridge.ownsDelivery(delivery.resultID) {
      FeatureDiagnostics.record(.bridge, .resumed, operationID: delivery.sessionToken)
      return true
    }
    if self.autoApplyLLMIfNeeded(directText: text, sourceDeliveryID: delivery.resultID) {
      FeatureDiagnostics.record(.bridge, .queued)
      return true
    }

    DiagnosticLog.write("keyboard: inserting \(text.count) chars into textDocumentProxy")
    guard self.insertFinalDictationWithReceipt(delivery, automatic: true) == .confirmed else { return true }
    LiveDictationLatency.mark(.firstHostInsert, token: delivery.sessionToken)
    FeatureDiagnostics.record(.bridge, .completed,
      operationID: delivery.sessionToken, phase: .completed)
    self.keyboardState.dismissFinalOutputPreview()
    return true
  }

  func pingMainAppForSessionStatus() {
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestSessionStatus)
  }

  private static let staleFallbackTimeout: TimeInterval = 2.0

  private static var transcriptionObserver: DarwinNotificationObserver?
  private static var voiceProgressObserver: DarwinNotificationObserver?
  private static var chromePreferencesObserver: DarwinNotificationObserver?
  private static var dictationStartedObserver: DarwinNotificationObserver?
  private static var dictationStoppedObserver: DarwinNotificationObserver?
  private static var sessionStartedObserver: DarwinNotificationObserver?
  private static var sessionEndedObserver: DarwinNotificationObserver?
  private static var modelLoadingFailedObserver: DarwinNotificationObserver?

  private var heightConstraint: NSLayoutConstraint?
  private var hostingHeightConstraint: NSLayoutConstraint?
  private var actionBarVisible = false

  private var hostingController: UIHostingController<KeyboardView>?
  private let hostGeometry = KeyboardHostGeometry()
  private var staleFallbackTimer: Timer?
  var stoppedBeforeCaptureToken: String?
  private var warmStartSessionAcknowledged = false
  private var lastSyncedFullAccess = false
  private var hasPerformedInitialFullAccessSync = false
  private var hasDeferredAppearanceInsert = false
  private let pingValidator = PingValidator()

  private func syncFullAccessIfChanged() {
    let current = self.hasFullAccess
    self.keyboardState.hasFullAccess = current
    let settings = SharedSettings()
    settings.defaults.set(CFAbsoluteTimeGetCurrent(), forKey: SharedKey.keyboardProbeTimestamp)
    settings.defaults.set(current, forKey: SharedKey.keyboardProbeFullAccess)
    settings.defaults.set(AppGroup.containerURL != nil, forKey: SharedKey.keyboardProbeGroupAvailable)
    settings.defaults.set(Bundle.main.infoDictionary?["AltboardBuildSHA"] as? String ?? "unstamped",
      forKey: SharedKey.keyboardBuildSHA)
    settings.hasFullAccess = current
    settings.synchronize()
    guard !self.hasPerformedInitialFullAccessSync || current != self.lastSyncedFullAccess else { return }
    self.hasPerformedInitialFullAccessSync = true
    self.lastSyncedFullAccess = current
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.fullAccessChanged)
  }

  private func setupTranscriptionObserver() {
    Self.transcriptionObserver?.stopObserving()
    Self.transcriptionObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.transcriptionReady
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        vc.keyboardState.syncDictationLock()
        if vc.insertTranscribedText() {
          vc.finalizeProcessingPipeline()
        } else {
          vc.keyboardState.syncVoiceProcessingProgress()
          vc.resumeProcessingTimeoutIfNeeded()
        }
      }
    }
  }

  private func setupVoiceProgressObserver() {
    Self.voiceProgressObserver?.stopObserving()
    Self.voiceProgressObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.voiceProgressUpdated
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.keyboardState.syncVoiceProcessingProgress()
        vc.resumeDictationStartupIfNeeded()
        vc.resumeProcessingTimeoutIfNeeded()
      }
    }
  }

  private func setupChromePreferencesObserver() {
    Self.chromePreferencesObserver?.stopObserving()
    Self.chromePreferencesObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.keyboardChromePreferencesChanged
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance, vc.viewIfLoaded?.window != nil else { return }
        vc.keyboardState.syncChromePreferences()
      }
    }
  }

  private func setupInputModeObserver() {
    #if !APPSTORE
    NotificationCenter.default.addObserver(
      self, selector: #selector(inputModeDidChange),
      name: UITextInputMode.currentInputModeDidChangeNotification,
      object: nil
    )
    #endif
  }

  @objc private func inputModeDidChange() {
    guard self.viewIfLoaded?.window != nil else { return }
    self.lastObservedDocumentInputModeLanguage = self.textDocumentProxy.documentInputMode?.primaryLanguage
    self.recordKeyboardTrace(.inputModeChanged)
  }

  private func setupForegroundObserver() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.hostDidEnterForeground),
      name: UIApplication.willEnterForegroundNotification,
      object: nil,
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(self.hostDidEnterBackground),
      name: UIApplication.didEnterBackgroundNotification, object: nil
    )
  }

  @objc
  private func hostDidEnterBackground() {
    KeyboardHaptics.suspend(owner: self.keyboardState)
    self.dictationStartupVisible = false
    self.dictationFocus = nil
    self.pauseDictationStartup()
    self.stopVoiceSessionActivity()
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = nil
    self.pingValidator.cancel()
    self.pauseProcessingTimeout()
  }

  @objc
  private func hostDidEnterForeground() {
    guard self.viewIfLoaded?.window != nil else { return }
    self.dictationStartupVisible = true
    self.syncFullAccessIfChanged()
    self.keyboardState.refresh()
    self.recoverActiveDictationAfterReentry()
    self.applyExperimentalLiveUpdate()
    self.startVoiceSessionActivity()
    self.resumeDictationStartupIfNeeded()
    self.refreshHostInputTraits()
    self.keyboardState.keyboardAppearanceRevision &+= 1
    self.updateKeyboardHeight(actionBarVisible: false)
    if Self.activeInstance === self {
      KeyboardHaptics.prepare(owner: self.keyboardState, visible: true)
    }
    if self.keyboardState.isRecording {
      self.keyboardState.startLevelPolling()
    }
    self.keyboardState.syncOnboardingPractice(hostProcessID: self.hostProcess?.pid)
    self.pingValidator.startIfNeeded(for: self.keyboardState)
    self.pingMainAppForSessionStatus()
    self.keyboardState.appearedAt = CFAbsoluteTimeGetCurrent()
    self.resumeProcessingTimeoutIfNeeded()
    if self.insertTranscribedText() { self.finalizeProcessingPipeline() }
    self.checkForPendingLLMResult()
  }

  private func setupSessionObservers() {
    Self.dictationStartedObserver?.stopObserving()
    Self.dictationStoppedObserver?.stopObserving()
    Self.dictationStartedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.dictationStarted
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        let settings = SharedSettings()
        settings.synchronize()
        vc.recoverActiveDictationAfterReentry()
        guard DictationRequestPolicy.mayShowRecording(
          requestToken: vc.dictationRequestToken, currentToken: settings.dictationSessionToken,
          cancelled: settings.dictationCancellationRequested,
          recording: settings.isRecording, sessionActive: settings.isSessionActive,
          captureAcknowledged: true, heartbeat: settings.mainAppHeartbeat,
          now: CFAbsoluteTimeGetCurrent()
        ) else { return }
        vc.finishDictationStartup(for: settings.dictationSessionToken)
        vc.stoppedBeforeCaptureToken = nil
        vc.keyboardState.syncVoiceProcessingProgress()
        guard !vc.keyboardState.isProcessing else { return }
        vc.staleFallbackTimer?.invalidate()
        vc.staleFallbackTimer = nil
        vc.pingValidator.cancel()
        vc.cancelProcessingTimeout()
        vc.keyboardState.isProcessing = false
        vc.keyboardState.voiceProcessingProgress = nil
        if !vc.keyboardState.isRecording {
          vc.keyboardState.clearFinalOutputPreview()
        }
        vc.keyboardState.isRecording = true
        vc.warmStartSessionAcknowledged = true
        vc.keyboardState.recordingStartedAt = SharedSettings().recordingStartedAt
        vc.keyboardState.isStartingRecording = false
        if !vc.isPerformingHistoryNavigation {
          vc.keyboardState.clearLLMHistory()
        }
        vc.keyboardState.isSessionActive = true
        vc.applyExperimentalLiveUpdate()
        if vc.viewIfLoaded?.window != nil { vc.keyboardState.startLevelPolling() }
      }
    }

    Self.dictationStoppedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.dictationStopped
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        let settings = SharedSettings()
        settings.synchronize()
        guard !settings.isRecording else { return }
        guard settings.dictationSessionToken == nil else {
          vc.keyboardState.syncVoiceProcessingProgress()
          vc.resumeProcessingTimeoutIfNeeded()
          return
        }
        vc.cancelProcessingTimeout()
        vc.staleFallbackTimer?.invalidate()
        vc.staleFallbackTimer = nil
        vc.keyboardState.stopLevelPolling()
        vc.keyboardState.liveSourcePreview = nil
        vc.keyboardState.isRecording = false
        vc.keyboardState.recordingStartedAt = 0
        vc.keyboardState.isStartingRecording = false
        vc.keyboardState.syncModelLoading()
        vc.keyboardState.syncDictationLock()
        vc.insertTranscribedText()
        vc.finalizeProcessingPipeline()
      }
    }

    self.setupSessionLifecycleObservers()
    self.setupModelLoadingObservers()
  }

  func finalizeProcessingPipeline() {
    self.finishDictationStartup(for: self.dictationRequestToken)
    self.cancelProcessingTimeout()
    self.keyboardState.isRecording = false
    self.keyboardState.isStartingRecording = false
    self.keyboardState.recordingStartedAt = 0
    self.keyboardState.stopLevelPolling()
    self.keyboardState.voiceProcessingProgress = nil
    self.keyboardState.isProcessing = false
    self.refreshRecoverableLLMResult()
    if self.keyboardState.isLLMProcessing {
      self.startProcessingTimeout()
    }
  }

  private func deletePreviousWord() {
    self.previousSpaceTap = nil
    let proxy = self.textDocumentProxy
    guard self.suggestionContextAllowed(in: proxy, requireManual: true) else { proxy.deleteBackward(); return }
    let context = proxy.documentContextBeforeInput ?? ""
    guard !context.isEmpty else {
      self.textDocumentProxy.deleteBackward()
      return
    }
    var chars = Array(context)
    var count = 0
    while let last = chars.last, last.isWhitespace {
      chars.removeLast()
      count += 1
    }
    while let last = chars.last, !last.isWhitespace {
      chars.removeLast()
      count += 1
    }
    for _ in 0..<max(1, count) { self.textDocumentProxy.deleteBackward() }
    if !self.isPerformingHistoryNavigation { self.keyboardState.clearLLMHistory() }
  }

  private func deleteAllText() {
    let proxy = self.textDocumentProxy
    guard self.suggestionContextAllowed(in: proxy, requireManual: true) else { return }
    for _ in 0..<4_096 {
      guard let before = proxy.documentContextBeforeInput, !before.isEmpty else { break }
      proxy.deleteBackward()
      guard proxy.documentContextBeforeInput != before else { break }
    }
    KeyboardTouchLearning.shared.invalidate()
    if !self.isPerformingHistoryNavigation {
      self.keyboardState.clearLLMHistory()
    }
  }

  func prepareDictationDestination() {
    let settings = SharedSettings()
    self.dictationRequestToken = settings.dictationSessionToken
    self.liveDraft = nil
    self.refreshHostInputTraits()
    self.dictationFocus = self.currentDictationFocus()
    self.dictationDocumentID = self.dictationFocus?.document
    settings.dictationDestinationEpoch = self.dictationDocumentID == nil
      ? nil : self.keyboardState.documentEpoch
    settings.dictationDestinationFingerprint = DictationRequestPolicy.destinationFingerprint(
      sessionToken: self.dictationRequestToken, document: self.dictationDocumentID
    )
    settings.dictationOriginProcessMarker = DictationRequestPolicy.originProcessMarker(
      token: self.dictationRequestToken, process: self.hostProcess
    )
    settings.synchronize()
  }

  func recoverActiveDictationAfterReentry() {
    let settings = SharedSettings()
    settings.synchronize()
    let progress = TranscriptionBridge.readVoiceProgress()
    let finalizing = progress?.isCurrent(for: settings.dictationSessionToken,
      cancelled: settings.dictationCancellationRequested) == true
    let stopPending = settings.dictationSessionToken != nil
      && TranscriptionBridge.stopToken() == settings.dictationSessionToken
    let startupRequest = DictationStartupPolicy.request(
      for: settings.dictationSessionToken, defaults: settings.defaults
    )
    guard !settings.dictationCancellationRequested,
          (settings.isRecording || settings.isKeyboardRequestRecent() || finalizing
            || stopPending || startupRequest != nil),
          let token = settings.dictationSessionToken,
          UUID(uuidString: token) != nil else { return }
    let document = self.availableDocumentIdentifier()
    let sameField = DictationRequestPolicy.isSameDestination(
      sessionToken: token, document: document,
      fingerprint: settings.dictationDestinationFingerprint
    )
    if finalizing || stopPending {
      self.keyboardState.isRecording = false
      self.keyboardState.isStartingRecording = false
      self.keyboardState.isProcessing = true
      self.keyboardState.syncVoiceProcessingProgress()
    } else if startupRequest != nil {
      self.keyboardState.isStartingRecording = true
    }
    if self.dictationRequestToken == token,
       self.dictationDocumentID == document, sameField,
       self.keyboardState.documentEpoch == settings.dictationDestinationEpoch {
      return
    }
    if self.dictationRequestToken != token {
      self.liveDraft = nil
      self.liveTranscriptionRevision = 0
      self.keyboardState.liveSourcePreview = nil
    }
    self.dictationRequestToken = token
    if sameField, let epoch = settings.dictationDestinationEpoch {
      self.dictationDocumentID = document
      self.keyboardState.documentEpoch = epoch
    } else {
      self.dictationDocumentID = nil
      self.dictationFocus = nil
      FeatureDiagnostics.record(.bridge, .fallback, operationID: token)
    }
    self.keyboardState.syncVoiceSessionReadiness()
    self.keyboardState.isRecording = false
    self.keyboardState.isStartingRecording = !self.keyboardState.isProcessing
      && (settings.isKeyboardRequestRecent() || startupRequest != nil)
    self.keyboardState.recordingStartedAt = 0
  }

  private func startDictationViaDarwin() {
    let settings = SharedSettings()
    settings.synchronize()
    self.keyboardState.syncVoiceProcessingProgress()
    guard self.hasFullAccess, !self.keyboardState.isProcessing else { return }
    if settings.isRecording && settings.isSessionActive
        && !settings.dictationCancellationRequested,
       let token = settings.dictationSessionToken,
       UUID(uuidString: token) != nil {
      self.recoverActiveDictationAfterReentry()
      self.keyboardState.isRecording = false
      self.keyboardState.isStartingRecording = true
      self.keyboardState.stopLevelPolling()
      self.warmStartSessionAcknowledged = false
      self.beginDictationStartup(token: token)
      self.pingMainAppForSessionStatus()
      self.verifyReenteredRecording(token: token)
      return
    }
    self.beginFreshDictation()
  }

  private func beginFreshDictation() {
    let settings = SharedSettings()
    settings.synchronize()
    guard !self.keyboardState.isProcessing, !self.keyboardState.isRecording,
          !self.keyboardState.isStartingRecording else { return }
    self.stoppedBeforeCaptureToken = nil
    self.keyboardState.dictationOutcome = nil
    self.saveHostBundleId()
    self.keyboardState.isStartingRecording = true
    let token = UUID().uuidString
    self.liveTranscriptionRevision = 0
    self.keyboardState.liveSourcePreview = nil
    settings.setLastDictationOutcome(nil, for: settings.dictationSessionToken)
    settings.dictationSessionToken = token
    LiveDictationLatency.begin(token: token)
    self.prepareDictationDestination()
    settings.dictationCancellationRequested = false
    settings.synchronize()
    self.warmStartSessionAcknowledged = false
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = nil
    self.beginDictationStartup(token: token)
    let direct = DictationRequestPolicy.shouldRequestWarmSession(
      keyboardActive: self.keyboardState.isSessionActive,
      appActive: settings.isSessionActive,
      heartbeat: settings.mainAppHeartbeat,
      now: CFAbsoluteTimeGetCurrent(),
      practiceFocused: HistoryKeyboardTestSession.isFocused,
      modelLoading: settings.isModelLoading
    )
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStartDictation)
    self.pingMainAppForSessionStatus()
    self.scheduleWarmStartCheck(
      token: token, retryCount: 0,
      timeout: direct ? Self.staleFallbackTimeout : 0.8
    )
  }

  private func verifyReenteredRecording(token: String) {
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = Timer.scheduledTimer(
      withTimeInterval: Self.staleFallbackTimeout, repeats: false
    ) { [weak self] _ in
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.staleFallbackTimer = nil
        let settings = SharedSettings()
        settings.synchronize()
        guard self.viewIfLoaded?.window != nil,
              DictationRequestPolicy.isCurrent(
                started: token, current: settings.dictationSessionToken,
                cancelled: settings.dictationCancellationRequested
              ),
              !self.warmStartSessionAcknowledged,
              !self.keyboardState.isRecording,
              !self.keyboardState.isProcessing else { return }
        guard DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
          requestToken: token, currentToken: settings.dictationSessionToken,
          cancelled: settings.dictationCancellationRequested,
          acknowledged: self.warmStartSessionAcknowledged,
          heartbeat: settings.mainAppHeartbeat, now: CFAbsoluteTimeGetCurrent()
        ) else {
          self.resumeDictationStartupIfNeeded()
          FeatureDiagnostics.record(.speech, .blocked,
            failureReason: .warmStartUnacknowledged, operationID: token)
          return
        }
        FeatureDiagnostics.record(.speech, .fallback,
          failureReason: .warmStartUnacknowledged, operationID: token)
        self.finishDictationStartup(for: token)
        self.keyboardState.isSessionActive = false
        self.keyboardState.isRecording = false
        self.keyboardState.isStartingRecording = false
        self.dictationRequestToken = nil
        self.dictationDocumentID = nil
        self.beginFreshDictation()
      }
    }
  }

  private func scheduleWarmStartCheck(
    token: String, retryCount: Int, timeout: TimeInterval? = nil
  ) {
    self.staleFallbackTimer?.invalidate()
    guard !HistoryKeyboardTestSession.isFocused else { return }
    self.staleFallbackTimer = Timer.scheduledTimer(
      withTimeInterval: timeout ?? Self.staleFallbackTimeout, repeats: false
    ) { [weak self] _ in
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.staleFallbackTimer = nil
        let settings = SharedSettings()
        settings.synchronize()
        let now = CFAbsoluteTimeGetCurrent()
        self.keyboardState.syncVoiceProcessingProgress()
        guard DictationRequestPolicy.isCurrent(
          started: token, current: settings.dictationSessionToken,
          cancelled: settings.dictationCancellationRequested
        ), self.viewIfLoaded?.window != nil, !self.keyboardState.isRecording,
          !self.keyboardState.isProcessing else {
          self.resumeDictationStartupIfNeeded()
          return
        }

        let audioAlive = settings.isSessionActive
          && DictationRequestPolicy.hasRecentAudioHeartbeat(
            settings.mainAppHeartbeat, now: now
          )
        if (audioAlive || settings.isSessionActive || settings.isModelLoading)
            && retryCount == 0 {
          FeatureDiagnostics.record(.speech, .fallback)
          DiagnosticLog.write("keyboard: retrying warm dictation request")
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStartDictation)
          self.scheduleWarmStartCheck(token: token, retryCount: 1)
          return
        }
        if settings.isModelLoading && audioAlive {
          self.resumeDictationStartupIfNeeded()
          return
        }
        if DictationRequestPolicy.shouldOpenColdFallback(
          requestToken: token, currentToken: settings.dictationSessionToken,
          cancelled: settings.dictationCancellationRequested,
          keyboardVisible: true, recording: self.keyboardState.isRecording,
          appAcknowledged: self.warmStartSessionAcknowledged,
          heartbeat: settings.mainAppHeartbeat, now: now
        ) {
          FeatureDiagnostics.record(.speech, .fallback,
            failureReason: .warmStartUnacknowledged, operationID: token)
          self.openDictateDeepLinkFallback(reason: "no active audio engine")
          return
        }
        self.resumeDictationStartupIfNeeded()
        DiagnosticLog.write("keyboard: awaiting request-scoped capture acknowledgment")
      }
    }
  }

  private func openDictateDeepLinkFallback(reason _: String) {
    let settings = SharedSettings()
    #if APPSTORE
    self.cancelDictationViaDarwin()
    self.keyboardState.dictationOutcome = .sessionRequired
    #else
    guard let token = self.dictationRequestToken,
          token == settings.dictationSessionToken else { return }
    self.dictationFocus = nil
    settings.keyboardRequestedDictationAt = CFAbsoluteTimeGetCurrent()
    settings.keyboardRequestedDictation = true
    settings.synchronize()
    self.keyboardState.isStartingRecording = true
    guard let url = DeepLink.dictateURL(token: token) else { return }
    if let openAction = self.keyboardState.openURLAction {
      openAction(url)
    } else {
      self.openURL(url)
    }
    #endif
  }

}

extension KeyboardViewController {

  func cancelDictationViaDarwin() {
    if self.dictationRequestToken == nil { self.recoverActiveDictationAfterReentry() }
    self.finishDictationStartup(for: self.dictationRequestToken)
    self.dictationFocus = nil
    self.liveDraft = nil
    self.keyboardState.liveSourcePreview = nil
    self.keyboardState.voiceProcessingProgress = nil
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = nil
    self.warmStartSessionAcknowledged = false
    self.cancelProcessingTimeout()
    self.keyboardState.isStartingRecording = false
    self.keyboardState.isRecording = false
    self.keyboardState.recordingStartedAt = 0
    self.keyboardState.isProcessing = false
    self.keyboardState.stopLevelPolling()
    let settings = SharedSettings()
    let cancelled = self.dictationRequestToken
    settings.synchronize()
    TranscriptionBridge.requestCancellation(for: cancelled)
    if let cancelled {
      FeatureDiagnostics.record(.speech, .cancelled, operationID: cancelled, phase: .cancelled)
    }
    if OperationPolicy.ownsCancellation(requested: cancelled, active: settings.dictationSessionToken) {
      _ = MicrophoneHoldStopIntent.consume(for: cancelled, defaults: settings.defaults)
      settings.keyboardRequestedDictation = false
      settings.dictationCancellationRequested = true
      settings.dictationDestinationEpoch = nil
      settings.dictationDestinationFingerprint = nil
      settings.dictationOriginProcessMarker = nil
      settings.synchronize()
    }
    self.dictationRequestToken = nil
    self.dictationDocumentID = nil
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestCancelDictation)
  }

  func stopDictationViaDarwin() {
    if self.dictationRequestToken == nil { self.recoverActiveDictationAfterReentry() }
    self.finishDictationStartup(for: self.dictationRequestToken)
    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = nil
    self.saveHostBundleId()
    if self.keyboardState.isStartingRecording && !self.warmStartSessionAcknowledged {
      let settings = SharedSettings()
      settings.synchronize()
      guard let token = self.dictationRequestToken,
            settings.dictationSessionToken == token,
            !settings.dictationCancellationRequested else { return }
      if DictationCapturePolicy.shouldCancelUnarmedHeldStop(
        starting: self.keyboardState.isStartingRecording,
        keyboardAcknowledged: self.warmStartSessionAcknowledged,
        appAcknowledged: settings.isRecording
      ) {
        self.cancelDictationViaDarwin()
        self.keyboardState.dictationOutcome = .activationFailed
        return
      }
      self.stoppedBeforeCaptureToken = self.dictationRequestToken
    }
    self.keyboardState.isRecording = false
    self.keyboardState.isStartingRecording = false
    self.keyboardState.recordingStartedAt = 0
    self.keyboardState.isProcessing = true
    self.keyboardState.syncVoiceProcessingProgress()
    self.keyboardState.syncModelLoading()
    self.keyboardState.stopLevelPolling()
    TranscriptionBridge.requestStop(for: self.dictationRequestToken)
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStopDictation)
    self.startProcessingTimeout()
  }

  private func setupSessionLifecycleObservers() {
    Self.sessionStartedObserver?.stopObserving()
    Self.sessionEndedObserver?.stopObserving()
    Self.sessionStartedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.sessionStarted
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        let isProc = vc.keyboardState.isProcessing
        vc.pingValidator.cancel()
        vc.keyboardState.syncVoiceSessionReadiness()
        if isProc || vc.keyboardState.isLLMProcessing {
          vc.receivedPingDuringProcessing = true
        } else {
          vc.cancelProcessingTimeout()
        }
      }
    }

    Self.sessionEndedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.sessionEnded
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        let finalizing = vc.keyboardState.isProcessing
        if !finalizing { vc.cancelProcessingTimeout() }
        vc.keyboardState.stopLevelPolling()
        vc.warmStartSessionAcknowledged = false
        vc.keyboardState.isSessionActive = false
        vc.keyboardState.isRecording = false
        vc.keyboardState.recordingStartedAt = 0
        vc.keyboardState.isStartingRecording = false
        vc.keyboardState.isProcessing = finalizing
        vc.resumeDictationStartupIfNeeded()
        if finalizing { vc.startProcessingTimeout() }
      }
    }
  }

  private func setupModelLoadingObservers() {
    Self.modelLoadingFailedObserver?.stopObserving()
    Self.modelLoadingFailedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.modelLoadingFailed
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.resetProcessingState()
      }
    }
  }
}

extension KeyboardViewController {

  func updateKeyboardHeight(actionBarVisible: Bool) {
    self.actionBarVisible = actionBarVisible
    self.applyKeyboardHeight()
  }

  private func setupKeyboardView() {
    guard self.hostingController == nil else { return }
    let proxy = self.makeKeyboardProxy()
    let keyboardView = KeyboardView(proxy: proxy, keyboardState: self.keyboardState)
    let hosting = UIHostingController(rootView: keyboardView)
    hosting.safeAreaRegions = []
    hosting.view.backgroundColor = .clear
    hosting.view.isOpaque = false
    hosting.view.translatesAutoresizingMaskIntoConstraints = false

    self.addChild(hosting)
    self.view.addSubview(hosting.view)
    hosting.didMove(toParent: self)

    let kind = self.keyboardState.effectiveTypingKind
    let initialHeight = KeyboardMetrics.totalHeight(actionBarVisible: false, kind: kind)
    let hostingHeight = hosting.view.heightAnchor.constraint(equalToConstant: initialHeight)
    NSLayoutConstraint.activate([
      hosting.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
      hosting.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
      hosting.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
      hostingHeight,
    ])
    self.hostingHeightConstraint = hostingHeight

    self.hostingController = hosting
    self.recordKeyboardTrace(.hostingMounted)
  }

  private func applyKeyboardHeight() {
    let target = KeyboardMetrics.totalHeight(
      actionBarVisible: self.actionBarVisible,
      kind: self.keyboardState.effectiveTypingKind
    )
    let outerNeedsUpdate = self.heightConstraint.map { $0.constant != target } ?? false
    let hostingNeedsUpdate = self.hostingHeightConstraint.map { $0.constant != target } ?? false
    guard outerNeedsUpdate || hostingNeedsUpdate else { return }
    self.heightConstraint?.constant = target
    self.hostingHeightConstraint?.constant = target
    UIView.performWithoutAnimation {
      self.view.layoutIfNeeded()
      self.view.superview?.layoutIfNeeded()
    }
  }

  private func applyTrailingTextReplacement(
    _ typed: String, with replacement: String, in document: any UITextDocumentProxy
  ) {
    self.previousSpaceTap = nil
    for _ in typed { document.deleteBackward() }
    document.insertText(replacement)
    self.refreshHostInputTraits()
  }

  private func currentShapeLiteralCaret() -> ChineseShapeBoundaryPolicy.Caret? {
    let proxy = self.textDocumentProxy
    let contentType = proxy.textContentType
    guard self.dictationStartupVisible, self.viewIfLoaded?.window != nil,
          self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
          self.suggestionContextAllowed(in: proxy, requireManual: true),
          proxy.isSecureTextEntry != true, contentType != .password, contentType != .newPassword,
          contentType != .oneTimeCode, proxy.selectedText?.isEmpty != false,
          let document = self.availableDocumentIdentifier() else { return nil }
    let before = proxy.documentContextBeforeInput
    let after = proxy.documentContextAfterInput
    guard before != nil || after != nil || !proxy.hasText else { return nil }
    return .init(document: document, epoch: self.keyboardState.documentEpoch,
                 before: before, after: after)
  }

  private func currentExplicitLatinAnchor(_ typed: String, in document: any UITextDocumentProxy) -> LatinWordSuggestionPolicy.ExplicitAnchor? {
    let contentType = document.textContentType
    // A render snapshot is read-only and does not depend on the microphone
    // lifecycle. Actual commit still revalidates the live keyboard window.
    guard self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions,
          self.suggestionContextAllowed(in: document),
          document.isSecureTextEntry != true, contentType != .password, contentType != .newPassword,
          contentType != .oneTimeCode,
          let before = document.documentContextBeforeInput else { return nil }
    let after = document.documentContextAfterInput
    guard LatinWordSuggestionPolicy.canReplaceExplicitWord(
      typed, before: before, after: after, selection: document.selectedText
    ) else { return nil }
    return .init(typed: typed, document: KeyboardDocumentIdentifier.read(from: document),
                 epoch: self.keyboardState.documentEpoch, before: before, after: after)
  }

  private func localLatinOwner() -> LocalLatinOwner? {
    let proxy = self.textDocumentProxy
    let snapshot = self.snapshotHostInputTraits(proxy)
    let cached = self.keyboardState.hostInputTraits
    guard self.viewIfLoaded?.window != nil, snapshot.secure == false,
          proxy.keyboardType != nil, proxy.returnKeyType != nil,
          cached.allowsLocalLatinCompletion, snapshot.traits.allowsLocalLatinCompletion,
          cached.suggestionAccess == snapshot.traits.suggestionAccess,
          let document = KeyboardDocumentIdentifier.read(from: proxy) else { return nil }
    return .init(document: document, epoch: self.keyboardState.documentEpoch)
  }

  private func clearLocalLatinPrefix() {
    self.localLatinReceipt = nil
    self.localLatinTextChangeDeadline = nil
  }

  private func localLatinPrefix() -> LocalLatinPrefix? {
    guard let receipt = self.localLatinReceipt,
          let owner = self.localLatinOwner(), receipt.owner == owner else {
      self.clearLocalLatinPrefix()
      return nil
    }
    return receipt
  }

  private func insertLocalLatinCharacter(_ character: String) {
    self.refreshHostInputTraits()
    let owner = self.localLatinOwner()
    let previous = self.localLatinPrefix()
    self.previousSpaceTap = nil
    // A synchronous host callback during our own explicit insertion is not
    // a caret move. At most one delayed text callback is accepted within a
    // short bound; independent selection/cursor callbacks always invalidate.
    self.receivedLocalLatinTextChange = false
    self.localLatinMutationDepth += 1
    #if !APPSTORE
    self.captureFieldEvent(.insertRequested)
    #endif
    self.textDocumentProxy.insertText(character)
    self.localLatinMutationDepth -= 1
    self.refreshHostInputTraits()
    #if !APPSTORE
    self.captureFieldEvent(.insertReturned)
    #endif
    guard let owner, owner == self.localLatinOwner(),
          let next = LocalLatinPrefix.appending(character, to: previous, owner: owner) else {
      self.clearLocalLatinPrefix()
      return
    }
    self.localLatinReceipt = next
    self.localLatinTextChangeDeadline = self.receivedLocalLatinTextChange ? nil
      : ProcessInfo.processInfo.systemUptime + 0.25
  }

  private func commitLocalLatinSuffix(_ candidate: String, expected: LocalLatinPrefix) -> Bool {
    self.refreshHostInputTraits()
    guard let current = self.localLatinPrefix(), current == expected,
          let owner = self.localLatinOwner(), let suffix = expected.suffix(for: candidate, currentOwner: owner) else {
      self.clearLocalLatinPrefix()
      return false
    }
    self.clearLocalLatinPrefix()
    self.previousSpaceTap = nil
    // This is an explicit append, never a host replacement or learning action.
    #if !APPSTORE
    self.captureFieldEvent(.insertRequested)
    #endif
    self.textDocumentProxy.insertText(suffix)
    self.refreshHostInputTraits()
    #if !APPSTORE
    self.captureFieldEvent(.insertReturned)
    #endif
    return true
  }

  private func makeKeyboardProxy() -> KeyboardProxy {
    let baseProxy = KeyboardProxy(
      insertText: { [weak self] text in
        self?.clearLocalLatinPrefix()
        self?.previousSpaceTap = nil
        #if !APPSTORE
        self?.captureFieldEvent(.insertRequested)
        #endif
        self?.textDocumentProxy.insertText(text)
        self?.refreshHostInputTraits()
        #if !APPSTORE
        self?.captureFieldEvent(.insertReturned)
        #endif
      },
      documentContextBeforeInput: { [weak self] in
        guard let self else { return nil }
        let document = self.textDocumentProxy
        guard self.suggestionContextAllowed(in: document) else { return nil }
        return document.documentContextBeforeInput
      },
      allowsLiveSuggestionContext: { [weak self] requireManual in
        guard let self else { return false }
        return self.suggestionContextAllowed(in: self.textDocumentProxy, requireManual: requireManual)
      },
      shouldUseAutomaticShift: { [weak self] in
        guard let self else { return false }
        return self.shouldUseHostAutomaticShift(in: self.textDocumentProxy)
      },
      insertSpace: { [weak self] in
        self?.clearLocalLatinPrefix()
        #if !APPSTORE
        self?.captureFieldEvent(.insertRequested)
        #endif
        self?.insertSpace()
        self?.refreshHostInputTraits()
        #if !APPSTORE
        self?.captureFieldEvent(.insertReturned)
        #endif
      },
      deleteBackward: { [weak self] in
        self?.clearLocalLatinPrefix()
        self?.previousSpaceTap = nil
        #if !APPSTORE
        self?.captureFieldEvent(.deleteRequested)
        #endif
        self?.textDocumentProxy.deleteBackward()
        self?.refreshHostInputTraits()
        #if !APPSTORE
        self?.captureFieldEvent(.deleteReturned)
        #endif
      },
      deleteWordBackward: { [weak self] in
        self?.clearLocalLatinPrefix()
        KeyboardTouchLearning.shared.invalidate()
        #if !APPSTORE
        self?.captureFieldEvent(.deleteRequested)
        #endif
        self?.deletePreviousWord()
        self?.refreshHostInputTraits()
        #if !APPSTORE
        self?.captureFieldEvent(.deleteReturned)
        #endif
      },
      deleteAll: { [weak self] in
        self?.clearLocalLatinPrefix()
        self?.previousSpaceTap = nil
        #if !APPSTORE
        self?.captureFieldEvent(.deleteRequested)
        #endif
        self?.deleteAllText()
        self?.refreshHostInputTraits()
        #if !APPSTORE
        self?.captureFieldEvent(.deleteReturned)
        #endif
      },
      advanceToNextInputMode: { [weak self] in
        self?.clearLocalLatinPrefix()
        self?.advanceToNextInputMode()
      },
      openURL: { [weak self] url in
        self?.openURL(url)
      },
      startDictation: { [weak self] in
        self?.startDictationViaDarwin()
      },
      stopDictation: { [weak self] in
        self?.stopDictationViaDarwin()
      },
      cancelDictation: { [weak self] in
        self?.cancelDictationViaDarwin()
      },
      resolveHost: { [weak self] in
        self?.saveHostBundleId()
      },
      requestLLMProcessing: { [weak self] action, customPromptId in
        self?.requestLLMProcessing(action: action, customPromptId: customPromptId)
      },
      requestLLMClipboard: { [weak self] in
        self?.requestLLMClipboardProcessing()
      },
      dismissPendingClipboardPrompt: { [weak self] in
        self?.pendingManualLLMAction = nil
      },
      allowsClipboardPresentation: { [weak self] in
        self?.allowsCurrentClipboardPresentation() == true
      },
      copyRecoverableLLMResult: { [weak self] in
        self?.copyRecoverableLLMResult()
      },
      adjustTextPosition: { [weak self] offset in
        self?.clearLocalLatinPrefix()
        KeyboardTouchLearning.shared.invalidate()
        self?.previousSpaceTap = nil
        self?.resetCursorVerticalState()
        self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
      },
      moveCursorVertically: { [weak self] steps in
        self?.clearLocalLatinPrefix()
        self?.moveCursorVertically(steps)
      },
      resetCursorVerticalState: { [weak self] in
        self?.resetCursorVerticalState()
      },
      undoLLM: { [weak self] in self?.undoLLM() },
      redoLLM: { [weak self] in self?.redoLLM() },
      setActionBarVisible: { [weak self] visible in
        self?.updateKeyboardHeight(actionBarVisible: visible)
      },
      replaceTrailingLatinWord: { [weak self] typed, replacement, expectedContext in
        guard let self, !self.keyboardState.hostInputTraits.disallowsAutoCorrection else { return false }
        let document = self.textDocumentProxy
        guard self.suggestionContextAllowed(in: document, requireManual: true),
              document.autocorrectionType != .no else { return false }
        let before = document.documentContextBeforeInput
        let after = document.documentContextAfterInput
        let selection = document.selectedText
        guard before == expectedContext else { return false }
        guard LatinWordSuggestionPolicy.canAutomaticallyReplace(
          typed, before: before, after: after, selection: selection
        ) else { return false }
        #if !APPSTORE
        self.captureFieldEvent(.insertRequested)
        #endif
        self.applyTrailingTextReplacement(typed, with: replacement, in: document)
        #if !APPSTORE
        self.captureFieldEvent(.insertReturned)
        #endif
        return true
      },
      replaceExplicitSuggestion: { [weak self] typed, replacement, expected, kind in
        guard let self else { return false }
        self.refreshHostInputTraits()
        guard let current = self.currentShapeLiteralCaret(), current == expected,
              self.keyboardState.documentEpoch == expected.epoch else { return false }
        let document = self.textDocumentProxy
        // Explicit tap is distinct from automatic correction. Revalidate exact
        // catalog match/range, selection, and full caret; never train on denial.
        let selection = document.selectedText
        switch kind {
        case .emoji:
          guard EmojiCatalog.canReplaceTypingMatch(
            EmojiTypingIndex.Match(source: typed, emoji: replacement),
            before: current.before, after: current.after, selection: selection
          ) else { return false }
        case .phrase:
          guard LatinPhraseSuggestionPolicy.canReplace(
            typed, before: current.before, after: current.after, selection: selection
          ) else { return false }
          let allowsEnglish = LatinWordSuggestionPolicy.preferredCodes(
            SharedSettings().preferredTypingLanguages
          ).contains("en")
          let approvedPhrase = LatinPhraseSuggestionPolicy.suggestion(
            before: current.before, allowsEnglishPhrases: allowsEnglish
          ) == LatinPhraseSuggestionPolicy.Match(source: typed, replacement: replacement)
          let contextualPhrase = LatinPhraseSuggestionPolicy.isContextualReplacement(
            typed, with: replacement
          )
          guard approvedPhrase || contextualPhrase else { return false }
        case .cantonesePhrase:
          guard CantonesePhraseReplacementPolicy.canReplace(
            typed, with: replacement, before: current.before, after: current.after,
            selection: selection) else { return false }
        case .cantoneseComposition:
          guard LiveCantoneseSafety.canReplaceComposition(typed: typed, replacement: replacement,
            before: current.before, selection: selection) else { return false }
        }
        #if !APPSTORE
        self.captureFieldEvent(.insertRequested)
        #endif
        self.applyTrailingTextReplacement(typed, with: replacement, in: document)
        #if !APPSTORE
        self.captureFieldEvent(.insertReturned)
        #endif
        guard ChineseShapeBoundaryPolicy.confirmsTrailingReplacement(original: current,
          current: self.currentShapeLiteralCaret(), typed: typed, replacement: replacement) else {
          FeatureDiagnostics.record(.wordSuggestions, .rejected, failureReason: .destinationChanged)
          return false
        }
        return true
      },
      explicitLatinAnchor: { [weak self] typed in
        guard let self else { return nil }
        return self.currentExplicitLatinAnchor(typed, in: self.textDocumentProxy)
      },
      replaceExplicitLatinWord: { [weak self] typed, replacement, expected in
        guard let self else { return false }
        self.refreshHostInputTraits()
        guard self.viewIfLoaded?.window != nil,
              self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions else {
          FeatureDiagnostics.record(.wordSuggestions, .blocked)
          return false
        }
        let document = self.textDocumentProxy
        guard expected.typed == typed,
              self.keyboardState.documentEpoch == expected.epoch,
              let current = self.currentExplicitLatinAnchor(typed, in: document), expected.matches(current)
        else {
          FeatureDiagnostics.record(.wordSuggestions, .rejected)
          return false
        }
        #if !APPSTORE
        self.captureFieldEvent(.insertRequested)
        #endif
        self.applyTrailingTextReplacement(typed, with: replacement, in: document)
        #if !APPSTORE
        self.captureFieldEvent(.insertReturned)
        #endif
        return true
      },
      insertLocalLatinCharacter: { [weak self] character in self?.insertLocalLatinCharacter(character) },
      localLatinPrefix: { [weak self] in self?.localLatinPrefix() },
      commitLocalLatinSuffix: { [weak self] candidate, expected in
        self?.commitLocalLatinSuffix(candidate, expected: expected) == true
      },
      clearLocalLatinPrefix: { [weak self] in self?.clearLocalLatinPrefix() },
      hongKongShorthand: { [weak self] request, intent in
        guard let self,
              request.epoch == self.keyboardState.documentEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
              AppGroup.sharedDefaults?.bool(forKey: HongKongShorthand.enabledKey) == true,
              SharedSettings().preferredTypingLanguages.contains("yue") else { return false }
        let document = self.textDocumentProxy
        guard self.suggestionContextAllowed(in: document, requireManual: true) else { return false }
        let includeAmbiguous = AppGroup.sharedDefaults?.bool(
          forKey: HongKongShorthand.ambiguousEnabledKey
        ) == true
        guard request.validates(before: document.documentContextBeforeInput,
                                after: document.documentContextAfterInput,
                                selection: document.selectedText,
                                includeAmbiguous: includeAmbiguous) else { return false }
        guard intent == .commit else { return true }
        self.previousSpaceTap = nil
        for _ in 0..<request.deleteCount { document.deleteBackward() }
        document.insertText(request.match.expansion)
        self.refreshHostInputTraits()
        return true
      },
      canDeleteBackward: { [weak self] in
        guard let self else { return false }
        let document = self.textDocumentProxy
        guard self.suggestionContextAllowed(in: document) else { return document.hasText }
        if document.selectedText?.isEmpty == false { return true }
        if let before = document.documentContextBeforeInput { return !before.isEmpty }
        return document.hasText
      },
      shapeLiteralCaret: { [weak self] in self?.currentShapeLiteralCaret() },
    )
    #if !APPSTORE
    var proxy = baseProxy
    proxy.toggleFieldCapture = { [weak self] in self?.toggleFieldCapture() }
    proxy.endFieldCapture = { [weak self] in self?.finishFieldCapture(.hidden) }
    proxy.recordFieldCapture = { [weak self] event, count, rank, duration in
      self?.captureFieldEvent(event, count: count, rank: rank, durationMs: duration)
    }
    proxy.fieldDiagnosticContext = { [weak self] in
      guard let self else { return .unavailable }
      let cached = self.keyboardState.hostInputTraits
      let document = self.textDocumentProxy
      let content: UITextContentType? = document.textContentType ?? nil
      let secure = document.isSecureTextEntry
      var live = cached
      live.contentType = content?.rawValue
      live.isSecureTextEntry = secure == true
      live.keyboardType = document.keyboardType ?? .default
      live.returnKeyType = document.returnKeyType ?? .default
      let liveAllowed = live.fieldDiagnosticsAllowed && live.suggestionAccess.canProbeContext && secure == false
        && content != .password && content != .newPassword && content != .oneTimeCode
      if secure == false && live.fieldDiagnosticsNonSensitiveHint && cached.fieldDiagnosticsNonSensitiveHint {
        return .hintContextHidden
      }
      if secure == false && !live.suggestionAccess.canProbeContext && !cached.suggestionAccess.canProbeContext {
        return .restrictedPolicy
      }
      return KeyboardFieldDiagnosticContext.capture(
        cachedAllowed: cached.fieldDiagnosticsAllowed && cached.suggestionAccess.canProbeContext, cachedHint: cached.fieldDiagnosticsNonSensitiveHint,
        liveAllowed: liveAllowed, liveHint: live.fieldDiagnosticsNonSensitiveHint,
        verifiedNonSecure: secure == false, securityKnown: secure != nil
      ) {
        (document.documentContextBeforeInput != nil,
         document.documentContextAfterInput != nil,
         document.selectedText?.isEmpty == false)
      }
    }
    return proxy
    #else
    return baseProxy
    #endif
  }
}

extension KeyboardViewController {

  private static var dictationLockObserver: DarwinNotificationObserver?

  private func setupDictationLockObserver() {
    Self.dictationLockObserver?.stopObserving()
    Self.dictationLockObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.dictationLockChanged
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.keyboardState.syncDictationLock()
        guard vc.keyboardState.isDictationLocked, vc.staleFallbackTimer?.isValid == true else { return }
        vc.staleFallbackTimer?.invalidate()
        vc.staleFallbackTimer = nil
        vc.openUnlockLink()
      }
    }
  }

  private func openUnlockLink() {
    guard let url = DeepLink.unlockURL else { return }
    if let openAction = self.keyboardState.openURLAction {
      openAction(url)
    } else {
      self.openURL(url)
    }
  }
}

extension KeyboardViewController {

  override func selectionDidChange(_ textInput: (any UITextInput)?) {
    super.selectionDidChange(textInput)
    if self.localLatinMutationDepth == 0 { self.clearLocalLatinPrefix() }
    self.invalidateChangedDictationFocus()
    self.refreshHostDocumentContext()
    #if !APPSTORE
    self.captureFieldEvent(.selectionChanged)
    #endif
    self.refreshRecoverableDictationOnFieldEligibilityChange()
  }

  override func textWillChange(_ textInput: (any UITextInput)?) {
    super.textWillChange(textInput)
    self.refreshHostInputTraits()
  }

  override func textDidChange(_ textInput: (any UITextInput)?) {
    super.textDidChange(textInput)
    if self.localLatinMutationDepth > 0 {
      self.receivedLocalLatinTextChange = true
    } else {
      if let deadline = self.localLatinTextChangeDeadline,
         ProcessInfo.processInfo.systemUptime <= deadline,
         self.localLatinPrefix() != nil {
        self.localLatinTextChangeDeadline = nil
      } else {
        self.clearLocalLatinPrefix()
      }
    }
    self.invalidateChangedDictationFocus()
    #if !APPSTORE
    let modeLanguage = self.textDocumentProxy.documentInputMode?.primaryLanguage
    if modeLanguage != self.lastObservedDocumentInputModeLanguage {
      self.lastObservedDocumentInputModeLanguage = modeLanguage
      self.recordKeyboardTrace(.inputModeChanged)
    }
    #endif
    self.refreshHostDocumentContext()
    #if !APPSTORE
    self.captureFieldEvent(.hostChanged)
    #endif
    self.syncInputModeSwitchKey()
    self.insertDeferredAppearanceText()
  }

  /// A selection/focus callback can be the only event a host delivers when its
  /// document proxy moves to a different field. Reuse text-change reconciliation.
  private func refreshHostDocumentContext() {
    let epochBefore = self.keyboardState.documentEpoch
    let currentDocument = self.availableDocumentIdentifier()
    if currentDocument == nil || currentDocument != self.lastTouchDocumentID {
      self.previousSpaceTap = nil
      self.clearLocalLatinPrefix()
    }
    let sameDocument = KeyboardDocumentIdentifier.isSameOrUnavailable(
      current: currentDocument, previous: self.lastTouchDocumentID
    )
    if currentDocument == nil {
      if self.lastTouchDocumentID != nil {
        KeyboardTouchLearning.shared.invalidate()
        self.resetCursorVerticalState()
        self.lastTouchDocumentID = nil
        self.keyboardState.documentEpoch = UUID()
      }
    } else if !sameDocument {
      self.keyboardState.documentEpoch = UUID()
      KeyboardTouchLearning.shared.invalidate()
      self.resetCursorVerticalState()
      self.lastTouchDocumentID = currentDocument
      self.keyboardState.keyboardAppearanceRevision &+= 1
      self.missingRowsRefreshAttempted = false
      self.view.setNeedsLayout()
      self.recordKeyboardTrace(.documentChanged)
      self.scheduleRenderCheckpoint(checkpoint: "afterDocumentChange")
    }
    let previousHostHasText = self.lastObservedHostHasText
    let currentHostHasText = self.textDocumentProxy.hasText
    self.lastObservedHostHasText = currentHostHasText
    let hadHostText = self.keyboardState.hostInputTraits.hasText
    self.refreshHostInputTraits(publishContextRevision: false,
      epochAlreadyInvalidated: epochBefore != self.keyboardState.documentEpoch)
    if sameDocument && ((previousHostHasText == true && !currentHostHasText)
        || (hadHostText && !self.keyboardState.hostInputTraits.hasText)) {
      self.keyboardState.keyboardAppearanceRevision &+= 1
      self.missingRowsRefreshAttempted = false
      self.recordKeyboardTrace(.hostTextCleared)
      self.scheduleRenderCheckpoint(checkpoint: "afterHostTextCleared")
    }
    self.keyboardState.textContextRevision &+= 1
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if Self.activeInstance === self {
      KeyboardHaptics.prepare(owner: self.keyboardState, visible: true)
    }
    self.dictationStartupVisible = true
    self.refreshHostDocumentContext()
    self.applyExperimentalLiveUpdate()
    self.startVoiceSessionActivity()
    self.insertDeferredAppearanceText()
    self.resumeDictationStartupIfNeeded()
    self.resumeProcessingTimeoutIfNeeded()
    self.recordKeyboardTrace(.didAppear)
    self.startMemoryWatch()
    self.scheduleRenderCheckpoint(checkpoint: "afterAppear")
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    self.stopMemoryWatch()
    self.recordKeyboardTrace(.didDisappear)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let width = self.view.bounds.width
    let height = self.view.bounds.height
    self.hostGeometry.update(width: width, height: height)
    let hostValid = self.hostGeometry.size.width > 1 && self.hostGeometry.size.height > 1
    let inWindow = self.hostingController?.viewIfLoaded?.window != nil
    let signature = "\(width.isFinite ? Int(width.rounded()) : -1):\(height.isFinite ? Int(height.rounded()) : -1):\(hostValid):\(inWindow)"
    if self.lastTracedLayoutKey != signature {
      self.lastTracedLayoutKey = signature
      self.recordKeyboardTrace(.layoutChanged)
    }
  }

  func availableDocumentIdentifier() -> UUID? {
    let identifier = KeyboardDocumentIdentifier.read(from: self.textDocumentProxy)
    if identifier == nil {
      if !self.documentIdentifierUnavailableReported {
        self.documentIdentifierUnavailableReported = true
        self.recordKeyboardTrace(.documentIdentifierUnavailable)
      }
    } else if self.documentIdentifierUnavailableReported {
      self.documentIdentifierUnavailableReported = false
      self.recordKeyboardTrace(.documentIdentifierRecovered)
    }
    return identifier
  }

  private struct HostInputSnapshot {
    let traits: KeyboardHostInputTraits
    let secure: Bool?
  }

  /// Only sample UIKit traits here. Never read field contents while resolving access.
  private func snapshotHostInputTraits(_ proxy: any UITextDocumentProxy) -> HostInputSnapshot {
    let secure = proxy.isSecureTextEntry
    let traits = KeyboardHostInputTraits(
      keyboardType: proxy.keyboardType ?? .default,
      returnKeyType: proxy.returnKeyType ?? .default,
      contentType: proxy.textContentType?.rawValue,
      autocapitalizationType: proxy.autocapitalizationType ?? .sentences,
      autocorrectionType: proxy.autocorrectionType ?? .default,
      enablesReturnKeyAutomatically: proxy.enablesReturnKeyAutomatically ?? false,
      hasText: proxy.hasText,
      isSecureTextEntry: secure == true
    )
    return .init(traits: traits, secure: secure)
  }

  private func shouldUseHostAutomaticShift(in proxy: any UITextDocumentProxy) -> Bool {
    let cached = self.keyboardState.hostInputTraits.suggestionAccess
    let live = self.snapshotHostInputTraits(proxy)
    let contextAllowed = live.secure == false
      && cached == live.traits.suggestionAccess && cached.canProbeContext
      && !cached.taggedField && !live.traits.prefersLowercase
    // Use the same live snapshot as the access check. UIKit documents
    // .sentences as the default when the optional autocapitalization trait is absent.
    let mode: SentenceCapitalization.HostMode
    switch live.traits.autocapitalizationType {
    case .none: mode = .none
    case .words: mode = .words
    case .sentences: mode = .sentences
    case .allCharacters: mode = .allCharacters
    @unknown default: mode = .none
    }
    return SentenceCapitalization.shouldUseHostUppercase(
      mode: mode, contextAllowed: contextAllowed,
      hostHasText: live.traits.hasText,
      otherContextHasText: {
        proxy.documentContextAfterInput?.isEmpty == false || proxy.selectedText?.isEmpty == false
      },
      context: { proxy.documentContextBeforeInput }
    )
  }

  /// The AI route uses the exact same live/cached verification policy as typing.
  /// This gate samples traits only and requires a currently visible keyboard.
  func allowsCurrentAIHostContext() -> Bool {
    self.viewIfLoaded?.window != nil && self.suggestionContextAllowed(in: self.textDocumentProxy)
  }

  private func suggestionContextAllowed(in proxy: any UITextDocumentProxy,
                                        requireManual: Bool = false) -> Bool {
    let cached = self.keyboardState.hostInputTraits.suggestionAccess
    let live = self.snapshotHostInputTraits(proxy)
    guard live.secure == false, cached == live.traits.suggestionAccess,
          cached.canProbeContext else { return false }
    return !requireManual || cached.manual
  }

  private func refreshHostInputTraits(publishContextRevision: Bool = true,
                                      epochAlreadyInvalidated: Bool = false) {
    let proxy = self.textDocumentProxy
    let previous = self.keyboardState.hostInputTraits
    let snapshot = self.snapshotHostInputTraits(proxy)
    var traits = snapshot.traits
    #if !APPSTORE
    if self.fieldCapture != nil && (snapshot.secure != false || !self.captureTraitsEligible(traits)) {
      self.finishFieldCapture(.restricted)
    }
    #endif
    if snapshot.secure != false || previous.suggestionAccess != traits.suggestionAccess {
      self.previousSpaceTap = nil
    }
    guard previous.suggestionAccess.canAdopt(traits.suggestionAccess,
      verifiedNonSecure: snapshot.secure == false) else { return }

    if snapshot.secure == false && !traits.hasText && !traits.supportsSystemAutoFill &&
       previous.suggestionAccess == traits.suggestionAccess &&
       previous.suggestionAccess.canProbeContext {
      traits.hasText = !(proxy.documentContextBeforeInput ?? "").isEmpty
        || !(proxy.documentContextAfterInput ?? "").isEmpty
        || !(proxy.selectedText ?? "").isEmpty
    }
    guard traits != previous else { return }
    let accessChanged = previous.suggestionAccess != traits.suggestionAccess
    if accessChanged { self.clearLocalLatinPrefix() }
    if accessChanged && !epochAlreadyInvalidated {
      self.keyboardState.documentEpoch = UUID()
      KeyboardTouchLearning.shared.invalidate()
      self.resetCursorVerticalState()
    }
    if traits.showsAutoFillBar != previous.showsAutoFillBar ||
       traits.supportsSystemAutoFill != previous.supportsSystemAutoFill {
      FeatureDiagnostics.record(.keyboardRender, traits.showsAutoFillBar ? .fallback : .resumed)
    }
    self.keyboardState.hostInputTraits = traits
    if accessChanged && publishContextRevision {
      self.keyboardState.textContextRevision &+= 1
    }
    if traits.isSecureTextEntry != previous.isSecureTextEntry || traits.contentType != previous.contentType {
      self.refreshRecoverableDictationOnFieldEligibilityChange()
    }
  }

  private func syncInputModeSwitchKey() {
    let needsKey = self.needsInputModeSwitchKey
    guard needsKey != self.keyboardState.needsInputModeSwitchKey else { return }
    self.keyboardState.needsInputModeSwitchKey = needsKey
    SharedSettings().needsInputModeSwitchKey = needsKey
    self.recordKeyboardTrace(.switchRequirementChanged)
  }

  private func insertDeferredAppearanceText() {
    guard self.hasDeferredAppearanceInsert, self.dictationStartupVisible,
          self.viewIfLoaded?.window != nil else { return }
    self.hasDeferredAppearanceInsert = false
    if self.insertTranscribedText() { self.finalizeProcessingPipeline() }
    self.checkForPendingLLMResult()
    self.refreshRecoverableDictation()
  }
}





#if !APPSTORE
extension KeyboardViewController {
  private func captureTraitsEligible(_ traits: KeyboardHostInputTraits) -> Bool {
    // Restricted and specialized fields never enter the recorder. A verified
    // non-secure weak username hint can report only a generic gate reason;
    // it must never probe the host document context.
    (traits.fieldDiagnosticsAllowed || traits.fieldDiagnosticsNonSensitiveHint)
      && !traits.isSecureTextEntry
      && (traits.contentType == nil || traits.contentType == UITextContentType.username.rawValue)
      && (traits.keyboardType == .default || traits.keyboardType == .asciiCapable)
      && !traits.showsAutoFillBar
  }

  private func captureFieldSnapshot() -> FieldCaptureSession.Snapshot? {
    let document = self.textDocumentProxy
    let live = self.snapshotHostInputTraits(document)
    let traits = live.traits
    // #356's explicit verification matters: nil is not a verified non-secure proxy.
    let cached = self.keyboardState.hostInputTraits.suggestionAccess
    guard let gate = FieldCaptureSession.ContextGate.resolve(
      verifiedNonSecure: live.secure == false, eligible: self.captureTraitsEligible(traits),
      taggedHint: traits.supportsSystemAutoFill, cachedMatches: cached == traits.suggestionAccess,
      cachedCanProbe: cached.canProbeContext
    ) else { return nil }
    func presence(_ value: String?) -> FieldCaptureSession.Context {
      guard let value else { return .unavailable }
      return value.isEmpty ? .empty : .nonempty
    }
    let before: FieldCaptureSession.Context
    let after: FieldCaptureSession.Context
    let selection: FieldCaptureSession.Context
    if gate == .available {
      before = presence(document.documentContextBeforeInput)
      after = presence(document.documentContextAfterInput)
      selection = presence(document.selectedText)
    } else {
      before = .unavailable; after = .unavailable; selection = .unavailable
    }
    return .init(traits: traits.fieldDiagnosticTraits ?? "restricted hint", contextGate: gate,
      before: before, after: after, selection: selection,
      hasText: traits.hasText, manualSuggestions: traits.allowsManualTextSuggestions,
      explicitLatinSuggestions: traits.allowsExplicitLatinTextSuggestions, autoFillBar: traits.showsAutoFillBar,
      autoCorrectionDisabled: traits.disallowsAutoCorrection,
      capitalization: traits.autocapitalizationType.rawValue,
      typingLayout: self.keyboardState.effectiveTypingKind.rawValue, fullAccess: self.hasFullAccess)
  }

  private func toggleFieldCapture() {
    if self.fieldCapture != nil { self.finishFieldCapture(.user); return }
    if self.keyboardState.fieldCaptureStatus == .saved {
      // Let the user review and actively share the local file from the containing app.
      // If the host refuses the existing opening mechanism, the manual Settings route remains available.
      self.keyboardState.fieldCaptureStatus = .idle
      if let url = DeepLink.fieldDiagnosticsURL { self.openURL(url) }
      return
    }
    guard AppGroup.sharedDefaults?.bool(forKey: SharedKey.keyboardFieldCapture) == true,
          let directory = AppGroup.containerURL, self.viewIfLoaded?.window != nil else {
      self.keyboardState.fieldCaptureStatus = .unavailable
      return
    }
    guard self.captureFieldSnapshot() != nil else {
      // A refused start in an unverified ordinary host is useful evidence,
      // but never read its context or serialize field traits to manufacture a sample.
      let live = self.snapshotHostInputTraits(self.textDocumentProxy)
      if let report = FieldCaptureSession.deniedStartReport(
        verificationUnknown: live.secure == nil,
        untaggedOrdinary: live.traits.contentType == nil &&
          (live.traits.keyboardType == .default || live.traits.keyboardType == .asciiCapable),
        date: Date()) {
        do {
          try FieldCaptureSession.save(report, in: directory)
          self.keyboardState.fieldCaptureStatus = .saved
        } catch { self.keyboardState.fieldCaptureStatus = .failed }
      } else {
        self.keyboardState.fieldCaptureStatus = .unavailable
      }
      return
    }
    self.fieldCaptureEpoch = self.keyboardState.documentEpoch
    self.fieldCaptureDocumentID = KeyboardDocumentIdentifier.read(from: self.textDocumentProxy)
    self.fieldCapture = FieldCaptureSession(uptime: ProcessInfo.processInfo.systemUptime, date: Date())
    self.keyboardState.fieldCaptureStatus = .recording
    self.captureFieldEvent(.started)
    guard self.fieldCapture != nil else { return }
    self.fieldCaptureTimeout = Task { @MainActor [weak self] in
      do { try await Task.sleep(for: .seconds(FieldCaptureSession.durationLimit)) } catch { return }
      self?.finishFieldCapture(.timeout)
    }
  }

  private func captureFieldEvent(_ event: FieldCaptureSession.Event, count: Int? = nil,
                                 rank: Int? = nil, durationMs: Int? = nil) {
    guard self.fieldCapture != nil else { return }
    guard AppGroup.sharedDefaults?.bool(forKey: SharedKey.keyboardFieldCapture) == true else {
      self.finishFieldCapture(.disabled); return
    }
    guard self.fieldCaptureEpoch == self.keyboardState.documentEpoch,
          self.fieldCaptureDocumentID == KeyboardDocumentIdentifier.read(from: self.textDocumentProxy) else {
      self.finishFieldCapture(.fieldChanged); return
    }
    guard let snapshot = self.captureFieldSnapshot() else { self.finishFieldCapture(.restricted); return }
    if let reason = self.fieldCapture?.record(event, snapshot: snapshot,
      uptime: ProcessInfo.processInfo.systemUptime, count: count, rank: rank, durationMs: durationMs) {
      self.finishFieldCapture(reason)
    }
  }

  private func finishFieldCapture(_ reason: FieldCaptureSession.StopReason) {
    guard let session = self.fieldCapture else { return }
    self.fieldCapture = nil
    self.fieldCaptureEpoch = nil
    self.fieldCaptureDocumentID = nil
    self.fieldCaptureTimeout?.cancel()
    self.fieldCaptureTimeout = nil
    guard let directory = AppGroup.containerURL else { self.keyboardState.fieldCaptureStatus = .failed; return }
    do {
      try FieldCaptureSession.save(session.report(reason: reason), in: directory)
      self.keyboardState.fieldCaptureStatus = .saved
    } catch { self.keyboardState.fieldCaptureStatus = .failed }
  }
}
#endif
