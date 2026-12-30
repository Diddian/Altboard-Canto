
import Accelerate
import Foundation

extension SpeechRecognitionService {

  func isCurrentDictation(_ token: String?) -> Bool {
    self.settings.synchronize()
    guard let token, self.activeDictationToken == token else { return false }
    let current = !Task.isCancelled && DictationRequestPolicy.isCurrent(
      started: token, current: self.settings.dictationSessionToken,
      cancelled: self.settings.dictationCancellationRequested
        || TranscriptionBridge.cancellationToken() == token
    )
    if !current { self.cancelRecording() }
    return current
  }

  func reportSignalStats(samples: [Float], engine: String, loadState: String) {
    var peak: Float = 0
    var mean: Float = 0
    vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
    vDSP_rmsqv(samples, 1, &mean, vDSP_Length(samples.count))
    let assumedDuration = Double(samples.count) / 16_000
    DiagnosticLog.write(
      "transcribe: engine=\(engine) load=\(loadState) samples=\(samples.count) "
        + "peak=\(peak) rms=\(mean) assumedDuration=\(String(format: "%.2f", assumedDuration))s"
    )
  }

  func styled(_ text: String, host: String?) -> String {
    let resolvedStyle = AppStyleStore().resolvedStyle(
      hostBundleId: host,
      defaultStyle: self.settings.defaultWritingStyle,
    )
    let formatted = TextStyleFormatter.format(text, style: resolvedStyle)
    return SnippetExpander.expand(formatted, snippets: self.settings.snippets)
  }

