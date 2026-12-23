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
          for scale: CGFloat in [1, 293.0 / 260.0] {
            for preferred: CGFloat in [43, 45] {
              let result = KeyboardLayoutGeometry.compactMicControlWidths(
                availableWidth: width * scale, leftCount: left, rightCount: right,
                preferredSideWidth: preferred * scale, scale: scale
              )
              let countPerSide = max(left, right)
              let reserve = CGFloat(countPerSide) * result.side
                + CGFloat(countPerSide - 1) * KeyboardLayoutGeometry.keySpacing * scale
              precondition(result.side > 0 && result.side <= preferred * scale)
              precondition(result.mic >= 44 * scale - 0.0001 && result.mic <= 160 * scale)
              precondition(2 * reserve + result.mic + 14 * scale <= width * scale + 0.0001)
              count += 1
            }
          }
        }
      }
    }
    print("PASS \(count) compact layout and width cases.")
  }
}
