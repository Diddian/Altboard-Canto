import SwiftUI

extension KeyboardState {
  var showsGlobeButton: Bool {
    self.needsInputModeSwitchKey && !self.showGlobeKey
  }

  var hasLiveSourcePreview: Bool {
    self.isRecording && self.liveSourcePreview?.isEmpty == false
  }

  var showsVoiceStatus: Bool {
    self.isStartingRecording || self.isRecording || self.isProcessing || self.dictationOutcome != nil
  }

  var showsVoiceOutputKey: Bool {
    self.showOutputLanguageButton && (self.isStartingRecording || self.isRecording || self.isProcessing)
  }

  var showsAIButton: Bool {
    self.showAIButton && (self.hasRecoverableLLMResult || self.hasUsableLLMModel)
  }

}

struct KeyboardChromeMetrics {

  @MainActor
  init(keyboardState: KeyboardState) {
    let side = KeyboardLayoutGeometry.auxiliaryKeyWidth(
      kind: keyboardState.effectiveTypingKind,
      showsOutputOrAI: keyboardState.showOutputLanguageButton || keyboardState.showsAIButton
    ).kbScaled
    let showsGlobe = keyboardState.effectiveTypingKind == .alphabetic
      || keyboardState.showsGlobeButton

    self.sideButtonWidth = side
    self.showsGlobe = showsGlobe
    self.trashWidth = side
    self.returnWidth = keyboardState.effectiveTypingKind == .alphabetic
      ? 102.kbScaled : side + Self.buttonSpacing + side
  }

  @MainActor
  static var buttonSpacing: CGFloat {
    6.kbScaled
  }

  @MainActor
  static var keyHeight: CGFloat {
    45.kbScaled
  }

  @MainActor
  static var keyCornerRadius: CGFloat {
    8.5.kbScaled
  }

  let sideButtonWidth: CGFloat
  let trashWidth: CGFloat
  let returnWidth: CGFloat
  let showsGlobe: Bool

  @MainActor
  func spaceBarWidth(totalWidth: CGFloat) -> CGFloat {
    max(
      44.kbScaled,
      totalWidth - (self.showsGlobe ? self.sideButtonWidth : 0)
        - self.trashWidth - self.returnWidth
        - (self.showsGlobe ? 3 : 2) * Self.buttonSpacing - 8.kbScaled
    )
  }
}

struct LiveDictationNoticeView: View {
  @ObservedObject var keyboardState: KeyboardState
  @AppStorage(SharedKey.experimentalLiveDictationEnabled,
              store: AppGroup.sharedDefaults ?? .standard)
  private var liveEnabled = SharedSettings().experimentalLiveDictationEnabled
  private var listening: String {
    let code = AppLanguageConfig.resolveLanguage(from: Locale.preferredLanguages)
    return LiveDictationNotice.label(interfaceCode: code)
  }

  var body: some View {
    if self.liveEnabled && self.keyboardState.hasLiveSourcePreview {
      KeyboardStatusStrip(keyboardState: self.keyboardState)
        .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
    } else if self.liveEnabled {
      AnimatedDictationNoticeLine(text: self.listening, size: 12.kbScaled)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: self.listening))
    }
  }
}

private struct AnimatedDictationNoticeLine: View {
  let text: String
  let size: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var bouncing = false

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(self.text.enumerated()), id: \.offset) { index, character in
        Text(String(character))
          .font(.system(size: self.size, weight: .medium))
          .offset(y: self.bouncing && !self.reduceMotion ? -2.kbScaled : 0)
          .animation(
            self.reduceMotion ? nil :
              .easeInOut(duration: 0.55).repeatForever(autoreverses: true)
                .delay(Double(index) * 0.045),
            value: self.bouncing
          )
      }
    }
    .frame(maxWidth: .infinity)
    .onAppear { self.bouncing = true }
    .onDisappear { self.bouncing = false }
  }
}

#if !APPSTORE
/// The existing field diagnostic setting stays independent. Recording is a
/// distinct opt-in and its always visible stop has the same toolbar position.
struct KeyboardFieldCaptureButton: View {
  let proxy: KeyboardProxy
  @ObservedObject var keyboardState: KeyboardState

