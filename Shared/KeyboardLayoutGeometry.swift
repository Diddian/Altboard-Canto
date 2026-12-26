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

  /// Personal editors are overlays, not a new keyboard kind. Divide the
  /// actual host proposal into stable chrome and four entry rows, allowing
  /// the keys to fill the remaining height rather than leaving a dead strip.
  struct CantoneseEditorPad {
    let inset: CGFloat
    let gap: CGFloat
    let headerHeight: CGFloat
    let draftHeight: CGFloat
    let componentsHeight: CGFloat
    let keyHeight: CGFloat
  }

  static func cantoneseEditorPad(
    availableHeight: CGFloat, hasComponents: Bool, scale: CGFloat = 1
  ) -> CantoneseEditorPad {
    let height = availableHeight.isFinite ? max(0, availableHeight) : 0
    let safeScale = scale.isFinite && scale > 0 ? scale : 1
    let count = hasComponents ? 7 : 6
    // Preserve the intended row proportions in a compressed host proposal.
    let unit = min(safeScale, height / (hasComponents ? 240 : 212))
    let inset = 6 * unit
    let gap = 3 * unit
    let header = 28 * unit
    let draft = 32 * unit
    let components = hasComponents ? 32 * unit : 0
    let keyHeight = max(0, (height - 2 * inset - CGFloat(count - 1) * gap
      - header - draft - components) / 4)
    return .init(inset: inset, gap: gap, headerHeight: header,
                 draftHeight: draft, componentsHeight: components, keyHeight: keyHeight)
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