  func runFinalTranscription(samples: [Float], stylingHost: String?) async {
    let requestToken = self.settings.dictationSessionToken
    guard self.isCurrentDictation(requestToken) else { return }
    let isHistoryPractice = self.ownsHistoryPractice(requestToken)
    let sharesLivePreview = self.settings.experimentalLiveDictationEnabled && !isHistoryPractice
    let engine = self.settings.selectedVariant.engine
    let loadState = String(describing: self.activeLoadState)

    guard !samples.isEmpty else {
      FeatureDiagnostics.record(.speech, .failed)
      DiagnosticLog.write("transcribe: ABORT — 0 samples reached the model")
      self.settings.setLastDictationOutcome(.engineFailed, for: requestToken)
      return
    }

    self.reportSignalStats(samples: samples, engine: String(describing: engine), loadState: loadState)
    FeatureDiagnostics.record(.speechAudio, .completed, durationMs: samples.count / 16)
    let recognitionStarted = CFAbsoluteTimeGetCurrent()

    let result = await self.transcribeSamples(samples)

    let decodeDurationMs = Int((CFAbsoluteTimeGetCurrent() - recognitionStarted) * 1_000)
    let decodeEvent: FeatureDiagnostics.Event
    switch result {
    case .text: decodeEvent = .completed
    case .noSpeech: decodeEvent = .noSpeech
    case .failed: decodeEvent = .failed
    }
    FeatureDiagnostics.record(
      .speechDecode, decodeEvent, durationMs: decodeDurationMs,
      speechEngine: FeatureDiagnostics.SpeechEngine(rawValue: String(describing: engine)),
      audioDurationMs: samples.count / 16, residentMB: ProcessFootprint.residentMB()
    )
    guard self.isCurrentDictation(requestToken) else { return }
    DictationBreadcrumb.record(
      "asr: \(String(describing: engine)) completed in \(String(format: "%.1f", Double(decodeDurationMs) / 1_000))s"
    )

    switch result {
    case .text: self.settings.setLastDictationOutcome(nil, for: requestToken)
    case .noSpeech:
      self.settings.setLastDictationOutcome(.noSpeech, for: requestToken)
      FeatureDiagnostics.record(.speech, .noSpeech)
    case .failed:
      self.settings.setLastDictationOutcome(.engineFailed, for: requestToken)
      FeatureDiagnostics.record(.speech, .failed)
    }

    if case .text(let output) = result {
      let rawText = TextSanitizer.sanitize(output.text)
      guard !rawText.isEmpty else {
        self.settings.setLastDictationOutcome(.noSpeech, for: requestToken)
        FeatureDiagnostics.record(.speech, .noSpeech)
        return
      }
      self.currentRawTranscription = rawText
      if let unexpected = PreferredVoiceLanguages.unexpectedScript(
        in: rawText, allowed: self.recordingSpokenLanguages
      ) {
        FeatureDiagnostics.record(.language, .fallback)
        DiagnosticLog.write(
          "asr: unpreferred script '\(unexpected)' detected; source retained for output processing"
        )
      }

      self.settings.synchronize()
      let savedCorrections = self.settings.cantoneseCorrectionRules
      let corrections = CantoneseCorrections.applyDetailed(
        rawText, customRules: savedCorrections
      )
      let correctedText = LatinSpeechCorrectionLearning.apply(
        corrections.text,
        languages: self.recordingSpokenLanguages,
        defaults: AppGroup.sharedDefaults
      )
      DiagnosticLog.write(
        "voice: saved correction rules=\(savedCorrections.count) matches=\(corrections.matchedRules)"
      )

      var deliveredText: String?
      for attempt in 1...VoiceOutputSelectionPolicy.maximumAttempts {
        self.settings.synchronize()
        let options = self.settings.voiceOutputConfiguration
        let source = CantoneseOutput.sourceForDictation(
          correctedText, preferredLanguages: self.recordingSpokenLanguages, target: options.target
        )
        let stage: VoiceProcessingStage = options.target != .original ? .translating
          : (options.needsLLM ? .editing : .finalizing)
        if !isHistoryPractice {
          TranscriptionBridge.writeVoiceProgress(
            stage, rawPreview: sharesLivePreview ? source.previewText : nil,
            for: requestToken
          )
        }

        var finalText = source.text
        var modelOutputMissing = false
        if options.needsLLM {
          let processed = await self.llmCoordinator?.processVoiceDictation(
            source.text, options: options, sourceIsCantonese: source.knownCantonese,
            previewToken: sharesLivePreview ? requestToken : nil, sourceLanguage: source.languageHint
          )
          if let processed, !processed.isEmpty {
            finalText = processed
          } else {
            modelOutputMissing = true
          }
        }

        guard self.isCurrentDictation(requestToken) else { return }
        self.settings.synchronize()
        switch VoiceOutputSelectionPolicy.decide(
          processed: options, current: self.settings.voiceOutputConfiguration,
          attempt: attempt
        ) {
        case .retry:
          FeatureDiagnostics.record(.voiceOutput, .interrupted)
          DiagnosticLog.write("voice: output preference changed during processing; retrying")
          continue
        case .reject:
          FeatureDiagnostics.record(.voiceOutput, .rejected)
          self.settings.setLastDictationOutcome(.processingFailed, for: requestToken)
          DiagnosticLog.write("voice: repeated output changes prevented safe delivery")
          return
        case .deliver:
          break
        }

        if modelOutputMissing {
          if options.target != .original {
            self.settings.setLastDictationOutcome(.processingFailed, for: requestToken)
            FeatureDiagnostics.record(.voiceOutput, .failed, failureReason: .inferenceUnavailable)
            DiagnosticLog.write("voice: selected output language unavailable; raw speech retained in history")
            return
          }
          FeatureDiagnostics.record(.voiceOutput, .fallback)
        }

        let displayText = TechnicalTextFormatter.format(
          CantoneseOutput.normalizeDictation(
            finalText, options: options, preferredLanguages: self.recordingSpokenLanguages
          )
        )
        let styledText = self.styled(displayText, host: stylingHost)
        let bridgeText: String
        switch options.effectiveTarget {
        case .original, .cantonese, .traditionalChinese:
          let finalCorrection = CantoneseCorrections.applyDetailed(
            styledText, customRules: savedCorrections, afterChineseConversion: true
          )
          // A correction may reintroduce the opposite script after we render the transcript.
          // Re-enforce a user-selected Mandarin script at the final keyboard handoff.
          let mandarin = CantoneseOutput.originalMandarinScript(
            preferredLanguages: self.recordingSpokenLanguages
          )
          if options.effectiveTarget == .traditionalChinese
              || (options.effectiveTarget == .original && mandarin != nil) {
            bridgeText = CantoneseOutput.normalizeDictation(
              finalCorrection.text, options: options, preferredLanguages: self.recordingSpokenLanguages
            )
          } else {
            bridgeText = finalCorrection.text
          }
          DiagnosticLog.write("voice: final user correction matches=\(finalCorrection.matchedRules)")
        default:
          bridgeText = options.isSimplifiedChinese
            ? VoiceOutputScriptPolicy.simplify(styledText) : styledText
        }

        self.settings.synchronize()
        switch VoiceOutputSelectionPolicy.decide(
          processed: options, current: self.settings.voiceOutputConfiguration,
          attempt: attempt
        ) {
        case .retry:
          FeatureDiagnostics.record(.voiceOutput, .interrupted)
          DiagnosticLog.write("voice: output preference changed before delivery; retrying")
          continue
        case .reject:
          FeatureDiagnostics.record(.voiceOutput, .rejected)
          self.settings.setLastDictationOutcome(.processingFailed, for: requestToken)
          DiagnosticLog.write("voice: output preference changed too often to deliver")
          return
        case .deliver:
          break
        }

        guard self.isCurrentDictation(requestToken) else { return }
        self.settings.lastVoiceOutputProcessed = options.needsLLM && !modelOutputMissing
        let finalOutput = VoicePunctuationPolicy.render(
          bridgeText, enabled: options.punctuationEnabled,
          overrides: options.punctuationLanguagesWithoutMarks,
          language: VoicePunctuationPolicy.outputLanguage(
            target: options.target.rawValue, customLanguage: options.customLanguage,
            originalLanguage: VoicePunctuationPolicy.originalLanguage(
              preferred: self.recordingSpokenLanguages, knownCantonese: source.knownCantonese == true,
              hint: source.languageHint
            )
          )
        )
        if !isHistoryPractice {
          TranscriptionBridge.writeVoiceProgress(
            .finalizing, draft: sharesLivePreview ? finalOutput : nil,
            for: requestToken
          )
        }
        self.currentTranscription = finalOutput
        self.currentAcceptedTranslationCode = PreferredVoiceLanguages.acceptedTranslationCode(
          for: options, receivedModelOutput: !modelOutputMissing
        )
        deliveredText = finalOutput
        break
      }
      guard let bridgeText = deliveredText else {
        self.settings.setLastDictationOutcome(.processingFailed, for: requestToken)
        FeatureDiagnostics.record(.voiceOutput, .failed)
        return
      }

      if let start = output.firstWordStart, let end = output.lastWordEnd {
        self.currentWordBoundaries = (start: start, end: end)
      } else {
        self.currentWordBoundaries = nil
      }

      FeatureDiagnostics.record(.speech, .completed,
        durationMs: Int((CFAbsoluteTimeGetCurrent() - recognitionStarted) * 1_000))
      DiagnosticLog.write("transcribe: SUCCESS \(bridgeText.count) chars recognized")
    } else {
      self.currentWordBoundaries = nil
      DiagnosticLog.write("transcribe: no deliverable text")
    }
  }