  private var status: FieldCaptureSession.Status { self.keyboardState.fieldCaptureStatus }
  private var label: String {
    switch self.status {
    case .idle: "Start field diagnostics recording"
    case .recording: "Stop field diagnostics recording"
    case .saved: "Open saved diagnostics and export JSON"
    case .failed: "Diagnostics could not save. Try recording again"
    case .unavailable: "Diagnostics unavailable for this field"
    }
  }
  private var icon: String {
    switch self.status {
    case .idle: "ladybug"
    case .recording: "stop.circle.fill"
    case .saved: "checkmark.circle"
    case .failed, .unavailable: "exclamationmark.circle"
    }
  }
  var body: some View {
    Button(action: self.proxy.toggleFieldCapture) {
      Image(systemName: self.icon)
        .font(.system(size: 17.kbScaled, weight: .medium))
        .foregroundStyle(self.status == .recording ? Color.red : Color.primary)
        .frame(width: 44, height: KeyboardChromeMetrics.keyHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(self.label)
    .accessibilityHint("Local metadata only. Export in AltCanto Board Diagnostics.")
    .onDisappear {
      if self.status == .recording { self.proxy.endFieldCapture() }
    }
  }
}
#endif

struct KeyboardAutoFillBar: View {
  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    HStack(spacing: 4.kbScaled) {
      if self.keyboardState.showGlobeKey || self.keyboardState.needsInputModeSwitchKey {
        NativeInputModeSwitchKey(
          configure: self.keyboardState.configureInputModeListButton,
          iconName: "globe"
        )
        .frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)
        .accessibilityLabel("Switch keyboard for AutoFill")
      }
      Spacer(minLength: 0)
      Image(systemName: "lock.fill")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityLabel("AutoFill")
        .padding(.trailing, 8.kbScaled)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }
}

struct SavedDictationRecoveryButton: View {
  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    Button {
      guard self.keyboardState.canReviewRecoverableDictation() else { return }
      self.keyboardState.showsRecoverableDictationReview = true
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "text.badge.plus")
        VStack(alignment: .leading, spacing: 1) {
          Text("Review saved dictation").font(.caption2.weight(.semibold))
          Text("Tap to read").font(.caption2).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, minHeight: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Review saved dictation")
    .accessibilityHint("Inspect the current field first to avoid repeating live text.")
  }
}

struct KeyboardStatusStrip: View {
  @ObservedObject var keyboardState: KeyboardState
  var compact = false

