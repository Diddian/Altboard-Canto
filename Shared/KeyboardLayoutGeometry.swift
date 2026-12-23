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

  /// Reserve equal left and right control regions around the centered illustrated mic.
  static func compactMicPreviewWidths(availableWidth: CGFloat, leftCount: Int, rightCount: Int)
    -> (side: CGFloat, mic: CGFloat) {
    let count = max(1, leftCount, rightCount)
    let interKeySpace = CGFloat(count - 1) * Self.keySpacing
    let clearance: CGFloat = 14
    let side = min(45, max(0, ((availableWidth - 44 - clearance) / 2 - interKeySpace) / CGFloat(count)))
    let mic = max(0, min(160, availableWidth - 2 * (CGFloat(count) * side + interKeySpace) - clearance))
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
