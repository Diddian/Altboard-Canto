import Foundation

@main
struct CompactMicPreviewRegression {
  static func main() {
    var count = 0
    for kind in KeyboardKind.allCases {
      for layout in MicrophoneKeyboardLayout.allCases {
        let compact = KeyboardLayoutGeometry.usesCompactMicrophone(kind: kind, layout: layout)
        precondition(compact == (kind == .standard && layout == .compact))
        precondition(KeyboardLayoutGeometry.height(kind: kind, microphoneLayout: layout) == (compact ? 150 : 277))
        count += 1
      }
    }
    for width: CGFloat in [280, 312, 330, 382, 422, 564] {
      for left in 0...3 {
        for right in 1...2 {
          let result = KeyboardLayoutGeometry.compactMicPreviewWidths(availableWidth: width, leftCount: left, rightCount: right)
          let countPerSide = max(left, right)
          let reserved = CGFloat(countPerSide) * result.side + CGFloat(countPerSide - 1) * KeyboardLayoutGeometry.keySpacing
          precondition(result.side > 0 && result.side <= 45)
          precondition(result.mic >= 44 && result.mic <= 160)
          precondition(2 * reserved + result.mic + 14 <= width + 0.0001)
          count += 1
        }
      }
    }
    print("PASS \(count) compact layout and width cases.")
  }
}
