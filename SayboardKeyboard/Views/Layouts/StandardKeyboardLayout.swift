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
      let widths = KeyboardLayoutGeometry.compactMicControlWidths(
        availableWidth: max(0, geometry.size.width - 8.kbScaled),
        leftCount: (self.keyboardState.showGlobeKey ? 1 : 0)
          + (self.keyboardState.showSettingsKey ? 1 : 0)
          + (self.keyboardState.showOutputLanguageButton ? 1 : 0),
        rightCount: (self.keyboardState.showsAIButton ? 1 : 0) + 1,
        preferredSideWidth: self.chrome.sideButtonWidth, scale: KeyboardMetrics.scale
      )
      let controlWidth = compact ? widths.side : self.chrome.sideButtonWidth
      let mic = compact ? MicSizing.compact(controlWidth: widths.mic) : normalMic
      let hidesMic = self.keyboardState.hostInputTraits.showsAutoFillBar
        || (compact && self.keyboardState.showLLMActions && !self.keyboardState.showsVoiceStatus)

      ZStack(alignment: .top) {
        VStack(spacing: gap) {
          if !compact {
            Color.clear.frame(height: normalMic.buttonHeight)
          }
          self.controlsRow(sideWidth: controlWidth)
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
        .opacity(hidesMic ? 0 : 1)
        .allowsHitTesting(!hidesMic)
        .accessibilityHidden(hidesMic)
        .zIndex(1)
        .animation(.easeInOut(duration: 0.20), value: compact)
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }

  private func controlsRow(sideWidth: CGFloat) -> some View {
    GeometryReader { geometry in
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
            self.outputKey(sideWidth: sideWidth)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 4.kbScaled)
          } else {
            self.sideButtons(sideWidth: sideWidth)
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
  private func outputKey(sideWidth: CGFloat) -> some View {
    TranslateToggleButton(
      fixedWidth: sideWidth,
      keyboardState: self.keyboardState,
      onHiddenSettings: self.keyboardState.showSettingsKey ? nil : {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
    )
  }

  private func sideButtons(sideWidth: CGFloat) -> some View {
    HStack(alignment: .bottom, spacing: KeyboardChromeMetrics.buttonSpacing) {
      #if !APPSTORE
      if !KeyboardMetrics.isCompactStandard && self.keyboardState.showsFieldCaptureControl {
        KeyboardFieldCaptureButton(proxy: self.proxy, keyboardState: self.keyboardState)
      }
      #endif
      if self.keyboardState.showGlobeKey {
        NativeInputModeSwitchKey(
          configure: self.keyboardState.configureInputModeListButton,
          iconName: "globe"
        )
        .frame(width: sideWidth, height: KeyboardChromeMetrics.keyHeight)
      }
      if self.keyboardState.showSettingsKey {
        KeyButton(
          content: .systemImage("gearshape"),
          fixedWidth: sideWidth,
          fillOnPress: true,
          firesHaptic: true
        ) {
          if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
        }
      }
      if self.keyboardState.showOutputLanguageButton {
        self.outputKey(sideWidth: sideWidth)
          .transition(.opacity.combined(with: .scale))
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 8.5.kbScaled) {
        if self.keyboardState.hasLLMHistory {
          self.undoRedoRow(sideWidth: sideWidth).transition(.opacity.combined(with: .move(edge: .bottom)))
        }
        HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
          if self.keyboardState.showsAIButton {
            self.aiButton(sideWidth: sideWidth).transition(.opacity.combined(with: .scale))
          }
          RepeatDeleteButton(proxy: self.proxy, fixedWidth: sideWidth)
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

  private func undoRedoRow(sideWidth: CGFloat) -> some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      KeyButton(
        content: .systemImage("arrow.uturn.backward"),
        fixedWidth: sideWidth,
        firesHaptic: true
      ) {
        self.proxy.undoLLM()
      }
      .disabled(!self.keyboardState.canUndoLLM)
      .opacity(self.keyboardState.canUndoLLM ? 1 : 0.35)

      KeyButton(
        content: .systemImage("arrow.uturn.forward"),
        fixedWidth: sideWidth,
        firesHaptic: true
      ) {
        self.proxy.redoLLM()
      }
      .disabled(!self.keyboardState.canRedoLLM)
      .opacity(self.keyboardState.canRedoLLM ? 1 : 0.35)
    }
  }

  @ViewBuilder
  private func aiButton(sideWidth: CGFloat) -> some View {
    if self.keyboardState.isLLMProcessing {
      MetaballSpinner(color: .primary, size: 18.kbScaled)
        .frame(width: sideWidth, height: KeyboardChromeMetrics.keyHeight)
        .background {
          RoundedRectangle(cornerRadius: KeyboardChromeMetrics.keyCornerRadius, style: .continuous)
            .fill(Color(.keyBackground))
        }
    } else {
      let isRecording = self.keyboardState.isRecording
      AIButton(
        fixedWidth: sideWidth,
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
