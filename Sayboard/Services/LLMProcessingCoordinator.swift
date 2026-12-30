
import Combine
import Darwin
import Foundation

import UIKit

@MainActor
final class LLMProcessingCoordinator: ObservableObject {

  let inferenceService = LLMInferenceService()

  weak var speechService: SpeechRecognitionService?
  weak var downloadService: LLMDownloadService?

  @Published private(set) var isProcessing = false {
    didSet { if !self.isProcessing { self.speechService?.speechWorkerGate.signal() } }
  }
  @Published private(set) var lastVoiceOutputIssue: String?

  private var memoryWarning: AnyCancellable?
  private var idleExpiry: Task<Void, Never>? {
    willSet { self.idleExpiry?.cancel() }
  }
  private var reuseUntil = ContinuousClock.now
  private var sawMemoryPressure = false
  private var typedTranslationActive = false
  private var idleTypedWeights = false

  func setupObservers() {
    self.memoryWarning = NotificationCenter.default.publisher(
      for: UIApplication.didReceiveMemoryWarningNotification
    ).receive(on: DispatchQueue.main).sink { [weak self] _ in
      self?.sawMemoryPressure = true
      self?.releaseIdleVoiceModel()
    }
    self.requestObserver?.stopObserving()
    self.requestObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestLLMProcessing
    ) { [weak self] in
      Task { @MainActor [weak self] in
        await self?.handleProcessingRequest()
      }
    }
  }

  private struct ValidatedRequest {
    let request: LLMRequest
    let modelPath: String
    let variant: LLMModelVariant
  }

  private static let safetyMarginSeconds: TimeInterval = 5
  private static let inferenceTimeoutSeconds: TimeInterval = 120

  private var requestObserver: DarwinNotificationObserver?
  private var activePreviewID: UUID?

  func processVoiceDictation(
    _ input: String, options: VoiceOutputConfiguration,
    sourceIsCantonese: Bool? = nil, previewToken: String? = nil, sourceLanguage: String? = nil
  ) async -> String? {
    guard options.needsLLM, !input.isEmpty else { return nil }
    self.lastVoiceOutputIssue = nil
    let started = CFAbsoluteTimeGetCurrent()
    FeatureDiagnostics.record(.voiceOutput, .started)
    guard let backgroundTask = await self.beginVoiceProcessing() else { return nil }
    let output = await self.processVoiceChunks(
      input, options: options, sourceIsCantonese: sourceIsCantonese, previewToken: previewToken,
      sourceLanguage: sourceLanguage
    )
    self.endVoiceProcessing(backgroundTask, successfulDictation: output != nil)
    if output != nil {
      FeatureDiagnostics.record(
        .voiceOutput, .completed,
        durationMs: Int((CFAbsoluteTimeGetCurrent() - started) * 1_000)
      )
    }
    return output
  }

  private func renderVoicePunctuation(_ text: String, options: VoiceOutputConfiguration,
                                      sourceLanguage: String? = nil) -> String {
    VoicePunctuationPolicy.render(text, enabled: options.punctuationEnabled,
      overrides: options.punctuationLanguagesWithoutMarks,
      language: VoicePunctuationPolicy.outputLanguage(target: options.target.rawValue,
        customLanguage: options.customLanguage, originalLanguage: sourceLanguage))
  }

  func processConversationTurn(
    _ source: String, options: VoiceOutputConfiguration,
    sourceLanguage: String? = nil, isRetranslation: Bool = false,
    onCleaned: @escaping @MainActor (String) -> Void
  ) async -> String? {
    guard !source.isEmpty, !Task.isCancelled else { return nil }
    if options.target == .original && !options.needsLLM {
      onCleaned(self.renderVoicePunctuation(source, options: options, sourceLanguage: sourceLanguage))
      return nil
    }
    self.lastVoiceOutputIssue = nil
    let started = CFAbsoluteTimeGetCurrent()
    FeatureDiagnostics.record(.conversation, .started)
    guard let backgroundTask = await self.beginVoiceProcessing() else { return nil }
    defer { self.endVoiceProcessing(backgroundTask) }

    if options.target != .original {
      guard !Task.isCancelled else { return nil }
      onCleaned(source)
    } else {
      if options.needsLLM {
        let cleanedStarted = CFAbsoluteTimeGetCurrent()
        let cleaned = await self.processVoiceChunks(source, options: options)
        guard !Task.isCancelled else { return nil }
        if let cleaned, !cleaned.isEmpty {
          onCleaned(self.renderVoicePunctuation(cleaned, options: options, sourceLanguage: sourceLanguage))
          FeatureDiagnostics.record(.speechFinalization, .completed,
            durationMs: Int((CFAbsoluteTimeGetCurrent() - cleanedStarted) * 1_000))
        } else {
          onCleaned(self.renderVoicePunctuation(source, options: options, sourceLanguage: sourceLanguage))
          FeatureDiagnostics.record(.speechFinalization, .fallback)
        }
      } else {
        onCleaned(source)
      }
      return nil
    }

    guard !Task.isCancelled else { return nil }
    let translateStarted = CFAbsoluteTimeGetCurrent()
    let translation = await self.processVoiceChunks(
      source, options: options,
      conversation: ConversationTranslationContext(
        sourceLanguage: sourceLanguage, isRetranslation: isRetranslation
      ),
      sourceIsCantonese: sourceLanguage.map { LanguagePriority.code($0) == "yue" },
      sourceLanguage: sourceLanguage
    )
    if translation != nil {
      FeatureDiagnostics.record(
        .voiceOutput, .completed,
        durationMs: Int((CFAbsoluteTimeGetCurrent() - translateStarted) * 1_000)
      )
      FeatureDiagnostics.record(
        .conversation, .completed,
        durationMs: Int((CFAbsoluteTimeGetCurrent() - started) * 1_000)
      )
    }
    return translation.map {
      self.renderVoicePunctuation($0, options: options, sourceLanguage: sourceLanguage)
    }
  }

  func setTypedTranslationActive(_ active: Bool) {
    self.typedTranslationActive = active
    if !active && self.idleTypedWeights { self.releaseIdleVoiceModel() }
  }

  /// Typed text uses the same on-device model ownership and guarded translation
  /// as speech, without dictation history, audio retention or transcription cleanup.
  func translateTypedText(_ source: String, sourceLanguage: String?,
                          options: VoiceOutputConfiguration) async -> String? {
    guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          options.target != .original, !Task.isCancelled else { return nil }
    self.lastVoiceOutputIssue = nil
    guard let backgroundTask = await self.beginVoiceProcessing(typedTranslation: true) else { return nil }
    defer { self.endVoiceProcessing(backgroundTask, typedTranslation: true) }
    return await self.processVoiceChunks(
      source, options: options,
      conversation: ConversationTranslationContext(sourceLanguage: sourceLanguage, isTypedText: true),
      sourceIsCantonese: sourceLanguage.map { LanguagePriority.code($0) == "yue" } ?? false,
      sourceLanguage: sourceLanguage
    )
  }

  private func processVoiceChunks(
    _ input: String, options: VoiceOutputConfiguration,
    conversation: ConversationTranslationContext? = nil, sourceIsCantonese: Bool? = nil,
    previewToken: String? = nil, sourceLanguage: String? = nil,
    keyboardRequestID: UUID? = nil, deadline: ContinuousClock.Instant? = nil
  ) async -> String? {
    var output = ""
    for chunk in MeetingTranslationPolicy.chunks(input) {
      guard self.canContinueTranslation(keyboardRequestID: keyboardRequestID) else {
        FeatureDiagnostics.record(.voiceOutput, .cancelled)
        return nil
      }
      guard let processed = await self.processVoiceChunk(
        chunk, options: options, conversation: conversation, sourceIsCantonese: sourceIsCantonese,
        previewToken: previewToken, prefix: String(output.suffix(240)),
        sourceLanguage: sourceLanguage, keyboardRequestID: keyboardRequestID, deadline: deadline
      ) else { return nil }
      output = MeetingTranslationPolicy.combined(output, next: processed)
    }
    guard self.canContinueTranslation(keyboardRequestID: keyboardRequestID) else {
      FeatureDiagnostics.record(.voiceOutput, .cancelled)
      return nil
    }
    return output.isEmpty ? nil : output
  }

  func translateMeetingChunks(
    _ chunks: [String], startingAt index: Int, options: VoiceOutputConfiguration,
    onTranslated: @MainActor (Int, String) -> Bool
  ) async -> Bool {
    guard options.target != .original,
          let pending = MeetingTranslationPolicy.pendingChunkIndices(
            totalChunks: chunks.count, startingAt: index
          ), !pending.isEmpty else { return false }
    self.lastVoiceOutputIssue = nil
    FeatureDiagnostics.record(.meetingTranslation, .started)
    guard let backgroundTask = await self.beginVoiceProcessing() else {
      FeatureDiagnostics.record(.meetingTranslation, .failed)
      return false
    }
    defer { self.endVoiceProcessing(backgroundTask) }
    for current in pending {
      guard !Task.isCancelled else {
        FeatureDiagnostics.record(.meetingTranslation, .cancelled)
        return false
      }
      guard let translated = await self.processVoiceChunk(chunks[current], options: options) else {
        FeatureDiagnostics.record(
          .meetingTranslation, Task.isCancelled ? .cancelled : .failed
        )
        return false
      }
      let displayed = VoicePunctuationPolicy.render(
        translated, enabled: options.punctuationEnabled,
        overrides: options.punctuationLanguagesWithoutMarks,
        language: VoicePunctuationPolicy.outputLanguage(target: options.target.rawValue,
          customLanguage: options.customLanguage, originalLanguage: nil)
      )
      guard !Task.isCancelled, onTranslated(current + 1, displayed) else {
        if !Task.isCancelled {
          self.lastVoiceOutputIssue = "Unable to save the translated section locally."
        }
        FeatureDiagnostics.record(
          .meetingTranslation, Task.isCancelled ? .cancelled : .failed
        )
        return false
      }
    }
    FeatureDiagnostics.record(.meetingTranslation, .completed)
    return true
  }

  private func beginVoiceProcessing(typedTranslation: Bool = false) async -> UIBackgroundTaskIdentifier? {
    guard !self.isProcessing, self.speechService?.canBeginTextWork != false else {
      self.lastVoiceOutputIssue = "The text model is busy. Try again when the current task finishes."
      FeatureDiagnostics.record(.voiceOutput, .blocked, failureReason: .busy)
      return nil
    }
    guard let downloads = self.downloadService, downloads.hasUsableModel else {
      self.lastVoiceOutputIssue = "No usable text model is selected. Check Settings → Text Model."
      FeatureDiagnostics.record(.voiceOutput, .unavailable, failureReason: .noTextModel)
      return nil
    }
    let settings = SharedSettings()
    let variant = settings.selectedLLMVariant
    guard let modelPath = downloads.modelFileURL(for: variant)?.path else {
      self.lastVoiceOutputIssue = "The selected text model file is missing."
      FeatureDiagnostics.record(.voiceOutput, .unavailable, failureReason: .missingModelFile)
      return nil
    }
    self.isProcessing = true
    settings.isLLMProcessing = true
    let backgroundTask = self.beginInferenceBackgroundTask()
    let prepared = await self.prepareForInference(variant: variant, modelPath: modelPath,
      typedTranslation: typedTranslation)
    guard prepared, !Task.isCancelled else {
      if !Task.isCancelled {
        self.lastVoiceOutputIssue = "The text model could not load. Check available memory."
      }
      FeatureDiagnostics.record(
        .voiceOutput, Task.isCancelled ? .cancelled : .failed,
        failureReason: Task.isCancelled ? nil : .modelLoadFailed
      )
      self.endVoiceProcessing(backgroundTask)
      return nil
    }
    return backgroundTask
  }

  private func canRetainVoiceWeights(_ variant: LLMModelVariant) -> Bool {
    guard !self.sawMemoryPressure, let speechService = self.speechService,
          speechService.isStopping, speechService.session.isSessionActive,
          speechService.activeLoadState == .loaded else { return false }
    return LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: ProcessInfo.processInfo.physicalMemory,
      availableBytes: UInt64(os_proc_available_memory()), textModelMB: variant.ramRequirementMB
    )
  }

  private func canRetainTypedWeights(_ variant: LLMModelVariant) -> Bool {
    // Never hold typed weights alongside a parked/active speech session.
    guard self.typedTranslationActive, !self.sawMemoryPressure,
          self.speechService?.session.isSessionActive != true,
          self.speechService?.canBeginTextWork != false else { return false }
    return LLMDevicePolicy.canRetainVoiceWeights(
      physicalBytes: ProcessInfo.processInfo.physicalMemory,
      availableBytes: UInt64(os_proc_available_memory()), textModelMB: variant.ramRequirementMB
    )
  }

  func releaseIdleVoiceModel() {
    self.idleExpiry = nil
    self.idleTypedWeights = false
    guard self.inferenceService.loadState == .weightsOnly else { return }
    self.inferenceService.unloadModel()
    FeatureDiagnostics.record(.textModel, .idleCancelled)
  }

  private func finishVoiceModel(successfulDictation: Bool, typedTranslation: Bool = false) {
    guard (successfulDictation || typedTranslation), !Task.isCancelled,
          let downloads = self.downloadService,
          downloads.selectedVariant == SharedSettings().selectedLLMVariant,
          (typedTranslation ? self.canRetainTypedWeights(downloads.selectedVariant)
            : self.canRetainVoiceWeights(downloads.selectedVariant)),
          self.inferenceService.discardVoiceContext() else {
      self.inferenceService.unloadModel()
      return
    }
    self.idleTypedWeights = typedTranslation
    FeatureDiagnostics.record(.textModel, .idleStarted)
    let expiry = ContinuousClock.now.advanced(by: LLMDevicePolicy.voiceWeightsLifetime)
    self.reuseUntil = expiry
    self.idleExpiry = Task { @MainActor [weak self] in
      do { try await Task.sleep(until: expiry, clock: .continuous) }
      catch { return }
      guard !Task.isCancelled else { return }
      self?.releaseIdleVoiceModel()
    }
  }

  private func endVoiceProcessing(
    _ backgroundTask: UIBackgroundTaskIdentifier, successfulDictation: Bool = false, typedTranslation: Bool = false
  ) {
    self.finishVoiceModel(successfulDictation: successfulDictation, typedTranslation: typedTranslation)
    SharedSettings().isLLMProcessing = false
    self.isProcessing = false
    self.endInferenceBackgroundTask(backgroundTask)
  }

  private func processVoiceChunk(
    _ rawInput: String, options: VoiceOutputConfiguration,
    conversation: ConversationTranslationContext? = nil,
    sourceIsCantonese explicitSource: Bool? = nil, previewToken: String? = nil,
    prefix: String = "", sourceLanguage: String? = nil, keyboardRequestID: UUID? = nil,
    deadline: ContinuousClock.Instant? = nil
  ) async -> String? {
    let source = options.target != .original
      ? CantoneseOutput.translationSource(
        rawInput, knownCantonese: explicitSource, detectedLanguage: sourceLanguage
      ) : (text: rawInput, isCantonese: explicitSource ?? false)
    let input = source.text
    let sourceIsCantonese = source.isCantonese
    let effectiveTarget = options.effectiveTarget
    let translatesCantonese = sourceIsCantonese && effectiveTarget != .original && effectiveTarget != .cantonese
    let germanFromCantonese = sourceIsCantonese && effectiveTarget == .german
    let producesCantonese = CantoneseTranslationQuality.applies(to: options)
    // The conversation-only guard belongs to the shared translation path. Unknown or
    // multilingual source languages are deliberately left unclaimed, not guessed.
    let dayContext = ConversationTranslationContext(
      sourceLanguage: sourceIsCantonese ? "yue" : (conversation?.sourceLanguage ?? sourceLanguage)
    )
    let foodTargetLanguage = effectiveTarget == .german ? "de" : effectiveTarget == .english ? "en" : ""
    var result: String?
    for attempt in 1...VoiceOutputPrompt.maximumTranslationAttempts {
      guard self.canContinueTranslation(keyboardRequestID: keyboardRequestID) else { return nil }
      let basePrompt = conversation?.prompt(for: options, retry: attempt > 1)
        ?? (attempt == 1 ? VoiceOutputPrompt.compactPrompt(for: options, sourceIsCantonese: sourceIsCantonese)
          : VoiceOutputPrompt.retryPrompt(for: options, sourceIsCantonese: sourceIsCantonese))
      let meaningHint = CantoneseGermanMeaning.promptHint(
        source: input, enabled: germanFromCantonese, retry: attempt > 1
      )
      let localizedHint = producesCantonese
        ? CantoneseTranslationQuality.hint(
          source: input, retry: attempt > 1, sourceLanguage: dayContext.sourceLanguage,
          register: options.register
        ) : meaningHint
      let prompt = localizedHint.isEmpty ? basePrompt : basePrompt + "\n" + localizedHint
      // Until the translation is validated, leave the original Cantonese preview
      // visible instead of showing unvalidated model fragments.
      let preview = self.previewHandler(
        token: translatesCantonese || producesCantonese ? nil : previewToken, options: options, prefix: prefix, retry: attempt > 1
      )
      defer { self.activePreviewID = nil }
      result = await self.runInferenceWithTimeout(
        systemPrompt: prompt,
        userText: input, assistantPrefill: "",
        maxOutputTokens: producesCantonese ? min(320, max(48, input.utf8.count + 24))
          : min(512, max(192, input.utf8.count * 2)),
        preview: preview, operationDeadline: deadline
      )
      guard self.canContinueTranslation(keyboardRequestID: keyboardRequestID) else { return nil }
      if let candidate = result?.trimmingCharacters(in: .whitespacesAndNewlines),
         !candidate.isEmpty,
         VoiceLanguageValidator.matches(
           candidate, target: options.target, customLanguage: options.customLanguage,
           checksShortUtterances: true, rejectsHan: germanFromCantonese
         ),
         CantoneseGermanMeaning.avoidsLiteralCalque(source: input, output: candidate, enabled: germanFromCantonese),
         CantoneseGermanMeaning.preservesKinship(source: input, output: candidate, enabled: germanFromCantonese),
         CantoneseTranslationQuality.usable(
           candidate, source: input, enabled: producesCantonese, register: options.register,
           sourceLanguage: dayContext.sourceLanguage
         ),
         FoodOrderingChoice.preserves(source: input, output: candidate,
           sourceLanguage: dayContext.sourceLanguage, targetLanguage: foodTargetLanguage),
         dayContext.preservesRelativeDay(source: input, output: candidate, options: options),
         (input.count < 30 || candidate.count <= max(input.count * 4, input.count + 200)) {
        self.lastVoiceOutputIssue = nil
        return CantoneseOutput.normalizeForOutput(candidate, options: options)
      }
      if attempt < VoiceOutputPrompt.maximumTranslationAttempts {
        FeatureDiagnostics.record(.voiceOutput, .fallback)
      }
    }
    guard self.canContinueTranslation(keyboardRequestID: keyboardRequestID) else {
      FeatureDiagnostics.record(.voiceOutput, .cancelled)
      return nil
    }
    guard let output = result?.trimmingCharacters(in: .whitespacesAndNewlines),
          !output.isEmpty else {
      self.lastVoiceOutputIssue = "The text model returned no usable result. Retry or choose a different Text Model."
      FeatureDiagnostics.record(.voiceOutput, .failed, failureReason: .inferenceUnavailable)
      return nil
    }
    guard VoiceLanguageValidator.matches(
      output, target: options.target, customLanguage: options.customLanguage,
      checksShortUtterances: true, rejectsHan: germanFromCantonese
    ) else {
      self.lastVoiceOutputIssue = "The result was not in the requested language. Try another Text Model."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .invalidTargetLanguage)
      return nil
    }
    if !CantoneseTranslationQuality.usable(
      output, source: input, enabled: producesCantonese, register: options.register,
      sourceLanguage: dayContext.sourceLanguage
    ) {
      self.lastVoiceOutputIssue = "The Cantonese translation did not pass the quality check. The original transcript was preserved."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .invalidCantoneseTranslation)
      return nil
    }
    if !CantoneseGermanMeaning.avoidsLiteralCalque(source: input, output: output, enabled: germanFromCantonese) {
      self.lastVoiceOutputIssue = "The German translation took an idiom literally. The original transcript was preserved."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .literalCantoneseCalque)
      return nil
    }
    if !CantoneseGermanMeaning.preservesKinship(source: input, output: output, enabled: germanFromCantonese) {
      self.lastVoiceOutputIssue = "The German translation changed the meaning. The original transcript was preserved."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .changedKinship)
      return nil
    }
    if !FoodOrderingChoice.preserves(source: input, output: output,
      sourceLanguage: dayContext.sourceLanguage, targetLanguage: foodTargetLanguage) {
      self.lastVoiceOutputIssue = "The translation omitted an ordering choice. The original transcript was preserved."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .omittedOrderingChoice)
      return nil
    }
    if !dayContext.preservesRelativeDay(source: input, output: output, options: options) {
      self.lastVoiceOutputIssue = "The translation changed the day mentioned. Original transcript saved."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .changedRelativeDay)
      return nil
    }
    if input.count >= 30, output.count > max(input.count * 4, input.count + 200) {
      self.lastVoiceOutputIssue = "The model output was unexpectedly long. Retry with another Text Model."
      FeatureDiagnostics.record(.voiceOutput, .rejected, failureReason: .oversizedOutput)
      return nil
    }
    self.lastVoiceOutputIssue = nil
    return CantoneseOutput.normalizeForOutput(output, options: options)
  }

  private func canContinueTranslation(keyboardRequestID: UUID?) -> Bool {
    guard !Task.isCancelled else { return false }
    guard let keyboardRequestID else { return true }
    return LLMOperationPolicy.canPublish(
      requestID: keyboardRequestID, currentRequestID: LLMBridge.readRequest()?.requestID,
      cancelled: false
    )
  }

  private func previewHandler(
    token: String?, options: VoiceOutputConfiguration, prefix: String, retry: Bool
  ) -> LLMInferenceService.Preview? {
    guard let token else { return nil }
    let id = UUID()
    self.activePreviewID = id
    let stage: VoiceProcessingStage = options.target == .original ? .editing : .translating
    if retry {
      TranscriptionBridge.writeVoiceProgress(stage, draft: prefix.isEmpty ? nil : prefix, for: token)
    }
    let started = ProcessInfo.processInfo.systemUptime
    return { [weak self] text in
      Task { @MainActor [weak self] in
        guard let self, self.activePreviewID == id else { return }
        let settings = SharedSettings()
        guard settings.dictationSessionToken == token, settings.experimentalLiveDictationEnabled,
              settings.voiceOutputConfiguration == options else { return }
        let draft = MeetingTranslationPolicy.combined(prefix, next: text)
        if TranscriptionBridge.readVoiceProgress()?.draft == nil {
          FeatureDiagnostics.record(.voiceOutput, .firstUpdate,
            durationMs: Int((ProcessInfo.processInfo.systemUptime - started) * 1_000),
            operationID: token)
        }
        TranscriptionBridge.writeVoiceProgress(stage, draft: draft, for: token)
      }
    }
  }

  private func handleProcessingRequest() async {
    guard let request = LLMBridge.readRequest() else { return }
    guard !self.isProcessing, self.speechService?.isStopping != true,
          self.speechService?.canBeginTextWork != false else {
      LLMBridge.writeStatus(.busy, requestID: request.requestID)
      LLMBridge.clearRequest(matching: request.requestID)
      FeatureDiagnostics.record(.aiActions, .blocked,
        operationID: request.requestID.uuidString, phase: .busy)
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.llmProcessingFailed)
      return
    }
    FeatureDiagnostics.record(.aiActions, .started)
    DiagnosticLog.write("llm: request received")

    guard !SharedSettings().isDictationLocked else {
      FeatureDiagnostics.record(.aiActions, .blocked)
      LLMBridge.writeStatus(.rejected, requestID: request.requestID)
      LLMBridge.clearRequest(matching: request.requestID)
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.llmProcessingFailed)
      return
    }

    // Bound all chunks/retries together and leave a buffer before the extension's 180s timeout.
    let translationDeadline = ContinuousClock.now.advanced(by: .seconds(145))
    self.isProcessing = true
    let settings = SharedSettings()
    settings.isLLMProcessing = true
    LLMBridge.writeStatus(.accepted, requestID: request.requestID)
    FeatureDiagnostics.record(.aiActions, .queued,
      operationID: request.requestID.uuidString, phase: .accepted)
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.llmProcessingStarted)
    let stylingHost = OnboardingTextEntry.stylingHost(settings.hostBundleId)

    defer {
      self.inferenceService.unloadModel()
      self.isProcessing = false
      settings.isLLMProcessing = false
      let terminalPhase = LLMBridge.readStatus(matching: request.requestID)?.phase
      if terminalPhase?.isTerminal != true {
        LLMBridge.writeStatus(.failed, requestID: request.requestID)
      }
      LLMBridge.clearRequest(matching: request.requestID)
      if terminalPhase != .completed {
        TranscriptionBridge.postDarwinNotification(DarwinNotificationName.llmProcessingFailed)
      }
    }

    guard let validated = self.validateRequest(settings: settings, request: request) else { return }

    let bgTaskID = self.beginInferenceBackgroundTask()
    defer { self.endInferenceBackgroundTask(bgTaskID) }

    let prepared = await self.prepareForInference(
      variant: validated.variant, modelPath: validated.modelPath
    )

    guard prepared, !Task.isCancelled else {
      let state = String(describing: self.inferenceService.loadState)
      FeatureDiagnostics.record(.aiActions, .failed)
      DiagnosticLog.write("llm: load failed, state=\(state)")
      return
    }
    DiagnosticLog.write("llm: model loaded")

    let result: String?
    if validated.request.action == .translate,
       let rawTarget = validated.request.translationTarget,
       let target = VoiceOutputTarget(rawValue: rawTarget) {
      let outputOptions = VoiceOutputConfiguration(
        cleanupEnabled: false, target: target, register: .faithful,
        customLanguage: validated.request.customTranslationLanguage ?? ""
      )
      let knownCantonese: Bool? = validated.request.language.map(LanguagePriority.code) == "yue"
        ? true : nil
      result = await self.processVoiceChunks(
        validated.request.text, options: outputOptions, sourceIsCantonese: knownCantonese,
        sourceLanguage: validated.request.language, keyboardRequestID: validated.request.requestID,
        deadline: translationDeadline
      )
    } else {
      let systemPrompt = self.buildSystemPrompt(for: validated.request, settings: settings)
      let prefill = validated.request.action.continuesInput ? validated.request.text : ""
      result = await self.runInferenceWithTimeout(
        systemPrompt: systemPrompt, userText: validated.request.text, assistantPrefill: prefill
      )
    }

    if let result, !result.isEmpty {
      let styledResult = self.styled(
        result, action: validated.request.action, host: stylingHost, settings: settings
      )
      // Apply explicitly chosen voice-language punctuation to a postprocessing
      // request only when it owns a dictation delivery, never manual host edits.
      let finalResult: String
      if validated.request.sourceDeliveryID != nil,
         let overrides = settings.voiceOutputConfiguration.punctuationLanguagesWithoutMarks {
        let language = VoicePunctuationPolicy.outputLanguage(
          target: validated.request.translationTarget ?? "original",
          customLanguage: validated.request.customTranslationLanguage ?? "",
          originalLanguage: validated.request.language)
        finalResult = VoicePunctuationPolicy.render(styledResult, enabled: true,
          overrides: overrides, language: language)
      } else {
        finalResult = styledResult
      }
      // Check the live request and cancellation before the irreversible App Group write.
      guard LLMOperationPolicy.canPublish(
        requestID: validated.request.requestID,
        currentRequestID: LLMBridge.readRequest()?.requestID,
        cancelled: Task.isCancelled
      ) else {
        LLMBridge.writeStatus(.cancelled, requestID: validated.request.requestID)
        FeatureDiagnostics.record(.aiActions, .cancelled)
        return
      }
      if LLMBridge.writeResult(finalResult, requestID: validated.request.requestID) {
        TranscriptionBridge.postDarwinNotification(DarwinNotificationName.llmProcessingComplete)
        FeatureDiagnostics.record(.aiActions, .completed)
        DiagnosticLog.write("llm: complete, result=\(finalResult.count) chars")
      } else {
        FeatureDiagnostics.record(.aiActions, .failed)
        DiagnosticLog.write("llm: result could not be saved in shared storage")
      }
    } else {
      FeatureDiagnostics.record(.aiActions, .failed)
      DiagnosticLog.write("llm: FAILED, inference produced nothing")
    }

  }

  private func validateRequest(settings: SharedSettings, request: LLMRequest) -> ValidatedRequest? {
    settings.synchronize()
    if request.action == .translate {
      guard let rawTarget = request.translationTarget,
            let target = VoiceOutputTarget(rawValue: rawTarget), target != .original,
            target.targetInstruction(customLanguage: request.customTranslationLanguage ?? "") != nil else {
        return nil
      }
    }
    DiagnosticLog.write("llm: text=\(request.text.count) chars, action=\(request.action.rawValue)")

    guard let downloadService = self.downloadService, downloadService.hasUsableModel else {
      DiagnosticLog.write("llm: no usable model, selected=\(settings.selectedLLMVariant.rawValue)")
      return nil
    }

    let variant = settings.selectedLLMVariant
    guard let modelPath = downloadService.modelFileURL(for: variant)?.path else {
      DiagnosticLog.write("llm: model file missing for \(variant.rawValue)")
      return nil
    }
    DiagnosticLog.write("llm: variant=\(variant.rawValue), template=\(variant.chatTemplate.rawValue)")

    return ValidatedRequest(request: request, modelPath: modelPath, variant: variant)
  }

  private func beginInferenceBackgroundTask() -> UIBackgroundTaskIdentifier {
    var bgTaskID = UIBackgroundTaskIdentifier.invalid
    bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "LLMInference") {
      DiagnosticLog.write("llm: background task EXPIRED — suspension imminent")
      UIApplication.shared.endBackgroundTask(bgTaskID)
      bgTaskID = .invalid
    }
    let remaining = UIApplication.shared.backgroundTimeRemaining
    let budget = remaining < .greatestFiniteMagnitude ? "\(Int(remaining))s" : "unlimited"
    DiagnosticLog.write("llm: bg task started, budget=\(budget)")
    return bgTaskID
  }

  private func endInferenceBackgroundTask(_ taskID: UIBackgroundTaskIdentifier) {
    if taskID != .invalid {
      UIApplication.shared.endBackgroundTask(taskID)
    }
  }

  private func prepareForInference(variant: LLMModelVariant, modelPath: String, typedTranslation: Bool = false) async -> Bool {
    self.sawMemoryPressure = false
    let reusingWeights = self.idleExpiry != nil && ContinuousClock.now < self.reuseUntil
      && self.idleTypedWeights == typedTranslation
      && (typedTranslation ? self.canRetainTypedWeights(variant) : self.canRetainVoiceWeights(variant))
      && self.inferenceService.canReuseVoiceWeights(variant: variant, path: modelPath)
    if reusingWeights {
      self.idleExpiry = nil
      self.idleTypedWeights = false
    } else {
      self.releaseIdleVoiceModel()
    }
    var keptRecognizer = false
    if let speechService = self.speechService {
      guard speechService.canBeginTextWork else { return false }
      keptRecognizer = (reusingWeights && !typedTranslation) || (speechService.isStopping && speechService.isSessionActive
        && speechService.activeLoadState == .loaded
        && LLMDevicePolicy.canKeepRecognizer(
          physicalBytes: ProcessInfo.processInfo.physicalMemory,
          availableBytes: UInt64(os_proc_available_memory()), textModelMB: variant.ramRequirementMB
        ))
      if keptRecognizer {
        FeatureDiagnostics.record(.speechModel, .resumed,
          operationID: speechService.activeDictationToken)
      } else {
        guard await speechService.unloadForLLMProcessing() else { return false }
      }
    }
    guard !Task.isCancelled else { return false }
    if !self.inferenceService.matchesLoadedModel(variant: variant, path: modelPath) {
      await self.inferenceService.loadModel(variant: variant, path: modelPath)
      if keptRecognizer, !Task.isCancelled, self.inferenceService.loadState != .loaded,
         let speechService = self.speechService, await speechService.unloadForLLMProcessing() {
        FeatureDiagnostics.record(.speechModel, .fallback, operationID: speechService.activeDictationToken)
        self.inferenceService.unloadModel()
        await self.inferenceService.loadModel(variant: variant, path: modelPath)
      }
    }
    return !Task.isCancelled &&
      self.inferenceService.matchesLoadedModel(variant: variant, path: modelPath)
  }

  private func styled(_ text: String, action: LLMAction, host: String?, settings: SharedSettings) -> String {
    guard action != .translate, action != .addPunctuation, action != .fixGrammar else { return text }
    let resolvedStyle = AppStyleStore().resolvedStyle(
      hostBundleId: host,
      defaultStyle: settings.defaultWritingStyle,
    )
    return TextStyleFormatter.format(text, style: resolvedStyle)
  }

  private func buildSystemPrompt(for request: LLMRequest, settings: SharedSettings) -> String {
    let language = request.language
    if
      let customId = request.customPromptId,
      let custom = settings.llmCustomPrompts.first(where: { $0.id == customId })
    {
      return LLMPromptTemplates.systemPrompt(for: custom, language: language)
    }
    return LLMPromptTemplates.systemPrompt(for: request.action, language: language)
  }

  private func runInferenceWithTimeout(
    systemPrompt: String,
    userText: String,
    assistantPrefill: String,
    maxOutputTokens: Int? = nil, preview: LLMInferenceService.Preview? = nil,
    operationDeadline: ContinuousClock.Instant? = nil
  ) async -> String? {
    let remaining = UIApplication.shared.backgroundTimeRemaining
    let foregroundBudget: TimeInterval =
      SharedSettings().selectedLLMVariant == .hereticLarge ? 110 : 75
    let perAttemptDeadline = remaining < .greatestFiniteMagnitude
      ? min(foregroundBudget, max(0, remaining - Self.safetyMarginSeconds))
      : foregroundBudget
    let remainingOperationSeconds = operationDeadline.map {
      TimeInterval(ContinuousClock.now.duration(to: $0).components.seconds)
    }
    let deadline = min(perAttemptDeadline, remainingOperationSeconds ?? perAttemptDeadline)
    guard deadline >= 5, !Task.isCancelled else { return nil }
    let output = await self.inferenceService.process(
      systemPrompt: systemPrompt, userText: userText,
      assistantPrefill: assistantPrefill, maxOutputTokens: maxOutputTokens,
      deadlineSeconds: deadline, preview: preview
    )
    return Task.isCancelled ? nil : output
  }

}
