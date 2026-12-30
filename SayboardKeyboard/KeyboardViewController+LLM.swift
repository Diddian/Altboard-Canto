
import NaturalLanguage

import UIKit

extension KeyboardViewController {

  func setupLLMObservers() {
    Self.llmStartedObserver?.stopObserving()
    Self.llmCompleteObserver?.stopObserving()
    Self.llmFailedObserver?.stopObserving()
    Self.llmStartedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.llmProcessingStarted
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.syncLLMRequestStatus()
      }
    }

    Self.llmCompleteObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.llmProcessingComplete
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.refreshRecoverableLLMResult()
        vc.insertLLMResult()
      }
    }

    Self.llmFailedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.llmProcessingFailed
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        vc.syncLLMRequestStatus()
      }
    }
  }

  @discardableResult
  func autoApplyLLMIfNeeded(
    directText: String? = nil, sourceDeliveryID: UUID? = nil
  ) -> Bool {
    guard !SharedSettings().lastVoiceOutputProcessed else { return false }
    guard self.keyboardState.showAIButton else { return false }
    guard self.keyboardState.hasUsableLLMModel else { return false }
    guard !self.keyboardState.isDictationLocked else { return false }
    guard !self.keyboardState.isLLMProcessing else { return false }

    let selection = self.keyboardState.defaultLLMActionSelection
    guard selection.isSet else { return false }

    let resolved = selection.resolve(
      defaultAction: .rewrite,
      customPrompts: self.keyboardState.llmCustomPrompts,
      disabledActions: self.keyboardState.disabledLLMActions,
    )

    guard let resolved else {
      self.keyboardState.defaultLLMActionSelection = .none
      SharedSettings().defaultLLMActionSelection = .none
      return false
    }

    if resolved.action == .translate {
      let settings = SharedSettings()
      guard settings.voiceOutputTarget != .original,
            settings.voiceOutputTarget.targetInstruction(customLanguage: settings.voiceCustomLanguage) != nil
      else { return false }
    }
    return self.requestLLMProcessing(
      action: resolved.action, customPromptId: resolved.customPromptId,
      directText: directText, sourceDeliveryID: sourceDeliveryID
    )
  }

  @discardableResult
  func requestLLMProcessing(
    action: LLMAction, customPromptId: UUID?,
    directText: String? = nil, clipboardOnly: Bool = false,
    sourceDeliveryID: UUID? = nil
  ) -> Bool {
    guard self.keyboardState.showAIButton else { return false }
    guard !self.keyboardState.isLLMProcessing else {
      return false
    }

    let target = SharedSettings().voiceOutputTarget
    let customLanguage = SharedSettings().voiceCustomLanguage
    if action == .translate,
       (target == .original || target.targetInstruction(customLanguage: customLanguage) == nil) {
      self.keyboardState.llmError = .translationTargetRequired
      return false
    }
    let inputText: String
    self.llmSelectedText = nil
    self.llmDirectSelectedText = nil
    self.llmRequestID = nil
    self.llmSourceDeliveryID = nil
    self.llmDictationRequestToken = nil
    self.llmDocumentIdentifier = nil
    self.llmSelectionContextBefore = nil
    self.llmSelectionContextAfter = nil
    self.llmClipboardOnly = clipboardOnly
    self.pendingManualLLMAction = nil
    self.keyboardState.llmError = nil
    if let directText {
      inputText = directText
      self.llmOriginalText = ""
      self.pendingAutoActionText = clipboardOnly ? nil : directText
      if !clipboardOnly, self.allowsCurrentAIHostContext() {
        let proxy = self.textDocumentProxy
        self.llmDocumentIdentifier = self.availableDocumentIdentifier()
        self.llmSelectionContextBefore = proxy.documentContextBeforeInput
        self.llmSelectionContextAfter = proxy.documentContextAfterInput
        self.llmDirectSelectedText = proxy.selectedText
      }
    } else {
      // A context-hidden ordinary host can use the existing explicit clipboard
      // prompt, but must never read a selection before current live verification.
      guard self.allowsCurrentAIHostContext() else {
        if self.allowsCurrentClipboardPresentation() {
          self.keyboardState.llmError = .selectText
          self.pendingManualLLMAction = (action, customPromptId)
        }
        return false
      }
      guard let selected = self.textDocumentProxy.selectedText,
            !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        self.keyboardState.llmError = .selectText
        self.pendingManualLLMAction = (action, customPromptId)
        return false
      }
      inputText = selected
      self.llmSelectedText = selected
      self.llmDocumentIdentifier = self.availableDocumentIdentifier()
      self.llmSelectionContextBefore = self.textDocumentProxy.documentContextBeforeInput
      self.llmSelectionContextAfter = self.textDocumentProxy.documentContextAfterInput
      self.llmOriginalText = ""
      self.pendingAutoActionText = nil
    }

    self.keyboardState.isLLMProcessing = true

    if self.keyboardState.llmHistoryDocumentIdentifier != self.llmDocumentIdentifier
        || self.keyboardState.llmHistoryEpoch != self.keyboardState.documentEpoch {
      self.keyboardState.clearLLMHistory()
    }
    if self.keyboardState.llmTextHistory.isEmpty {
      self.keyboardState.llmTextHistory = [inputText]
      self.keyboardState.llmHistoryIndex = 0
    } else {
      let idx = self.keyboardState.llmHistoryIndex
      self.keyboardState.llmTextHistory = Array(self.keyboardState.llmTextHistory.prefix(idx + 1))
    }
    self.keyboardState.llmHistoryDocumentIdentifier = self.llmDocumentIdentifier
    self.keyboardState.llmHistoryEpoch = self.llmDocumentIdentifier == nil
      ? nil : self.keyboardState.documentEpoch

    let language = Self.detectLanguage(from: inputText)

    let request = LLMRequest(
      text: inputText,
      action: action,
      customPromptId: customPromptId,
      language: language,
      translationTarget: action == .translate ? target.rawValue : nil,
      customTranslationLanguage: action == .translate ? customLanguage : nil,
      sourceDeliveryID: sourceDeliveryID
    )
    self.llmRequestID = request.requestID
    self.llmSourceDeliveryID = sourceDeliveryID
    self.llmDictationRequestToken = sourceDeliveryID == nil ? nil : self.dictationRequestToken
    guard LLMBridge.writeRequest(request) else {
      let occupied = LLMBridge.readRequest() != nil || LLMBridge.hasResult()
      self.keyboardState.llmError = .storageUnavailable
      if sourceDeliveryID == nil {
        self.insertPendingAutoActionFallback()
      }
      self.keyboardState.showFinalOutputPreview(occupied
        ? "Another text action is pending. No previous result was removed."
        : "Text storage unavailable. Original text retained.")
      self.keyboardState.clearLLMHistory()
      self.finishLLMInsertion()
      return false
    }
    self.startProcessingTimeout()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestLLMProcessing)
    DiagnosticLog.write("llm/kb: requested \(action.rawValue), text=\(inputText.count) chars")
    return true
  }

  private func recoverableDictationForManualCopy() -> DictationDelivery? {
    let settings = SharedSettings()
    settings.synchronize()
    guard !settings.isRecording, !self.keyboardState.isLLMProcessing else { return nil }
    return TranscriptionBridge.readRecoverableDelivery(isOwnedByAI: LLMBridge.ownsDelivery)
  }

  func refreshRecoverableLLMResult() {
    self.keyboardState.hasRecoverableLLMResult = LLMBridge.recoverableResult() != nil
      || self.recoverableDictationForManualCopy() != nil
  }

  func copyRecoverableLLMResult() {
    // Recheck the live host at tap time; the menu may predate a field change.
    guard self.allowsCurrentClipboardPresentation() else { return }
    if let result = LLMBridge.recoverableResult() {
      UIPasteboard.general.string = result.text
      guard UIPasteboard.general.string == result.text else {
        FeatureDiagnostics.record(.aiActions, .failed)
        self.keyboardState.showFinalOutputPreview("Copy failed. AI result remains saved.", kind: .clipboard)
        return
      }
      guard LLMBridge.clearResult(matching: result.requestID) else {
        FeatureDiagnostics.record(.bridge, .failed)
        self.keyboardState.showFinalOutputPreview("Result copied. Cleanup pending; retry later.", kind: .clipboard)
        return
      }
      if let deliveryID = result.sourceDeliveryID {
        TranscriptionBridge.acknowledgeDelivery(deliveryID)
      }
      self.keyboardState.showFinalOutputPreview("Saved AI result copied. Paste where intended.", kind: .clipboard)
      FeatureDiagnostics.record(.aiActions, .resumed)
      self.refreshRecoverableLLMResult()
      return
    }

    guard let delivery = self.recoverableDictationForManualCopy() else {
      self.refreshRecoverableLLMResult()
      return
    }
    UIPasteboard.general.string = delivery.text
    guard UIPasteboard.general.string == delivery.text else {
      FeatureDiagnostics.record(.bridge, .failed)
      self.keyboardState.showFinalOutputPreview("Copy failed. Original dictation remains saved.", kind: .clipboard)
      return
    }
    TranscriptionBridge.acknowledgeDelivery(delivery.resultID)
    self.keyboardState.showFinalOutputPreview("Saved dictation copied. Paste where intended.", kind: .clipboard)
    FeatureDiagnostics.record(.bridge, .resumed)
    self.refreshRecoverableLLMResult()
  }

  // Shared live safety gate for displaying clipboard/insert notices and
  // initiating a clipboard action. No document text or clipboard read here.
  func allowsCurrentClipboardPresentation() -> Bool {
    let document = self.textDocumentProxy
    let content: UITextContentType? = document.textContentType ?? nil
    return !self.keyboardState.requiresBasicTypingFallback
      && !self.keyboardState.hostInputTraits.supportsSystemAutoFill
      && document.isSecureTextEntry != true
      && content != .password && content != .newPassword
      && content != .oneTimeCode && content != .username
  }

  func requestLLMClipboardProcessing() {
    // A delayed tap after closing this prompt, switching fields, or beginning
    // another action must not read the clipboard. Recheck live protected traits
    // before accessing even explicitly requested clipboard contents.
    guard self.keyboardState.showAIButton,
          !self.keyboardState.isLLMProcessing,
          case .selectText? = self.keyboardState.llmError,
          self.allowsCurrentClipboardPresentation(),
          let pending = self.pendingManualLLMAction else { return }
    guard self.keyboardState.hasFullAccess,
          let copied = UIPasteboard.general.string,
          !copied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      self.keyboardState.llmError = .clipboardUnavailable
      return
    }
    self.requestLLMProcessing(
      action: pending.action, customPromptId: pending.customPromptId,
      directText: copied, clipboardOnly: true
    )
  }

  func checkForPendingLLMResult() {
    self.refreshRecoverableLLMResult()
    if self.syncLLMRequestStatus() { return }
    guard LLMBridge.hasResult() else { return }
    guard let result = LLMBridge.readResult(matching: self.llmRequestID),
          !result.isEmpty else {
      FeatureDiagnostics.record(.bridge, .rejected)
      return
    }
    self.insertLLMResult()
  }

  @discardableResult
  func syncLLMRequestStatus() -> Bool {
    guard let id = self.llmRequestID,
          let status = LLMBridge.readStatus(matching: id) else { return false }
    switch status.phase {
    case .busy, .failed, .rejected, .cancelled:
      let hadOriginal = self.pendingAutoActionText != nil
      let insertedFallback = self.insertPendingAutoActionFallback()
      self.keyboardState.showFinalOutputPreview(
        !insertedFallback && hadOriginal
          ? "Text action unavailable. Original dictation retained for recovery."
          : (status.phase == .busy ? "Text model busy. Try again after the current task."
            : "Text action unavailable. Your original text is unchanged.")
      )
      self.finishLLMInsertion(acknowledgeSource: insertedFallback)
      return true
    case .requested, .accepted, .running:
      self.keyboardState.isLLMProcessing = true
    case .completed:
      break
    }
    return false
  }

  func abandonPendingLLMRequest() {
    guard let id = self.llmRequestID else { return }
    if LLMBridge.readStatus(matching: id)?.phase == .completed {
      self.insertLLMResult()
      return
    }
    LLMBridge.writeStatus(.cancelled, requestID: id)
    let hadOriginal = self.pendingAutoActionText != nil
    let insertedFallback = self.insertPendingAutoActionFallback()
    self.keyboardState.showFinalOutputPreview(
      hadOriginal && !insertedFallback
        ? "Text action timed out. Original dictation retained for recovery."
        : "Text action timed out. Original text retained."
    )
    self.finishLLMInsertion(acknowledgeSource: insertedFallback)
  }

  private static func detectLanguage(from text: String) -> String? {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    guard let dominant = recognizer.dominantLanguage else { return nil }
    return dominant.rawValue
  }

  private func currentLLMFieldMatches() -> Bool {
    guard self.allowsCurrentAIHostContext(),
          self.keyboardState.llmHistoryEpoch == self.keyboardState.documentEpoch,
          let document = self.llmDocumentIdentifier, let current = self.availableDocumentIdentifier() else { return false }
    let proxy = self.textDocumentProxy
    return current == document
      && proxy.documentContextBeforeInput == self.llmSelectionContextBefore
      && proxy.documentContextAfterInput == self.llmSelectionContextAfter
      && proxy.selectedText == self.llmDirectSelectedText
  }

  @discardableResult
  private func insertPendingAutoActionFallback() -> Bool {
    guard let fallbackText = self.pendingAutoActionText else { return false }
    guard self.currentLLMFieldMatches() else {
      FeatureDiagnostics.record(.bridge, .fallback, failureReason: .destinationChanged)
      return false
    }
    if let source = self.llmSourceDeliveryID {
      guard self.dictationAutoActionStillFocused(token: self.llmDictationRequestToken),
            TranscriptionBridge.acknowledgeDelivery(source) else { return false }
    }
    self.keyboardState.llmHistorySuffix = self.insertSpacedText(fallbackText).trailing
    self.pendingAutoActionText = nil
    return true
  }

  private func insertLLMResult() {
    guard let result = LLMBridge.readResult(matching: self.llmRequestID),
          !result.isEmpty else {
      if LLMBridge.hasResult() {
        return
      }
      FeatureDiagnostics.record(.bridge, .unavailable)
      DiagnosticLog.write("llm/kb: notified complete but bridge held no result")
      self.insertPendingAutoActionFallback()
      self.keyboardState.isLLMProcessing = false
      return
    }
    if self.llmSourceDeliveryID != nil,
       !self.dictationAutoActionStillFocused(token: self.llmDictationRequestToken) {
      self.deferLLMResultForManualRecovery()
      return
    }
    DiagnosticLog.write("llm/kb: inserting \(result.count) chars")

    if self.llmClipboardOnly {
      guard self.allowsCurrentClipboardPresentation() else {
        self.deferLLMResultForManualRecovery()
        return
      }
      FeatureDiagnostics.record(.bridge, .fallback)
      UIPasteboard.general.string = result
      guard UIPasteboard.general.string == result else {
        FeatureDiagnostics.record(.bridge, .failed)
        self.keyboardState.showFinalOutputPreview("Copy failed. AI result remains saved.", kind: .clipboard)
        self.finishLLMInsertion(preserveResultForRecovery: true)
        return
      }
      self.keyboardState.showFinalOutputPreview("Rewrite copied. Paste to replace.", kind: .clipboard)
      self.keyboardState.clearLLMHistory()
      self.finishLLMInsertion(acknowledgeSource: true)
      return
    }
    if let originalSelection = self.llmSelectedText {
      let matches = self.allowsCurrentAIHostContext()
        && self.keyboardState.llmHistoryEpoch == self.keyboardState.documentEpoch
        && self.llmDocumentIdentifier != nil
        && self.availableDocumentIdentifier() == self.llmDocumentIdentifier
        && textDocumentProxy.selectedText == originalSelection
        && textDocumentProxy.documentContextBeforeInput == self.llmSelectionContextBefore
        && textDocumentProxy.documentContextAfterInput == self.llmSelectionContextAfter
      if matches {
        textDocumentProxy.insertText(result)
        FeatureDiagnostics.record(.bridge, .completed)
        self.keyboardState.showFinalOutputPreview("Selected text rewritten")
      } else {
        self.deferLLMResultForManualRecovery()
        return
      }
      self.keyboardState.clearLLMHistory()
      self.finishLLMInsertion(acknowledgeSource: true)
      return
    }

    guard self.currentLLMFieldMatches() else {
      self.deferLLMResultForManualRecovery()
      return
    }

    let currentBeforeText = textDocumentProxy.documentContextBeforeInput ?? ""
    let expected = self.llmOriginalText
    guard expected.isEmpty || currentBeforeText == expected else {
      FeatureDiagnostics.record(.bridge, .rejected)
      DiagnosticLog.write("llm/kb: document changed under the request, refusing to replace")
      self.deferLLMResultForManualRecovery()
      return
    }

    if let source = self.llmSourceDeliveryID,
       !TranscriptionBridge.acknowledgeDelivery(source) {
      self.deferLLMResultForManualRecovery()
      return
    }
    for _ in 0 ..< expected.count {
      textDocumentProxy.deleteBackward()
    }

    if expected.isEmpty {
      self.keyboardState.llmHistorySuffix = self.insertSpacedText(result).trailing
    } else {
      let suffix = self.keyboardState.llmHistorySuffix
      let kept = expected.hasSuffix(suffix) ? suffix : ""
      textDocumentProxy.insertText(result + kept)
      self.keyboardState.llmHistorySuffix = kept
    }
    if self.pendingAutoActionText != nil {
      self.keyboardState.showFinalOutputPreview(result, kind: .inserted)
    }

    FeatureDiagnostics.record(.bridge, .completed)
    self.keyboardState.llmTextHistory.append(result)
    self.keyboardState.llmHistoryIndex = self.keyboardState.llmTextHistory.count - 1

    self.finishLLMInsertion(acknowledgeSource: true)
  }

  private func deferLLMResultForManualRecovery() {
    FeatureDiagnostics.record(.bridge, .fallback, failureReason: .destinationChanged)
    self.keyboardState.showFinalOutputPreview(
      "Input changed. AI result saved. Use Copy Result to recover."
    )
    self.keyboardState.clearLLMHistory()
    self.finishLLMInsertion(preserveResultForRecovery: true)
  }

  private func finishLLMInsertion(
    acknowledgeSource: Bool = false, preserveResultForRecovery: Bool = false
  ) {
    let sourceID = self.llmSourceDeliveryID
      ?? LLMBridge.readResultPayload(matching: self.llmRequestID)?.sourceDeliveryID
    if let id = self.llmRequestID {
      if !preserveResultForRecovery {
        LLMBridge.clearResult(matching: id)
      }
      LLMBridge.clearRequest(matching: id)
      LLMBridge.clearStatus(matching: id)
    }
    if acknowledgeSource, let sourceID {
      TranscriptionBridge.acknowledgeDelivery(sourceID)
    }
    if !self.keyboardState.isProcessing { self.cancelProcessingTimeout() }
    self.keyboardState.isLLMProcessing = false
    self.pendingAutoActionText = nil
    self.llmOriginalText = ""
    self.llmSelectedText = nil
    self.llmDirectSelectedText = nil
    self.llmRequestID = nil
    self.llmSourceDeliveryID = nil
    self.llmDictationRequestToken = nil
    self.llmDocumentIdentifier = nil
    self.llmSelectionContextBefore = nil
    self.llmSelectionContextAfter = nil
    self.llmClipboardOnly = false
    self.pendingManualLLMAction = nil
    self.refreshRecoverableLLMResult()
  }

  private func navigateLLMHistory(to targetIndex: Int) {
    let currentIndex = self.keyboardState.llmHistoryIndex
    let history = self.keyboardState.llmTextHistory
    guard self.allowsCurrentAIHostContext(), let origin = self.keyboardState.llmHistoryDocumentIdentifier,
          self.availableDocumentIdentifier() == origin,
          self.keyboardState.llmHistoryEpoch == self.keyboardState.documentEpoch,
          history.indices.contains(currentIndex), history.indices.contains(targetIndex),
          (self.textDocumentProxy.selectedText?.isEmpty ?? true) else {
      self.keyboardState.clearLLMHistory()
      FeatureDiagnostics.record(.aiActions, .rejected, failureReason: .destinationChanged)
      return
    }
    let suffix = self.keyboardState.llmHistorySuffix
    let currentExpected = history[currentIndex] + suffix

    let beforeText = textDocumentProxy.documentContextBeforeInput ?? ""
    guard beforeText == currentExpected else {
      self.keyboardState.clearLLMHistory()
      return
    }

    let targetText = self.keyboardState.llmTextHistory[targetIndex]

    self.isPerformingHistoryNavigation = true

    for _ in 0 ..< beforeText.count {
      textDocumentProxy.deleteBackward()
    }

    textDocumentProxy.insertText(targetText + suffix)
    self.keyboardState.llmHistoryIndex = targetIndex

    self.isPerformingHistoryNavigation = false
  }
}

extension KeyboardViewController {

  func undoLLM() {
    guard self.keyboardState.canUndoLLM else { return }
    self.navigateLLMHistory(to: self.keyboardState.llmHistoryIndex - 1)
  }

  func redoLLM() {
    guard self.keyboardState.canRedoLLM else { return }
    self.navigateLLMHistory(to: self.keyboardState.llmHistoryIndex + 1)
  }
}


