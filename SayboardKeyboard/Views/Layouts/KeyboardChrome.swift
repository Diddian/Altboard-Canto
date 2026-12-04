import SwiftUI

extension KeyboardState {
  var showsGlobeButton: Bool {
    self.needsInputModeSwitchKey && !self.showGlobeKey
  }

  var hasLiveSourcePreview: Bool {
    self.isRecording && self.liveSourcePreview?.isEmpty == false
  }

  var showsAIButton: Bool {
    self.hasRecoverableLLMResult
      || (self.showAIButton && self.llmEnabled && self.hasUsableLLMModel)
  }

}

struct KeyboardChromeMetrics {

  @MainActor
  init(keyboardState: KeyboardState) {
    let compact = keyboardState.showOutputLanguageButton || keyboardState.showsAIButton
    let side: CGFloat = (keyboardState.effectiveTypingKind == .alphabetic ? 48 : (compact ? 43 : 45)).kbScaled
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
  @AppStorage(SharedKey.voiceOutputTarget, store: AppGroup.sharedDefaults ?? .standard)
  private var outputRawValue = VoiceOutputTarget.original.rawValue
  @AppStorage(SharedKey.voiceCustomLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var customLanguage = ""

  private var lines: (listening: String, afterwards: String) {
    let target = VoiceOutputTarget(rawValue: self.outputRawValue) ?? .original
    let outputCode = PreferredVoiceLanguages.currentCode(
      target: target, custom: self.customLanguage
    )
    let interface = AppLanguageConfig.resolveLanguage(from: Locale.preferredLanguages)
    return LiveDictationNotice.lines(outputCode: outputCode, interfaceCode: interface)
  }

  var body: some View {
    if self.liveEnabled && self.keyboardState.hasLiveSourcePreview {
      KeyboardStatusStrip(keyboardState: self.keyboardState)
        .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
        .allowsHitTesting(false)
    } else if self.liveEnabled {
      VStack(spacing: 1.kbScaled) {
        AnimatedDictationNoticeLine(text: self.lines.listening, size: 9.kbScaled)
        AnimatedDictationNoticeLine(text: self.lines.afterwards, size: 8.kbScaled)
      }
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
      .allowsHitTesting(false)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        LiveDictationNotice.label(
          outputCode: PreferredVoiceLanguages.currentCode(
            target: VoiceOutputTarget(rawValue: self.outputRawValue) ?? .original,
            custom: self.customLanguage
          ),
          interfaceCode: AppLanguageConfig.resolveLanguage(from: Locale.preferredLanguages)
        )
      )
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
      Text("Use the Apple keyboard for AutoFill")
        .font(.system(size: 13.kbScaled))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
    .onAppear { FeatureDiagnostics.record(.keyboardGlobe, .fallback) }
  }
}

struct SavedDictationRecoveryButton: View {
  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    Button {
      self.keyboardState.insertRecoverableDictation?()
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "text.badge.plus")
        VStack(alignment: .leading, spacing: 1) {
          Text("Insert saved dictation").font(.caption2.weight(.semibold))
          if let preview = self.keyboardState.recoverableDictationPreview {
            Text(preview).font(.caption2).lineLimit(1).truncationMode(.tail)
          }
        }
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, minHeight: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Insert saved dictation into the current field")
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
        VStack(spacing: 2) {
          Text("Live Transcription").font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(source)
            .font(.caption2)
            .foregroundStyle(.primary)
            .lineLimit(self.compact ? 1 : 2)
            .truncationMode(.head)
            .accessibilityLabel("Live original transcription: \(source)")
        }
      } else if self.keyboardState.isRecording {
        Text("Listening · speech-to-text will appear here")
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
      } else if let preview = self.keyboardState.finalOutputPreview {
        Text(preview)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(self.compact ? 1 : 2)
          .truncationMode(.tail)
          .accessibilityLabel("Inserted dictation: \(preview)")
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
    .animation(.easeOut(duration: 0.18), value: self.keyboardState.finalOutputPreview)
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
      if let raw = self.progress?.rawPreview ?? self.sourcePreview, !raw.isEmpty {
        Text("Transcript: \(raw)")
          .font(.caption2)
          .foregroundStyle(.primary)
          .lineLimit(self.compact ? 1 : 2)
          .truncationMode(.head)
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
    case .translating: return "Translating"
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
      } else if self.keyboardState.showsGlobeButton && !traits.supportsSystemAutoFill {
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
        }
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
    state.hasRecoverableLLMResult = LLMBridge.recoverableResult() != nil
    guard !state.isDictationLocked || state.hasRecoverableLLMResult else {
      self.openUnlock(proxy: proxy)
      return
    }
    withAnimation { state.showLLMActions.toggle() }
  }

  static func longPressLLM(state: KeyboardState, proxy: KeyboardProxy) {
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

