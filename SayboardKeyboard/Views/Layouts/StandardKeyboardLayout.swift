import SwiftUI

struct StandardKeyboardLayout: View {
  let proxy: KeyboardProxy
  @ObservedObject var keyboardState: KeyboardState

  private var chrome: KeyboardChromeMetrics {
    KeyboardChromeMetrics(keyboardState: self.keyboardState)
  }

  var body: some View {
    GeometryReader { geometry in
      let compact = KeyboardMetrics.isCompactStandard
      let gap = KeyboardMetrics.rowGap.kbScaled
      let normalMic = MicSizing.standard
      let keyHeight = KeyboardChromeMetrics.keyHeight
      let rowsHeight = compact
        ? 2 * keyHeight + gap
        : normalMic.buttonHeight + 2 * keyHeight + 2 * gap
      let topInset = compact
        ? max(0, (geometry.size.height - rowsHeight) / 2)
        : max(0, geometry.size.height - rowsHeight - 4.kbScaled)
      let restingY = topInset + (compact ? keyHeight / 2 : normalMic.buttonHeight / 2)
      let mic = compact
        ? MicSizing.compact(spaceBarWidth: self.chrome.spaceBarWidth(totalWidth: geometry.size.width))
        : normalMic

      ZStack(alignment: .top) {
        VStack(spacing: gap) {
          if !compact {
            Color.clear.frame(height: normalMic.buttonHeight)
          }
          self.controlsRow
          KeyboardBottomRow(
            proxy: self.proxy,
            metrics: self.chrome,
            keyboardState: self.keyboardState
          )
        }
        .padding(.top, topInset)
        .frame(maxWidth: .infinity, alignment: .top)

        MicButtonWithPulse(
          sizing: mic,
          proxy: self.proxy,
          reservesPulseSpace: false,
          keyboardState: self.keyboardState
        )
        .position(
          x: geometry.size.width / 2,
          y: restingY
        )
        .opacity(self.keyboardState.hostInputTraits.showsAutoFillBar ? 0 : 1)
        .allowsHitTesting(!self.keyboardState.hostInputTraits.showsAutoFillBar)
        .accessibilityHidden(self.keyboardState.hostInputTraits.showsAutoFillBar)
        .zIndex(1)
        .animation(.easeInOut(duration: 0.20), value: compact)
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }

  private var controlsRow: some View {
    GeometryReader { geometry in
      let sideWidth = self.chrome.sideButtonWidth
      let globeWidth = self.keyboardState.showGlobeKey
        ? sideWidth + KeyboardChromeMetrics.buttonSpacing : 0
      let reserved = (sideWidth * 4) + (KeyboardChromeMetrics.buttonSpacing * 6)
        + globeWidth + 16.kbScaled
      let voiceInset = self.keyboardState.showsVoiceOutputKey
        ? sideWidth + KeyboardChromeMetrics.buttonSpacing : 0
      let available = self.keyboardState.auxiliaryControlsHidden
        ? max(0, geometry.size.width - 8.kbScaled - 2 * voiceInset)
        : max(75.kbScaled, geometry.size.width - reserved)

      ZStack(alignment: .center) {
        if self.keyboardState.hostInputTraits.showsAutoFillBar {
          KeyboardAutoFillBar(keyboardState: self.keyboardState)
        } else if self.keyboardState.showLLMActions && !self.keyboardState.showsVoiceStatus {
          KeyboardLLMActionsToolbar(proxy: self.proxy, keyboardState: self.keyboardState)
        } else {
          if self.keyboardState.showsVoiceOutputKey {
            self.outputKey
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 4.kbScaled)
          } else {
            self.sideButtons
              .padding(.horizontal, 4.kbScaled)
          }
          if self.keyboardState.isRecording && !KeyboardMetrics.isCompactStandard {
            VStack(spacing: 1.kbScaled) {
              LiveDictationNoticeView(keyboardState: self.keyboardState)
              LongRecordingNotice(startedAt: self.keyboardState.recordingStartedAt)
            }
            .frame(maxWidth: self.keyboardState.hasLiveSourcePreview ? available : 155.kbScaled)
            .allowsHitTesting(false)
          } else if !KeyboardMetrics.isCompactStandard {
            KeyboardStatusStrip(keyboardState: self.keyboardState)
              .frame(width: available, height: KeyboardChromeMetrics.keyHeight)
              .allowsHitTesting(false)
          }
        }
      }
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }
}

extension StandardKeyboardLayout {
  private var outputKey: some View {
    TranslateToggleButton(
      fixedWidth: self.chrome.sideButtonWidth,
      keyboardState: self.keyboardState,
      onHiddenSettings: self.keyboardState.showSettingsKey ? nil : {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
    )
  }

  private var sideButtons: some View {
    HStack(alignment: .bottom, spacing: KeyboardChromeMetrics.buttonSpacing) {
      if self.keyboardState.showGlobeKey {
        NativeInputModeSwitchKey(
          configure: self.keyboardState.configureInputModeListButton,
          iconName: "globe"
        )
        .frame(width: self.chrome.sideButtonWidth, height: KeyboardChromeMetrics.keyHeight)
      }
      if self.keyboardState.showSettingsKey {
        KeyButton(
          content: .systemImage("gearshape"),
          fixedWidth: self.chrome.sideButtonWidth,
          fillOnPress: true,
          firesHaptic: true
        ) {
          if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
        }
      }
      if self.keyboardState.showOutputLanguageButton {
        self.outputKey
          .transition(.opacity.combined(with: .scale))
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 8.5.kbScaled) {
        if self.keyboardState.hasLLMHistory {
          self.undoRedoRow.transition(.opacity.combined(with: .move(edge: .bottom)))
        }
        HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
          if self.keyboardState.showsAIButton {
            self.aiButton.transition(.opacity.combined(with: .scale))
          }
          RepeatDeleteButton(proxy: self.proxy, fixedWidth: self.chrome.sideButtonWidth)
        }
      }
    }
    .opacity(self.keyboardState.auxiliaryControlsHidden ? 0 : 1)
    .allowsHitTesting(!self.keyboardState.auxiliaryControlsHidden)
    .animation(.easeOut(duration: 0.22), value: self.keyboardState.auxiliaryControlsHidden)
    .animation(.easeInOut(duration: 0.35), value: self.keyboardState.selectedVariantSupportsTranslation)
    .animation(.easeInOut(duration: 0.35), value: self.keyboardState.showsAIButton)
    .animation(.easeInOut(duration: 0.25), value: self.keyboardState.hasLLMHistory)
  }

  private var undoRedoRow: some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      KeyButton(
        content: .systemImage("arrow.uturn.backward"),
        fixedWidth: self.chrome.sideButtonWidth,
        firesHaptic: true
      ) {
        self.proxy.undoLLM()
      }
      .disabled(!self.keyboardState.canUndoLLM)
      .opacity(self.keyboardState.canUndoLLM ? 1 : 0.35)

      KeyButton(
        content: .systemImage("arrow.uturn.forward"),
        fixedWidth: self.chrome.sideButtonWidth,
        firesHaptic: true
      ) {
        self.proxy.redoLLM()
      }
      .disabled(!self.keyboardState.canRedoLLM)
      .opacity(self.keyboardState.canRedoLLM ? 1 : 0.35)
    }
  }

  @ViewBuilder
  private var aiButton: some View {
    if self.keyboardState.isLLMProcessing {
      MetaballSpinner(color: .primary, size: 18.kbScaled)
        .frame(width: self.chrome.sideButtonWidth, height: KeyboardChromeMetrics.keyHeight)
        .background {
          RoundedRectangle(cornerRadius: KeyboardChromeMetrics.keyCornerRadius, style: .continuous)
            .fill(Color(.keyBackground))
        }
    } else {
      let isRecording = self.keyboardState.isRecording
      AIButton(
        fixedWidth: self.chrome.sideButtonWidth,
        onTap: { KeyboardActions.tapLLM(state: self.keyboardState, proxy: self.proxy) },
        onLongPress: { KeyboardActions.longPressLLM(state: self.keyboardState, proxy: self.proxy) },
        longPressEnabled: self.keyboardState.longPressLLMAction.isSet,
        isActive: self.keyboardState.showLLMActions
      )
      .opacity(isRecording ? 0.5 : 1)
      .allowsHitTesting(!isRecording)
      .animation(.easeOut(duration: 0.2), value: isRecording)
    }
  }
}
