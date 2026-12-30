import UIKit

extension KeyboardViewController {
  static var experimentalLiveObserver: DarwinNotificationObserver?

  func setupExperimentalLiveObserver() {
    Self.experimentalLiveObserver?.stopObserving()
    Self.experimentalLiveObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.experimentalLiveTranscriptUpdated
    ) {
      DispatchQueue.main.async {
        Self.activeInstance?.applyExperimentalLiveUpdate()
      }
    }
  }

  func applyExperimentalLiveUpdate() {
    let settings = SharedSettings()
    settings.synchronize()
    guard self.keyboardState.canReviewRecoverableDictation() else {
      self.keyboardState.liveSourcePreview = nil
      return
    }
    guard self.dictationStartupVisible, self.viewIfLoaded?.window != nil,
          settings.experimentalLiveDictationEnabled, settings.isRecording,
          !settings.dictationCancellationRequested,
          let update = ExperimentalLiveTranscription.read(),
          update.sessionToken == self.dictationRequestToken,
          update.sessionToken == settings.dictationSessionToken,
          update.sessionToken != TranscriptionBridge.cancellationToken(),
          update.revision > 0,
          (update.revision > self.liveTranscriptionRevision
            || (update.revision == self.liveTranscriptionRevision
              && self.keyboardState.liveSourcePreview == nil)),
          !update.text.isEmpty else { return }
    let firstUpdate = self.liveTranscriptionRevision == 0
    let restoring = update.revision == self.liveTranscriptionRevision
    self.liveTranscriptionRevision = update.revision
    self.keyboardState.liveSourcePreview = update.text
    if !restoring, update.stableSegmentPrefix == true,
       update.updatedAt.isFinite,
       (-5...30).contains(Date().timeIntervalSince1970 - update.updatedAt) {
      self.appendVerifiedLiveSegment(update.text, token: update.sessionToken)
    }
    if firstUpdate || restoring {
      FeatureDiagnostics.record(.bridge, firstUpdate ? .firstUpdate : .resumed,
        operationID: update.sessionToken)
    }
  }
}
