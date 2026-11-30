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

  static func height(
    kind: KeyboardKind,
    microphoneLayout: MicrophoneKeyboardLayout
  ) -> CGFloat {
    switch kind {
    case .standard:
      microphoneLayout == .compact ? microphoneCompactHeight : fullTypingHeight
    case .extended, .alphabetic:
      fullTypingHeight
    }
  }
}
