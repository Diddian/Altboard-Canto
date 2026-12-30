import SwiftUI

struct ExtendedKeyboardLayout: View {

  let proxy: KeyboardProxy

  @ObservedObject var keyboardState: KeyboardState

  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: Self.rowSpacing) {
        self.chromeRow
        Group {
          self.symbolsRow1View
          self.symbolsRow2View
          self.symbolsRow3View
        }
        .opacity(self.keyboardState.auxiliaryControlsHidden ? 0 : 1)
        .allowsHitTesting(!self.keyboardState.auxiliaryControlsHidden)
        .animation(.easeOut(duration: 0.22), value: self.keyboardState.auxiliaryControlsHidden)
        KeyboardBottomRow(proxy: self.proxy, metrics: self.chrome, keyboardState: self.keyboardState)
      }
      .padding(.top, 2.kbScaled)
    }
  }

  private static let numbersRow1: [String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
  private static let numbersRow2: [String] = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
  private static let symbolsRow1: [String] = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
  private static let symbolsRow2: [String] = ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]
  private static let punctRow: [String] = [".", ",", "?", "!", "'"]

  @MainActor private static let rowSpacing: CGFloat = 8.5.kbScaled

  @MainActor private static let symbolsRow3WideGap: CGFloat = 12.kbScaled

  private static let symbolsRow3WideKeyWeight: CGFloat = 1.1
  private static let symbolsRow3NarrowKeyWeight: CGFloat = 0.9
  private static let symbolsRow3WideKeyCount = 2

  private static var symbolsRow3TotalWeight: CGFloat {
    Self.symbolsRow3WideKeyWeight * CGFloat(Self.symbolsRow3WideKeyCount)
      + Self.symbolsRow3NarrowKeyWeight * CGFloat(Self.punctRow.count)
  }

  @State private var symbolsPage = SymbolsPage.numbers

  private var chrome: KeyboardChromeMetrics {
    KeyboardChromeMetrics(keyboardState: self.keyboardState)
  }

  private var currentRow1: [String] {
    switch self.symbolsPage {
    case .numbers: Self.numbersRow1
    case .symbols: Self.symbolsRow1
    }
  }

  private var currentRow2: [String] {
    switch self.symbolsPage {
    case .numbers: Self.numbersRow2
    case .symbols: Self.symbolsRow2
    }
  }

}

