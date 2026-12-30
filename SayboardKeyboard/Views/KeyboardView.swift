import SwiftUI
import UIKit

extension UIColor {
  static let keyBackground = KeyboardPalette.keyFill

  static let keyPressedBackground = KeyboardPalette.pressedFill
}

extension View {
  func keyPressTransition(isPressed: Bool) -> some View {
    self.transaction(value: isPressed) { transaction in
      transaction.animation = isPressed ? nil : .easeOut(duration: 0.02)
    }
  }
}

enum KeyShape {
  case pill
  case rounded
}

extension View {
  @MainActor
  func keyBackground(shape: KeyShape, fill: Color, isPressed: Bool) -> some View {
    self.background {
      Group {
        switch shape {
        case .pill:
          Capsule(style: .continuous).fill(fill)
        case .rounded:
          RoundedRectangle(cornerRadius: KeyboardChromeMetrics.keyCornerRadius, style: .continuous).fill(fill)
        }
      }
      .keyPressTransition(isPressed: isPressed)
    }
  }
}

enum ExplicitTypingSuggestionKind { case emoji, phrase, cantonesePhrase, cantoneseComposition }

struct KeyboardProxy {
  let insertText: (String) -> Void
  let documentContextBeforeInput: () -> String?
  var allowsLiveSuggestionContext: (Bool) -> Bool = { _ in false }
  var shouldUseAutomaticShift: () -> Bool = { false }
  let insertSpace: () -> Void
  let deleteBackward: () -> Void
  let deleteWordBackward: () -> Void
  let deleteAll: () -> Void
  let advanceToNextInputMode: () -> Void
  let openURL: (URL) -> Void
  let startDictation: () -> Void
  let stopDictation: () -> Void
  let cancelDictation: () -> Void
  let resolveHost: () -> Void
  let requestLLMProcessing: (LLMAction, UUID?) -> Void
  let requestLLMClipboard: () -> Void
  var dismissPendingClipboardPrompt: () -> Void = {}
  var allowsClipboardPresentation: () -> Bool = { false }
  let copyRecoverableLLMResult: () -> Void
  let adjustTextPosition: (Int) -> Void
  let moveCursorVertically: (Int) -> Void
  let resetCursorVerticalState: () -> Void
  let undoLLM: () -> Void
  let redoLLM: () -> Void
  let setActionBarVisible: (Bool) -> Void
  var replaceTrailingLatinWord: (String, String, String) -> Bool = { _, _, _ in false }
  var replaceExplicitSuggestion: (String, String, ChineseShapeBoundaryPolicy.Caret, ExplicitTypingSuggestionKind) -> Bool = { _, _, _, _ in false }
  var explicitLatinAnchor: (String) -> LatinWordSuggestionPolicy.ExplicitAnchor? = { _ in nil }
  var replaceExplicitLatinWord: (String, String, LatinWordSuggestionPolicy.ExplicitAnchor) -> Bool = { _, _, _ in false }
  var insertLocalLatinCharacter: ((String) -> Void)? = nil
  var localLatinPrefix: () -> LocalLatinPrefix? = { nil }
  var commitLocalLatinSuffix: (String, LocalLatinPrefix) -> Bool = { _, _ in false }
  var clearLocalLatinPrefix: () -> Void = {}
  var hongKongShorthand: (HongKongShorthand.Request, HongKongShorthand.Intent) -> Bool = { _, _ in false }
  var canDeleteBackward: () -> Bool = { true }
  var shapeLiteralCaret: () -> ChineseShapeBoundaryPolicy.Caret? = { nil }
  #if !APPSTORE
  var toggleFieldCapture: () -> Void = {}
  var endFieldCapture: () -> Void = {}
  var recordFieldCapture: (FieldCaptureSession.Event, Int?, Int?, Int?) -> Void = { _, _, _, _ in }
  var fieldDiagnosticContext: () -> KeyboardFieldDiagnosticContext = { .unavailable }
  #endif
}

enum SetupBlocker {
  case sharedContainerUnavailable
  case fullAccessMissing
  case micDenied
  case noModel
  case modelRemovedByUpdate

  var icon: String {
    switch self {
    case .sharedContainerUnavailable: "externaldrive.badge.exclamationmark"
    case .fullAccessMissing: "lock.open"
    case .micDenied: "mic.slash"
    case .noModel, .modelRemovedByUpdate: "arrow.down.circle"
    }
  }

  var message: LocalizedStringKey {
    switch self {
    case .sharedContainerUnavailable: "Shared keyboard storage is unavailable. Open AltCanto Board Setup diagnostics to check signing"
    case .fullAccessMissing: "Full Access is disabled. Open the AltCanto Board app for setup instructions"
    case .micDenied: "Microphone is disabled. Allow AltCanto Board microphone access to recognize your speech"
    case .noModel: "No speech model yet. Download a speech model to start using voice input"
    case .modelRemovedByUpdate: "Parakeet v3 was updated. Open AltCanto Board to download it again"
    }
  }

