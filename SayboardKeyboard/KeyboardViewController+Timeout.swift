
import UIKit

extension KeyboardViewController {

  static let processingCheckInterval: TimeInterval = 5
  static let processingHardTimeout: TimeInterval = 180

  func resumeProcessingTimeoutIfNeeded() {
    guard self.viewIfLoaded?.window != nil, !self.keyboardState.isRecording,
          self.keyboardState.isProcessing || self.keyboardState.isLLMProcessing else { return }
    let settings = SharedSettings()
    settings.synchronize()
    if let progress = self.keyboardState.voiceProcessingProgress,
       progress.isCurrent(for: settings.dictationSessionToken,
         cancelled: settings.dictationCancellationRequested) {
      self.processingStartTime = Date(timeIntervalSinceReferenceDate: progress.startedAt)
    } else if self.processingStartTime == nil {
      self.processingStartTime = Date()
    }
    guard self.processingTimeoutTimer?.isValid != true else { return }
    self.startProcessingTimeout()
  }

  func pauseProcessingTimeout() {
    self.processingTimeoutTimer?.invalidate()
    self.processingTimeoutTimer = nil
    self.processingTimeoutGeneration = UUID()
  }

  func cancelProcessingTimeout() {
    self.pauseProcessingTimeout()
    self.processingStartTime = nil
    self.receivedPingDuringProcessing = false
  }

  func startProcessingTimeout() {
    if self.processingStartTime == nil {
      self.processingStartTime = Date()
    }
    guard self.viewIfLoaded?.window != nil else { return }
    self.receivedPingDuringProcessing = false
    self.pingMainAppForSessionStatus()

    self.processingTimeoutTimer?.invalidate()
    let generation = UUID()
    self.processingTimeoutGeneration = generation
    self.processingTimeoutTimer = Timer.scheduledTimer(
      withTimeInterval: Self.processingCheckInterval,
      repeats: false,
    ) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self, self.processingTimeoutGeneration == generation else { return }
        self.processingTimeoutTimer = nil
        guard self.keyboardState.isProcessing || self.keyboardState.isLLMProcessing else { return }
        guard self.viewIfLoaded?.window != nil else { return }

        if self.keyboardState.isProcessing, self.insertTranscribedText() {
          self.finalizeProcessingPipeline()
        }
        if self.keyboardState.isLLMProcessing {
          self.checkForPendingLLMResult()
        }
        guard self.keyboardState.isProcessing || self.keyboardState.isLLMProcessing else {
          self.cancelProcessingTimeout()
          return
        }

        let elapsed = self.processingStartTime.map {
          Date().timeIntervalSince($0)
        } ?? 0

        let settings = SharedSettings()
        settings.synchronize()
        if self.keyboardState.isProcessing, elapsed >= 15,
           let token = self.stoppedBeforeCaptureToken, token == self.dictationRequestToken,
           DictationRequestPolicy.isCurrent(started: token, current: settings.dictationSessionToken,
             cancelled: settings.dictationCancellationRequested),
           !settings.isRecording, !settings.isModelLoading, !self.receivedPingDuringProcessing,
           !DictationRequestPolicy.hasRecentAudioHeartbeat(settings.mainAppHeartbeat,
             now: CFAbsoluteTimeGetCurrent()),
           TranscriptionBridge.readVoiceProgress()?.isCurrent(for: token, cancelled: false) != true {
          self.stoppedBeforeCaptureToken = nil
          FeatureDiagnostics.record(.speech, .failed,
            failureReason: .audioCaptureUnconfirmed, operationID: token)
          self.cancelDictationViaDarwin()
          self.keyboardState.dictationOutcome = .activationFailed
          self.finalizeProcessingPipeline()
          return
        }
        if self.receivedPingDuringProcessing || settings.dictationSessionToken != nil
            || self.keyboardState.isLLMProcessing {
          if elapsed < Self.processingHardTimeout {
            self.startProcessingTimeout()
          } else {
            FeatureDiagnostics.record(.speechFinalization, .failed,
              operationID: self.dictationRequestToken)
            if self.keyboardState.isProcessing {
              self.cancelDictationViaDarwin()
            }
            self.abandonPendingLLMRequest()
            self.resetProcessingState()
          }
        } else {
          self.resetProcessingState()
        }
      }
    }
  }

  func resetProcessingState() {
    self.cancelProcessingTimeout()
    self.keyboardState.stopLevelPolling()
    self.keyboardState.isProcessing = false
    self.keyboardState.voiceProcessingProgress = nil
    self.keyboardState.isRecording = false
    self.keyboardState.isStartingRecording = false
    self.keyboardState.isSessionActive = false
    self.keyboardState.isLLMProcessing = false
    if !self.isPerformingHistoryNavigation {
      self.keyboardState.clearLLMHistory()
    }
    self.pingMainAppForSessionStatus()
  }
}

