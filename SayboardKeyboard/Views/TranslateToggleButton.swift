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
      .frame(width: self.fixedWidth, height: 45.kbScaled)
      .background {
        KeyboardOutputControlSurface(kind: self.kind, isActive: self.isActive,
                                     pressed: pressed, cornerRadius: KeyboardChromeMetrics.keyCornerRadius)
          .keyPressTransition(isPressed: pressed)
      }
      .animation(.easeOut(duration: 0.12), value: self.isActive)
      .onChange(of: configuration.isPressed) { _, down in
        self.pressedBinding?.wrappedValue = down
      }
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
  @State private var lastSettingsHold: Date?

  private var target: VoiceOutputTarget {
    VoiceOutputTarget(rawValue: self.targetRawValue) ?? .original
  }

  var body: some View {
    Button {
      if let held = self.lastSettingsHold, Date().timeIntervalSince(held) < 0.65 {
        return
      }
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
    } label: {
      KeyboardOutputControlLabel(
        target: self.target, customLanguage: self.customLanguage,
        iconSize: 17.kbScaled, captionSize: 8.kbScaled
      )
    }
    .buttonStyle(TranslateKeyStyle(
      fixedWidth: self.fixedWidth,
      isActive: self.target != .original,
      kind: self.kind,
      pressedBinding: self.$isPressed
    ))
    .onChange(of: self.isPressed) { _, down in
      if down { KeyboardHaptics.key() }
    }
    .simultaneousGesture(
      LongPressGesture(minimumDuration: Double(SharedSettings().keyboardHoldMilliseconds) / 1_000).onEnded { _ in
        guard let openSettings = self.onHiddenSettings else { return }
        self.lastSettingsHold = Date()
        FeatureDiagnostics.record(.keyboardHold, .completed)
        KeyboardHaptics.key()
        openSettings()
      }
    )
    .accessibilityLabel("Dictation output")
    .accessibilityValue(
      self.target == .original
        ? Text("Same as spoken (auto)")
        : Text(verbatim: SpeechLanguageNames.name(for:
            PreferredVoiceLanguages.currentCode(target: self.target, custom: self.customLanguage)))
    )
    .accessibilityHint("Tap to change language.")
  }
}