  var buttonTitle: LocalizedStringKey {
    switch self {
    case .sharedContainerUnavailable: "Open AltCanto Board"
    case .fullAccessMissing: "Open Settings"
    case .micDenied: "Open Settings"
    case .noModel, .modelRemovedByUpdate: "Open Models"
    }
  }

  var linkURL: URL? {
    switch self {
    case .sharedContainerUnavailable: DeepLink.settingsURL
    case .fullAccessMissing: nil
    case .micDenied: DeepLink.setupMicURL
    case .noModel, .modelRemovedByUpdate: DeepLink.modelsURL
    }
  }
}

struct RectKeyStyle: ButtonStyle {
  var fixedWidth: CGFloat?
  var shape = KeyShape.rounded
  var pressEffect = true
  var fillOnPress = false
  var pressedBinding: Binding<Bool>?
  var visualOverride = false

  func makeBody(configuration: Configuration) -> some View {
    let showPressed = (configuration.isPressed || self.visualOverride) && self.pressEffect
    let fill = Color(showPressed ? .keyPressedBackground : .keyBackground)
    return configuration.label
      .symbolVariant(self.fillOnPress && configuration.isPressed ? .fill : .none)
      .contentTransition(.identity)
      .transaction(value: configuration.isPressed) { $0.animation = nil }
      .foregroundStyle(.primary)
      .frame(maxWidth: self.fixedWidth ?? .infinity)
      .frame(width: self.fixedWidth, height: KeyboardChromeMetrics.keyHeight)
      .keyBackground(shape: self.shape, fill: fill, isPressed: showPressed)
      .onChange(of: configuration.isPressed) { _, new in
        self.pressedBinding?.wrappedValue = new
      }
  }
}