extension ExtendedKeyboardLayout {
  private var chromeRow: some View {
    HStack(alignment: .center, spacing: KeyboardChromeMetrics.buttonSpacing) {
      #if !APPSTORE
      if self.keyboardState.showsFieldCaptureControl {
        KeyboardFieldCaptureButton(proxy: self.proxy, keyboardState: self.keyboardState)
      }
      #endif
      if self.keyboardState.hostInputTraits.showsAutoFillBar {
        KeyboardAutoFillBar(keyboardState: self.keyboardState)
      } else if self.keyboardState.recoverableDictationPreview != nil
          && !self.keyboardState.isProcessing && !self.keyboardState.isRecording
          && !self.keyboardState.isStartingRecording {
        SavedDictationRecoveryButton(keyboardState: self.keyboardState)
      } else if self.keyboardState.showLLMActions && !self.keyboardState.showsVoiceStatus {
        KeyboardLLMActionsToolbar(proxy: self.proxy, keyboardState: self.keyboardState)
      } else {
        if self.keyboardState.showsVoiceOutputKey {
          self.outputKey
        } else if !self.keyboardState.showsVoiceStatus {
          HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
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
                shape: .pill,
                fillOnPress: true,
                firesHaptic: true
              ) {
                if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
              }
            }
            if self.keyboardState.showOutputLanguageButton {
              self.outputKey
            }
            if self.keyboardState.showsAIButton { self.aiButton }
            if self.keyboardState.hasLLMHistory { self.undoRedoRow }
            Spacer(minLength: 0)
          }
          .opacity(self.keyboardState.auxiliaryControlsHidden ? 0 : 1)
          .allowsHitTesting(!self.keyboardState.auxiliaryControlsHidden)
          .animation(.easeOut(duration: 0.22), value: self.keyboardState.auxiliaryControlsHidden)
        }
        if self.keyboardState.isRecording {
          LiveDictationNoticeView(keyboardState: self.keyboardState)
            .layoutPriority(self.keyboardState.hasLiveSourcePreview ? 1 : -1)
            .frame(maxWidth: .infinity)
          LongRecordingNotice(startedAt: self.keyboardState.recordingStartedAt)
        } else if self.keyboardState.showsVoiceStatus {
          KeyboardStatusStrip(keyboardState: self.keyboardState, compact: true)
            .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
        }
        self.micButton
      }
    }
    .padding(.leading, self.keyboardState.showLLMActions ? 4.kbScaled : 12.kbScaled)
    .animation(.easeInOut(duration: 0.35), value: self.keyboardState.selectedVariantSupportsTranslation)
    .animation(.easeInOut(duration: 0.35), value: self.keyboardState.showsAIButton)
    .animation(.easeInOut(duration: 0.25), value: self.keyboardState.hasLLMHistory)
  }

  private var outputKey: some View {
    TranslateToggleButton(
      fixedWidth: self.chrome.sideButtonWidth,
      kind: .extended,
      compactStyle: true,
      keyboardState: self.keyboardState,
      onHiddenSettings: self.keyboardState.showSettingsKey ? nil : {
        if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
      }
    )
  }

  private var micButton: some View {
    MicButtonWithPulse(
      sizing: .extended(width: self.chrome.returnWidth),
      proxy: self.proxy,
      reservesPulseSpace: false,
      keyboardState: self.keyboardState,
    )
    .padding(.horizontal, 12.kbScaled)
    .padding(.vertical, 6.kbScaled)
  }

  private var undoRedoRow: some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      KeyButton(
        content: .systemImage("arrow.uturn.backward"),
        fixedWidth: self.chrome.sideButtonWidth,
        shape: .pill,
        firesHaptic: true,
      ) {
        self.proxy.undoLLM()
      }
      .disabled(!self.keyboardState.canUndoLLM)
      .opacity(self.keyboardState.canUndoLLM ? 1 : 0.35)

      KeyButton(
        content: .systemImage("arrow.uturn.forward"),
        fixedWidth: self.chrome.sideButtonWidth,
        shape: .pill,
        firesHaptic: true,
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
        .frame(width: self.chrome.sideButtonWidth, height: 45.kbScaled)
        .background {
          Capsule(style: .continuous).fill(Color(.keyBackground))
        }
    } else {
      AIButton(
        fixedWidth: self.chrome.sideButtonWidth,
        onTap: { KeyboardActions.tapLLM(state: self.keyboardState, proxy: self.proxy) },
        onLongPress: { KeyboardActions.longPressLLM(state: self.keyboardState, proxy: self.proxy) },
        longPressEnabled: self.keyboardState.longPressLLMAction.isSet,
        isActive: self.keyboardState.showLLMActions,
        shape: .pill,
      )
      .allowsHitTesting(!self.keyboardState.isRecording)
    }
  }

  private var symbolsRow1View: some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      ForEach(Array(self.currentRow1.enumerated()), id: \.offset) { index, char in
        self.calloutKey(char: char, index: index, count: self.currentRow1.count)
      }
    }
    .padding(.horizontal, 4.kbScaled)
  }

  private var symbolsRow2View: some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      ForEach(Array(self.currentRow2.enumerated()), id: \.offset) { index, char in
        self.calloutKey(char: char, index: index, count: self.currentRow2.count)
      }
    }
    .padding(.horizontal, 4.kbScaled)
  }

  private var symbolsRow3View: some View {
    GeometryReader { geo in
      let horizontalPadding = 4.kbScaled * 2
      let outerGaps = Self.symbolsRow3WideGap * 2
      let punctInternalGaps = KeyboardChromeMetrics.buttonSpacing * CGFloat(Self.punctRow.count - 1)
      let availableForKeys = geo.size.width - horizontalPadding - outerGaps - punctInternalGaps
      let baseWidth = availableForKeys / Self.symbolsRow3TotalWeight
      self.symbolsRow3Content(
        wideKeyWidth: baseWidth * Self.symbolsRow3WideKeyWeight,
        narrowKeyWidth: baseWidth * Self.symbolsRow3NarrowKeyWeight,
      )
    }
    .frame(height: 45.kbScaled)
  }

  private func symbolsRow3Content(wideKeyWidth: CGFloat, narrowKeyWidth: CGFloat) -> some View {
    HStack(spacing: Self.symbolsRow3WideGap) {
      KeyButton(
        content: .symbol(self.symbolsPage.togglerLabel, fontSize: 18),
        fixedWidth: wideKeyWidth,
        pressEffect: false,
      ) {
        withTransaction(Transaction(animation: nil)) {
          self.symbolsPage = self.symbolsPage.toggled
        }
      }
      self.punctRowContent(narrowKeyWidth: narrowKeyWidth)
      RepeatDeleteButton(proxy: self.proxy, fixedWidth: wideKeyWidth)
    }
    .padding(.horizontal, 4.kbScaled)
  }

  private func calloutKey(char: String, index: Int, count: Int) -> some View {
    SymbolHoldKey(symbol: char, column: index, columnCount: count) {
      self.proxy.insertText($0)
    }
  }

  private func punctRowContent(narrowKeyWidth: CGFloat) -> some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      ForEach(Array(Self.punctRow.enumerated()), id: \.offset) { index, char in
        SymbolHoldKey(
          symbol: char, fixedWidth: narrowKeyWidth,
          column: index, columnCount: Self.punctRow.count
        ) { self.proxy.insertText($0) }
      }
    }
  }
}
