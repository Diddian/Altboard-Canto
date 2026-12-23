import Foundation

@main
struct KeyboardPreviewRegression {
  static func main() {
    var count = 0
    for kind in KeyboardKind.allCases {
      for enabled in [false, true] {
        for model in [false, true] {
          let result = KeyboardPreviewPolicy.showsAI(kind: kind, enabled: enabled, hasUsableModel: model)
          let expected: Bool
          switch (kind, enabled, model) {
          case (_, false, _): expected = false
          case (_, true, true), (.alphabetic, true, false): expected = true
          default: expected = false
          }
          precondition(result == expected, "\(kind), \(enabled), \(model)")
          count += 1
        }
      }
    }
    print("PASS \(count) idle preview visibility combinations.")
  }
}