  var body: some View {
    Group {
      if self.keyboardState.isProcessing {
        VoiceProcessingStatusView(
          progress: self.keyboardState.voiceProcessingProgress,
          sourcePreview: self.keyboardState.liveSourcePreview,
          compact: self.compact
        )
      } else if self.keyboardState.isRecording,
                let source = self.keyboardState.liveSourcePreview, !source.isEmpty {
        ScrollView(.vertical) {
          Text(verbatim: source)
            .font(.caption2)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Live original transcription: \(source)")
        }
      } else if self.keyboardState.isRecording {
        Text(verbatim: LiveDictationNotice.label(
          interfaceCode: AppLanguageConfig.resolveLanguage(from: Locale.preferredLanguages)
        ))
          .font(.caption2)
          .foregroundStyle(.secondary)
      } else if self.keyboardState.isStartingRecording && !self.keyboardState.isRecording {
        Text(self.compact ? "Activating…" : "Activating microphone…")
          .font(.caption2.weight(.medium))
          .foregroundStyle(.secondary)
      } else if let outcome = self.keyboardState.dictationOutcome {
        DictationOutcomeLabel(outcome: outcome) {
          self.keyboardState.dictationOutcome = nil
        }
      } else if self.keyboardState.recoverableDictationPreview != nil {
        SavedDictationRecoveryButton(keyboardState: self.keyboardState)
      } else if self.keyboardState.isDictationLocked {
        Text("Dictation locked").font(.caption2).foregroundStyle(.secondary)
      } else if self.keyboardState.hasUsableModel && self.keyboardState.isMicrophoneAuthorized {
        Text(self.keyboardState.isSessionActive ? "Voice ready" : "Tap mic to start voice",
             tableName: "VoiceSession")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .multilineTextAlignment(.center)
    .minimumScaleFactor(0.75)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    .animation(.easeOut(duration: 0.18), value: self.keyboardState.isProcessing)
  }
}

private struct VoiceProcessingStatusView: View {
  let progress: VoiceProcessingProgress?
  let sourcePreview: String?
  var compact = false

  var body: some View {
    VStack(alignment: .center, spacing: 2) {
      HStack(spacing: 5) {
        ProgressView().controlSize(.mini)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          let elapsed = max(0, Int(context.date.timeIntervalSinceReferenceDate
            - (self.progress?.startedAt ?? context.date.timeIntervalSinceReferenceDate)))
          Text("\(self.stageTitle) · \(elapsed)s")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      let original = self.progress?.rawPreview ?? self.sourcePreview
      let draft = self.progress?.draft
      if original?.isEmpty == false || draft?.isEmpty == false || self.progress?.previewLimited == true {
        ScrollView(.vertical) {
          VStack(alignment: .leading, spacing: 4) {
            if let draft, !draft.isEmpty {
              Text(verbatim: draft).foregroundStyle(Color.accentColor)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let original, !original.isEmpty, original != draft {
              if draft?.isEmpty == false { Text("Original transcription", tableName: "DictationRecovery").foregroundStyle(.secondary) }
              Text(verbatim: original).foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            }
            if self.progress?.previewLimited == true {
              Text("Preview limit reached", tableName: "DictationRecovery").foregroundStyle(.secondary)
            }
          }.font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 52.kbScaled)
      }
    }
    .frame(maxWidth: .infinity, alignment: .center)
    .accessibilityElement(children: .combine)
  }

  private var stageTitle: String {
    guard let progress else { return "Processing" }
    switch progress.stage {
    case .stoppingAudio: return "Preparing audio"
    case .loadingRecognizer: return "Loading model"
    case .transcribing: return "Transcribing"
    case .translating:
      let settings = SharedSettings()
      let code = settings.voiceOutputTarget.abbreviatedLabel(customLanguage: settings.voiceCustomLanguage)
      return "Translating → " + code
    case .editing: return "Cleaning up"
    case .finalizing: return "Finalizing"
    }
  }
}

struct KeyboardBottomRow: View {

  let proxy: KeyboardProxy
  let metrics: KeyboardChromeMetrics

  @ObservedObject var keyboardState: KeyboardState
  var alphabeticModeLabel: String? = nil
  var onAlphabeticModeSwitch: (() -> Void)? = nil
  var onEmojiAction: (() -> Void)? = nil
  var showsAlphabetIndicator = true
  var onSpaceAction: (() -> Void)? = nil
  var onShortcutAction: ((String) -> Void)? = nil
  var onReturnAction: (() -> Void)? = nil
  var onTextEdited: (() -> Void)? = nil
  var onCursorTrackingBegan: (() -> Void)? = nil
  var onCursorTrackingEnded: (() -> Void)? = nil
  var fieldDiagnosticLines: [String]? = nil
  #if !APPSTORE
  @AppStorage(SharedKey.keyboardFieldDiagnostics, store: AppGroup.sharedDefaults)
  private var fieldDiagnosticsEnabled = false
  #endif

  // If a host routes to a fallback keyboard instead of alphabetic layout,
  // the developer can still observe the route rather than a blank spacebar.
  private var visibleFieldDiagnostics: [String]? {
    #if !APPSTORE
    guard self.fieldDiagnosticsEnabled else { return nil }
    let context = self.proxy.fieldDiagnosticContext()
    if let hidden = context.hiddenLines { return hidden }
    guard let traits = self.keyboardState.hostInputTraits.fieldDiagnosticTraits,
          case let .available(before, after, selection) = context else {
      return KeyboardFieldDiagnosticContext.restrictedCached.hiddenLines
    }
    if let fieldDiagnosticLines { return fieldDiagnosticLines }
    let kind = self.keyboardState.effectiveTypingKind.rawValue
    return [traits, kind,
            "\(before ? 1 : 0) · \(after ? 1 : 0) · \(selection ? 1 : 0)"]
    #else
    return nil
    #endif
  }

  var body: some View {
    GeometryReader { geometry in
      let traits = self.keyboardState.hostInputTraits
      let requested = self.keyboardState.effectiveTypingKind == .standard
        ? [] : traits.bottomShortcuts
      let shortcuts = self.visibleShortcuts(requested, totalWidth: geometry.size.width)
      let returnWidth = shortcuts.isEmpty ? self.metrics.returnWidth : 78.kbScaled
      HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      if let action = self.onAlphabeticModeSwitch {
        KeyButton(
          content: .symbol(self.alphabeticModeLabel ?? "?123", fontSize: 16),
          fixedWidth: self.metrics.trashWidth
        ) {
          action()
        }
      }
      if let openEmoji = self.onEmojiAction {
        KeyButton(
          content: .nativeEmojiGlyph,
          fixedWidth: self.metrics.sideButtonWidth
        ) {
          openEmoji()
        }
        .accessibilityLabel("Emoji")
        .accessibilityHint("Open the Emoji keyboard")
      } else if self.keyboardState.showsGlobeButton && !traits.showsAutoFillBar {
        NativeInputModeSwitchKey(
          configure: self.keyboardState.configureInputModeListButton,
          iconName: "globe"
        )
        .frame(width: self.metrics.sideButtonWidth,
               height: KeyboardChromeMetrics.keyHeight)
      }

      if self.onAlphabeticModeSwitch == nil {
        KeyButton(
          content: .systemImage("trash"),
          fixedWidth: self.metrics.trashWidth,
          fillOnPress: true,
          firesHaptic: true
        ) {
          self.proxy.deleteAll()
        }
      }

      SpaceBarKey(
        useCustomSpaceBar: self.keyboardState.useCustomSpaceBar,
        showsAlphabetIndicator: self.onAlphabeticModeSwitch != nil && self.showsAlphabetIndicator,
        onSpace: {
          if let action = self.onSpaceAction { action() } else { self.proxy.insertSpace() }
          self.onTextEdited?()
        },
        onCursorMove: { self.proxy.adjustTextPosition($0) },
        onVerticalCursorMove: { self.proxy.moveCursorVertically($0) },
        onTrackingBegan: self.onCursorTrackingBegan,
        onTrackingEnded: {
          self.proxy.resetCursorVerticalState()
          self.onCursorTrackingEnded?()
        },
        fieldDiagnosticLines: self.visibleFieldDiagnostics
      )

      ForEach(Array(shortcuts.enumerated()), id: \.offset) { index, shortcut in
        SymbolHoldKey(
          symbol: shortcut,
          fixedWidth: (shortcut == ".com" ? 45 : 44).kbScaled,
          column: index,
          columnCount: shortcuts.count
        ) { selected in
          if let action = self.onShortcutAction {
            action(selected)
          } else {
            self.proxy.insertText(selected)
          }
          self.onTextEdited?()
        }
      }

      KeyboardReturnKey(
        appearance: traits.returnAppearance,
        enabled: traits.returnEnabled,
        width: returnWidth
      ) {
        if let action = self.onReturnAction { action() } else { self.proxy.insertText("\n") }
        self.onTextEdited?()
      }
    }
    .padding(.horizontal, (self.keyboardState.effectiveTypingKind == .alphabetic ? 6.67 : 4).kbScaled)
    .padding(.bottom, 4.kbScaled)
    .opacity(self.keyboardState.auxiliaryControlsHidden ? 0 : 1)
    .allowsHitTesting(!self.keyboardState.auxiliaryControlsHidden)
    .animation(.easeOut(duration: 0.22), value: self.keyboardState.auxiliaryControlsHidden)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight + 4.kbScaled)
  }

  private func visibleShortcuts(_ requested: [String], totalWidth: CGFloat) -> [String] {
    let padding = (self.keyboardState.effectiveTypingKind == .alphabetic ? 6.67 : 4).kbScaled
    let gap = KeyboardChromeMetrics.buttonSpacing
    let leading = self.metrics.trashWidth
      + (self.metrics.showsGlobe ? self.metrics.sideButtonWidth : 0)
    for count in stride(from: requested.count, through: 0, by: -1) {
      let selected: [String]
      if count == 2 && requested.count == 3 && requested.last == ".com" {
        selected = [requested[0], requested[2]]
      } else {
        selected = Array(requested.prefix(count))
      }
      let shortcutWidths = selected.reduce(CGFloat(0)) { total, key in
        total + (key == ".com" ? 45 : 44).kbScaled
      }
      let returnWidth = count > 0 ? 78.kbScaled : self.metrics.returnWidth
      let gapCount = CGFloat((self.metrics.showsGlobe ? 3 : 2) + selected.count)
      let required = 2 * padding + leading + shortcutWidths + returnWidth
        + gapCount * gap + 75.kbScaled
      if required <= totalWidth { return selected }
    }
    return []
  }
}

@MainActor
enum KeyboardActions {

  static func tapLLM(state: KeyboardState, proxy: KeyboardProxy) {
    guard state.showAIButton else { return }
    state.hasRecoverableLLMResult = LLMBridge.recoverableResult() != nil
    guard !state.isDictationLocked || state.hasRecoverableLLMResult else {
      self.openUnlock(proxy: proxy)
      return
    }
    withAnimation { state.showLLMActions.toggle() }
  }

  static func longPressLLM(state: KeyboardState, proxy: KeyboardProxy) {
    guard state.showAIButton else { return }
    state.hasRecoverableLLMResult = LLMBridge.recoverableResult() != nil
    if state.hasRecoverableLLMResult {
      state.showLLMActions = true
      return
    }
    guard !state.isDictationLocked else {
      self.openUnlock(proxy: proxy)
      return
    }
    let resolved = state.longPressLLMAction.resolve(
      defaultAction: .rewrite,
      customPrompts: state.llmCustomPrompts,
      disabledActions: state.disabledLLMActions,
    )
    if let resolved {
      proxy.requestLLMProcessing(resolved.action, resolved.customPromptId)
    } else {
      state.showLLMActions = true
    }
  }

  private static func openUnlock(proxy: KeyboardProxy) {
    guard let url = DeepLink.unlockURL else { return }
    proxy.openURL(url)
  }
}

