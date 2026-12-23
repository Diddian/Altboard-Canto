import SwiftUI
import UIKit

private struct TranslateKeyStyle: ButtonStyle {
  let fixedWidth: CGFloat
  let isActive: Bool
  var kind: KeyboardKind = .standard
  var pressedBinding: Binding<Bool>?

  func makeBody(configuration: Configuration) -> some View {
    let pressed = configuration.isPressed
    return configuration.label
      .keyboardTranslationSurface(width: self.fixedWidth, kind: self.kind,
                                  active: self.isActive, pressed: pressed)
      .onChange(of: configuration.isPressed) { _, down in
        self.pressedBinding?.wrappedValue = down
      }
  }
}

private extension View {
  @MainActor
  func keyboardTranslationSurface(
    width: CGFloat, kind: KeyboardKind, active: Bool, pressed: Bool
  ) -> some View {
    self.frame(width: width, height: KeyboardChromeMetrics.keyHeight)
      .background {
        KeyboardOutputControlSurface(kind: kind, isActive: active,
                                     pressed: pressed, cornerRadius: KeyboardChromeMetrics.keyCornerRadius)
          .keyPressTransition(isPressed: pressed)
      }
      .animation(.easeOut(duration: 0.12), value: active)
  }
}

struct TranslateToggleButton: View {
  let fixedWidth: CGFloat
  var kind: KeyboardKind = .standard
  var compactStyle = false

  @ObservedObject var keyboardState: KeyboardState
  var onHiddenSettings: (() -> Void)? = nil

  @AppStorage(SharedKey.voiceOutputTarget, store: AppGroup.sharedDefaults ?? .standard)
  private var targetRawValue = VoiceOutputTarget.original.rawValue
  @AppStorage(SharedKey.voiceCustomLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var customLanguage = ""
  @AppStorage(SharedKey.savedOutputLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var savedOutput = ""

  @State private var isPressed = false
  @GestureState private var isHolding = false

  private var target: VoiceOutputTarget {
    VoiceOutputTarget(rawValue: self.targetRawValue) ?? .original
  }

  var body: some View {
    Group {
      if self.onHiddenSettings != nil {
        self.caption
          .keyboardTranslationSurface(width: self.fixedWidth, kind: self.kind,
                                      active: self.target != .original, pressed: self.isHolding)
          .keyboardTapOrHold(holding: self.$isHolding, onTap: self.advanceWithFeedback,
                             onHold: self.openHiddenSettings)
          .accessibilityElement(children: .ignore)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { self.advanceWithFeedback() }
          .accessibilityAction(named: Text("Open Settings")) { self.openHiddenSettings() }
      } else {
        Button(action: self.advanceOutput) { self.caption }
          .buttonStyle(TranslateKeyStyle(
            fixedWidth: self.fixedWidth,
            isActive: self.target != .original,
            kind: self.kind,
            pressedBinding: self.$isPressed
          ))
          .onChange(of: self.isPressed) { _, down in
            if down { KeyboardHaptics.key() }
          }
      }
    }
    .accessibilityLabel("Dictation output")
    .accessibilityValue(
      self.target == .original
        ? Text("Same as spoken (auto)")
        : Text(verbatim: SpeechLanguageNames.name(for:
            PreferredVoiceLanguages.currentCode(target: self.target, custom: self.customLanguage)))
    )
    .accessibilityHint("Tap to change language.")
  }

  private var caption: some View {
    KeyboardOutputControlLabel(
      target: self.target, customLanguage: self.customLanguage,
      iconSize: 17.kbScaled, captionSize: 8.kbScaled
    )
  }

  private func advanceWithFeedback() {
    KeyboardHaptics.key()
    self.advanceOutput()
  }

  private func openHiddenSettings() {
    guard let openSettings = self.onHiddenSettings else { return }
    FeatureDiagnostics.record(.keyboardHold, .completed)
    KeyboardHaptics.key()
    openSettings()
  }

  private func advanceOutput() {
    let next = PreferredVoiceLanguages.next(
      target: self.target,
      custom: self.customLanguage,
      preferred: SharedSettings().preferredSpokenLanguages, saved: self.savedOutput
    )
    if next.target == .custom {
      if self.savedOutput.isEmpty && !self.customLanguage.isEmpty {
        self.savedOutput = self.customLanguage
      }
      self.customLanguage = next.languageCode
    }
    self.targetRawValue = next.target.rawValue
    SharedSettings().isTranslationMode = false
    SharedSettings().synchronize()
    FeatureDiagnostics.record(.voiceOutput, .selected)
  }
}
