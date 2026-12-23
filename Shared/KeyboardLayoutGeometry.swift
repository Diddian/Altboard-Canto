import Foundation

enum KeyboardLayoutGeometry {
  static let fullTypingHeight: CGFloat = 277
  static let microphoneCompactHeight: CGFloat = 150
  static let topCornerRadius: CGFloat = 24

  static let keyHeight: CGFloat = 45
  static let keySpacing: CGFloat = 6
  static let alphabetRowSpacing: CGFloat = 11
  static let alphabetEdgeInset: CGFloat = 3.67
  static let alphabetSecondInset: CGFloat = 25
  static let alphabetSpecialRowInset: CGFloat = 6.67
  static let alphabetSpecialGap: CGFloat = 11.67
  static let alphabetSymbolsRowInset: CGFloat = 6.67
  static let alphabetSymbolsWideKeyWidth: CGFloat = 50
  static let alphabetSymbolsGroupGap: CGFloat = 14.67
  static let alphabetToolbarTopInset: CGFloat = 6
  static let alphabetToolbarBottomInset: CGFloat = 6
  static let alphabetMicWidth: CGFloat = 86

  static func usesCompactMicrophone(kind: KeyboardKind, layout: MicrophoneKeyboardLayout) -> Bool {
    kind == .standard && layout == .compact
  }

  static func auxiliaryKeyWidth(kind: KeyboardKind, showsOutputOrAI: Bool) -> CGFloat {
    kind == .alphabetic ? 48 : (showsOutputOrAI ? 43 : 45)
  }

  /// One idle/voice row geometry for the live compact keyboard and previews.
  /// The width excludes exterior padding. Reserve equal clear lanes around the
  /// microphone even when one side has fewer controls, so no hit areas overlap.
  static func compactMicControlWidths(
    availableWidth: CGFloat, leftCount: Int, rightCount: Int,
    preferredSideWidth: CGFloat, scale: CGFloat = 1
  ) -> (side: CGFloat, mic: CGFloat) {
    guard availableWidth.isFinite, availableWidth >= 0,
          preferredSideWidth.isFinite, preferredSideWidth >= 0,
          scale.isFinite, scale > 0 else { return (0, 0) }
    let count = max(1, leftCount, rightCount)
    let interKeySpace = CGFloat(count - 1) * Self.keySpacing * scale
    let clearance = 14 * scale
    let minimumMicWidth = 44 * scale
    let side = min(preferredSideWidth, max(
      0, ((availableWidth - minimumMicWidth - clearance) / 2 - interKeySpace) / CGFloat(count)
    ))
    let mic = max(0, min(160 * scale, availableWidth - 2 * (CGFloat(count) * side + interKeySpace) - clearance))
    return (side, mic)
  }

  static func height(
    kind: KeyboardKind,
    microphoneLayout: MicrophoneKeyboardLayout
  ) -> CGFloat {
    switch kind {
    case .standard:
      usesCompactMicrophone(kind: kind, layout: microphoneLayout) ? microphoneCompactHeight : fullTypingHeight
    case .extended, .alphabetic:
      fullTypingHeight
    }
  }
}
