import Foundation

extension SpeechRecognitionService {
  func startExperimentalLiveIfNeeded() {
    guard self.settings.experimentalLiveDictationEnabled,
          let token = self.settings.dictationSessionToken,
          !token.isEmpty, self.experimentalLiveTask == nil else { return }
    let isQwen = self.settings.selectedVariant.engine == .qwen3
    self.liveDictationStatus = "Waiting for audio and speech model"
    FeatureDiagnostics.record(.liveDictation, .started, operationID: token)
    let liveStartedAt = CFAbsoluteTimeGetCurrent()
    self.experimentalLiveTask = Task { @MainActor [weak self] in
      guard let self else { return }
      var readOffset = 0
      var revision = 0
      var combined = ""
      var reportedSlow = false
      var firstCompleted = false
      var firstReadyRecorded = false
      var modelReadyRecorded = false
      var firstWindow = self.settings.liveFirstWindowSamples
      while !Task.isCancelled && self.isRecording {
        if self.activeLoadState == .loaded && !modelReadyRecorded {
          modelReadyRecorded = true
          LiveDictationLatency.mark(.modelReady, token: token)
        }
        guard self.activeDictationToken == token else { break }
        if !firstCompleted && isQwen {
          firstWindow = LiveDictationChunkPolicy.readyWindow(
            requested: firstWindow, available: self.accumulator.sampleCount - readOffset
          )
        }
        let frameCount = LiveDictationChunkPolicy.samples(
          isQwen: isQwen, hasAttemptedFirst: firstCompleted,
          firstWindowSamples: firstWindow
        )
        guard self.activeLoadState == .loaded, self.speechWorkers == 0,
              self.llmCoordinator?.isProcessing != true else {
          _ = await self.speechWorkerGate.wait(until: ContinuousClock.now.advanced(by: .seconds(2)))
          continue
        }
        guard let samples = self.accumulator.chunk(from: readOffset, count: frameCount) else {
          await self.accumulator.waitForSamples(readOffset + frameCount)
          continue
        }
        let firstChunk = !firstCompleted
        if firstChunk && !firstReadyRecorded {
          firstReadyRecorded = true
          LiveDictationLatency.mark(.firstChunkReady, token: token)
          FeatureDiagnostics.record(.liveDictation, .firstChunkReady,
            durationMs: Int((CFAbsoluteTimeGetCurrent() - liveStartedAt) * 1_000),
            operationID: token)
        }
        self.liveDictationStatus = "Transcribing live segment"
        let started = CFAbsoluteTimeGetCurrent()
        let result = await self.transcribeSamples(samples)
        guard !Task.isCancelled, self.isRecording else { break }

        var published = false
        if case .text(let output) = result {
          let cleaned = CantoneseOutput.sourceForDictation(
            TextSanitizer.sanitize(output.text), preferredLanguages: self.recordingSpokenLanguages,
            target: self.settings.voiceOutputConfiguration.target
          ).previewText
          if !cleaned.isEmpty {
            if revision == 0 { LiveDictationLatency.mark(.firstDecoded, token: token) }
            let updated = ExperimentalSpeechSegments.append(cleaned, to: combined)
            let options = self.settings.voiceOutputConfiguration
            // Only confirmed original-language output uses per-language
            // punctuation during live delivery; translated raw speech remains
            // a source preview. Keep the cumulative unrendered segments.
            let rendered: String
            if options.target == .original, let overrides = options.punctuationLanguagesWithoutMarks {
              let source = CantoneseOutput.sourceForDictation(updated,
                preferredLanguages: self.recordingSpokenLanguages, target: .original)
              rendered = VoicePunctuationPolicy.render(updated, enabled: options.punctuationEnabled,
                overrides: overrides, language: VoicePunctuationPolicy.originalLanguage(
                  preferred: self.recordingSpokenLanguages, knownCantonese: source.knownCantonese == true,
                  hint: source.languageHint))
            } else {
              rendered = updated
            }
            if ExperimentalLiveTranscription.write(
              sessionToken: token, revision: revision + 1, text: rendered, stableSegmentPrefix: true
            ) {
              combined = updated
              revision += 1
              published = true
              self.liveDictationStatus = "Live update " + String(revision) + " delivered"
              if revision == 1 {
                LiveDictationLatency.mark(.firstPublished, token: token)
                FeatureDiagnostics.record(.liveDictation, .firstUpdate,
                  durationMs: Int((CFAbsoluteTimeGetCurrent() - liveStartedAt) * 1_000),
                  operationID: token)
              }
            } else {
              FeatureDiagnostics.record(.liveDictation, .failed, operationID: token)
            }
          }
        }
        if firstChunk && !published, isQwen,
           let next = LiveDictationChunkPolicy.retryFirstWindow(after: firstWindow) {
          firstWindow = next
          FeatureDiagnostics.record(.liveDictation, .noSpeech, operationID: token)
        } else {
          readOffset += samples.count
          firstCompleted = true
          if firstChunk && !published {
            switch result {
            case .text, .noSpeech: FeatureDiagnostics.record(.liveDictation, .noSpeech, operationID: token)
            case .failed: FeatureDiagnostics.record(.liveDictation, .failed, operationID: token)
            }
          }
        }
        let decodeSeconds = CFAbsoluteTimeGetCurrent() - started
        if decodeSeconds > 1.5 {
          if !reportedSlow {
            reportedSlow = true
            FeatureDiagnostics.record(.liveDictation, .slow, durationMs: Int(decodeSeconds * 1_000), operationID: token)
          }
          self.liveDictationStatus = "Live recognition behind recording: "
            + String(format: "%.1fs decode", decodeSeconds)
        }
        DiagnosticLog.write("experimental live: audio chunk decoded in "
          + String(format: "%.1f", decodeSeconds) + "s")
      }
    }
  }

  func awaitExperimentalLiveWorkerExit(_ task: Task<Void, Never>?) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(4))
    while self.speechWorkers > 0 {
      guard await self.speechWorkerGate.wait(until: deadline) else { return false }
    }
    await task?.value
    return !Task.isCancelled
  }

  @discardableResult
  func stopExperimentalLive() async -> Bool {
    let task = self.experimentalLiveTask
    if task != nil { FeatureDiagnostics.record(.liveDictation, .stopped) }
    self.experimentalLiveTask = nil
    task?.cancel()
    guard task != nil else {
      self.liveDictationStatus = "Stopped"
      return true
    }
    let started = ProcessInfo.processInfo.systemUptime
    let workerExited = await self.awaitExperimentalLiveWorkerExit(task)
    guard !Task.isCancelled else { return false }
    if workerExited {
      self.liveDictationStatus = "Stopped"
      FeatureDiagnostics.record(.liveDictation, .completed,
        durationMs: Int((ProcessInfo.processInfo.systemUptime - started) * 1_000),
        operationID: self.activeDictationToken)
      return true
    }
    self.liveDictationStatus = "Native ASR worker did not stop; audio retained"
    FeatureDiagnostics.record(.liveDictation, .slow, durationMs: 4_000)
    return false
  }
}
