import SwiftUI

/// Read-only output appearance used by both host previews; never changes the
/// selected language, navigates to Settings, or launches dictation.
struct KeyboardOutputPreviewGlyph: View {
  let kind: KeyboardKind
  let width: CGFloat

  @AppStorage(SharedKey.voiceOutputTarget, store: AppGroup.sharedDefaults ?? .standard)
  private var targetRaw = VoiceOutputTarget.original.rawValue
  @AppStorage(SharedKey.voiceCustomLanguage, store: AppGroup.sharedDefaults ?? .standard)
  private var customLanguage = ""
  @AppStorage(SharedKey.hasFullAccess, store: AppGroup.sharedDefaults ?? .standard)
  private var hasFullAccess = false
  @AppStorage(SharedKey.isMicrophoneAuthorized, store: AppGroup.sharedDefaults ?? .standard)
  private var microphoneAuthorized = false
  @AppStorage(SharedKey.hasUsableModel, store: AppGroup.sharedDefaults ?? .standard)
  private var hasUsableSpeechModel = false

  private var target: VoiceOutputTarget {
    VoiceOutputTarget(rawValue: self.targetRaw) ?? .original
  }

  private var available: Bool {
    self.kind != .alphabetic
      || (self.hasFullAccess && self.microphoneAuthorized && self.hasUsableSpeechModel)
  }

  var body: some View {
    self.caption
      .frame(width: self.width, height: KeyboardLayoutGeometry.keyHeight)
      .background {
        KeyboardOutputControlSurface(kind: self.kind,
                                     isActive: self.available && self.target != .original,
                                     cornerRadius: 8.5)
      }
  }

  @ViewBuilder private var caption: some View {
    if self.available {
      KeyboardOutputControlLabel(target: self.target, customLanguage: self.customLanguage)
        .accessibilityValue(self.target == .original
          ? Text("Same as spoken (auto)")
          : Text(verbatim: SpeechLanguageNames.name(for:
            PreferredVoiceLanguages.currentCode(target: self.target, custom: self.customLanguage))))
    } else {
      Image(systemName: "character.bubble")
        .font(.system(size: 18))
        .foregroundStyle(.primary)
        .opacity(0.42)
        .accessibilityValue(Text("Output language unavailable"))
    }
  }
}

/// The same non-interactive mic face for Settings and both onboarding hosts.
struct KeyboardCompactMicPreview: View {
  let width: CGFloat

  var body: some View {
    MicMorphShape(frameIndex: 0)
      .fill(.primary)
      .frame(width: 34, height: 28)
      .frame(width: self.width, height: KeyboardLayoutGeometry.keyHeight)
      .background(Color(uiColor: KeyboardPalette.keyFill),
                  in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
      .accessibilityLabel("Microphone preview")
  }
}