  func saveHistoryRecord(preserveUntranscribedAudio: Bool = false) {
    guard let fileName = self.currentAudioFileName else { return }
    defer {
      self.currentAudioFileName = nil
      self.currentWordBoundaries = nil
    }
    let capturedAudio = self.audioRecorder.stopRecording()
    // Never delete or attach a different capture's audio. The planned basename
    // is unique to this dictation and nil when it never entered History.
    var usableAudio = capturedAudio.flatMap { audio in
      audio.url.lastPathComponent == fileName ? audio : nil
    }
    self.settings.synchronize()
    if self.settings.retentionPolicy == .never {
      // If the preference changed after recording began, close and delete only
      // this session's audio. Do not write a row or trim/reopen its attachment.
      if let usableAudio {
        do { try FileManager.default.removeItem(at: usableAudio.url) }
        catch { FeatureDiagnostics.record(.data, .failed) }
      }
      return
    }
    if let result = usableAudio,
       (!HistoryCapturePolicy.canKeepAudio(duration: result.duration, writeFailed: result.writeFailed)
        || !FileManager.default.fileExists(atPath: result.url.path)) {
      if result.writeFailed {
        FeatureDiagnostics.record(.speech, .fallback)
        DictationBreadcrumb.record("history: incomplete audio file discarded; text delivery unaffected")
      }
      try? FileManager.default.removeItem(at: result.url)
      usableAudio = nil
    }

    guard let transcription = HistoryCapturePolicy.transcription(
      delivered: self.currentTranscription, raw: self.currentRawTranscription,
      hasUsableAudio: usableAudio != nil, preserveUntranscribedAudio: preserveUntranscribedAudio
    ) else {
      if let usableAudio { try? FileManager.default.removeItem(at: usableAudio.url) }
      return
    }

    var duration = usableAudio?.duration ?? 0
    var waveformSamples = usableAudio?.waveformSamples ?? []

    if let usableAudio, let bounds = self.currentWordBoundaries,
       let trimResult = AudioTrimmer.trimToSpeech(
         fileURL: usableAudio.url,
         firstWordStart: bounds.start,
         lastWordEnd: bounds.end,
       ) {
      duration = trimResult.duration
      waveformSamples = trimResult.waveformSamples
    }

    let record = HistoryRecord(
      id: UUID(),
      date: Date(),
      duration: duration,
      transcription: transcription,
      audioFileName: usableAudio == nil ? "" : fileName,
      waveformSamples: waveformSamples,
      originalASR: self.currentRawTranscription.isEmpty ? nil : self.currentRawTranscription,
      recognitionLanguages: self.recordingSpokenLanguages,
      outputLanguageCode: self.currentAcceptedTranslationCode
    )
    HistoryStore.shared.saveRecord(record)
    HistoryStore.shared.applyRetentionPolicy()
    self.historySaveGeneration += 1
  }
}