struct KeyboardView: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState
  @StateObject private var sensoryPulse = KeyboardSensoryPulse.shared

  // Both clipboard prompts and output previews share the fixed keyboard
  // container; showing or closing them never changes the host height or
  // recreates the active typing layout.
  private var visibleLLMError: LLMError? {
    guard let error = self.keyboardState.llmError,
          !self.keyboardState.requiresBasicTypingFallback,
          !self.keyboardState.hostInputTraits.supportsSystemAutoFill,
          self.keyboardState.showAIButton,
          self.proxy.allowsClipboardPresentation() else { return nil }
    return error
  }

  private func visibleOutputPreview(overlaidError: LLMError?) -> KeyboardOutputPreview? {
    guard let preview = self.keyboardState.outputPreview,
          overlaidError == nil,
          !self.keyboardState.requiresBasicTypingFallback,
          !self.keyboardState.hostInputTraits.supportsSystemAutoFill,
          !self.keyboardState.isStartingRecording,
          !self.keyboardState.isRecording,
          !self.keyboardState.isProcessing,
          self.proxy.allowsClipboardPresentation() else { return nil }
    return preview
  }

  var body: some View {
    // Capture at most one live field classification per visible overlay and
    // do not inspect host traits for these surfaces during ordinary typing.
    let visibleError = self.visibleLLMError
    let visiblePreview = self.visibleOutputPreview(overlaidError: visibleError)
    let recovery = visibleError == nil && self.keyboardState.showsRecoverableDictationReview
      && self.keyboardState.recoverableDictationPreview != nil
      && !self.keyboardState.showsVoiceStatus
      && self.keyboardState.canReviewRecoverableDictation()
    Group {
      switch self.keyboardState.effectiveTypingKind {
      case .standard:
        StandardKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
      case .extended:
        ExtendedKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
      case .alphabetic:
        AlphabeticKeyboardLayout(proxy: self.proxy, keyboardState: self.keyboardState)
      }
    }
    .padding(.top, self.keyboardState.effectiveTypingKind == .extended ? 3.kbScaled : 0)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .allowsHitTesting(visibleError == nil && !recovery)
    .accessibilityHidden(visibleError != nil || recovery)
    .overlay {
      if let error = visibleError {
        LLMErrorPrompt(
          error: error,
          onDismiss: {
            self.proxy.dismissPendingClipboardPrompt()
            self.keyboardState.llmError = nil
          },
          onUseClipboard: { self.proxy.requestLLMClipboard() }
        )
        .onAppear {
          FeatureDiagnostics.record(.keyboardRender, .llmPromptMounted)
        }
      }
    }
    .overlay {
      if recovery, let transcript = self.keyboardState.recoverableDictationPreview {
        VStack(alignment: .leading, spacing: 6.kbScaled) {
          HStack {
            Text("Saved dictation").font(.caption.weight(.semibold))
            Spacer()
            Button {
              self.keyboardState.showsRecoverableDictationReview = false
            } label: {
              Image(systemName: "xmark")
                .frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("Close saved dictation review")
          }
          if self.keyboardState.recoverableDictationInsertionUncertain {
            Text("Previous insertion could not be verified. Check the field before pasting.", tableName: "DictationRecovery")
              .font(.caption2).foregroundStyle(.secondary)
          } else if self.keyboardState.recoverableDictationMayContainLiveText {
            Text("Live text may already be in the field. Remove that draft before inserting the saved result.", tableName: "DictationRecovery")
              .font(.caption2).foregroundStyle(.secondary)
          }
          ScrollView(.vertical) {
            Text(verbatim: transcript).font(.body)
              .frame(maxWidth: .infinity, alignment: .leading)
              .fixedSize(horizontal: false, vertical: true)
          }
          Button {
            if self.keyboardState.recoverableDictationInsertionUncertain {
              self.keyboardState.copyRecoverableDictation?()
            } else {
              self.keyboardState.insertRecoverableDictation?()
            }
          } label: {
            Group {
              if self.keyboardState.recoverableDictationInsertionUncertain {
                Text("Copy saved text", tableName: "DictationRecovery")
              } else {
                Text("Insert saved dictation", tableName: "DictationRecovery")
              }
            }.font(.caption.weight(.semibold))
              .frame(maxWidth: .infinity, minHeight: 44)
          }
          .buttonStyle(.borderedProminent)
          if !self.keyboardState.recoverableDictationInsertionUncertain {
            Button { self.keyboardState.copyRecoverableDictation?() } label: {
              Text("Copy saved text", tableName: "DictationRecovery")
            }.font(.caption.weight(.medium))
              .frame(minHeight: 44)
          }
        }
        .padding(10.kbScaled)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: KeyboardPalette.backdrop))
      }
    }
    .overlay(alignment: .top) {
      if let preview = visiblePreview, !recovery {
        KeyboardOutputNotice(preview: preview) {
          self.keyboardState.dismissFinalOutputPreview()
        }
        .padding(.horizontal, 6.kbScaled)
        .padding(.top, 3.kbScaled)
      }
    }
    .transaction { $0.animation = nil }
    .onChange(of: self.keyboardState.documentEpoch) { _, _ in
      // A prompt/preview belongs to its original field. Only transient UI and
      // the unstarted clipboard choice are dismissed; in-flight work is untouched.
      self.proxy.dismissPendingClipboardPrompt()
      self.keyboardState.llmError = nil
      self.keyboardState.dismissFinalOutputPreview()
      self.keyboardState.showsRecoverableDictationReview = false
    }
    .onChange(of: self.keyboardState.hostInputTraits.supportsSystemAutoFill) { _, restricted in
      guard restricted else { return }
      self.keyboardState.showsRecoverableDictationReview = false
      self.proxy.dismissPendingClipboardPrompt()
      self.keyboardState.llmError = nil
      self.keyboardState.dismissFinalOutputPreview()
    }
    .onChange(of: self.keyboardState.showLLMActions) { _, visible in
      self.proxy.setActionBarVisible(visible)
    }
    .onChange(of: self.keyboardState.isRecording) { _, recording in
      if recording { self.keyboardState.showLLMActions = false }
    }
    .onChange(of: self.keyboardState.isLLMProcessing) { _, processing in
      if processing { self.keyboardState.showLLMActions = false }
    }
    .onAppear {
      self.keyboardState.openURLAction = { [openURL] url in openURL(url) }
      KeyboardHaptics.setSensoryViewReady(true, owner: self.keyboardState)
    }
    .onDisappear {
      KeyboardHaptics.setSensoryViewReady(false, owner: self.keyboardState)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.keyboardHapticsEnabled, self.keyboardState.keyboardHapticsEnabled)
    .background {
      UnevenRoundedRectangle(
        topLeadingRadius: KeyboardLayoutGeometry.topCornerRadius.kbScaled,
        topTrailingRadius: KeyboardLayoutGeometry.topCornerRadius.kbScaled,
        style: .continuous
      )
      .fill(Color(uiColor: KeyboardPalette.backdrop))
      .ignoresSafeArea(edges: .bottom)
    }
    .sensoryFeedback(trigger: self.sensoryPulse.count) { _, _ in
      self.keyboardState.keyboardHapticsEnabled ? .selection : nil
    }
  }

  @Environment(\.openURL) private var openURL

  private var activeBlocker: SetupBlocker? {
    if AppGroup.containerURL == nil {
      .sharedContainerUnavailable
    } else if !self.keyboardState.hasFullAccess {
      .fullAccessMissing
    } else if !self.keyboardState.isMicrophoneAuthorized {
      .micDenied
    } else if !self.keyboardState.hasUsableModel {
      self.keyboardState.parakeetV3NeedsRedownload ? .modelRemovedByUpdate : .noModel
    } else {
      nil
    }
  }
}



