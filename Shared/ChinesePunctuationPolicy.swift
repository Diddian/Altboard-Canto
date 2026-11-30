import Foundation

enum ChinesePunctuationPolicy {
  static func nextCornerQuote(after context: String) -> String {
    var open = 0
    for character in context {
      switch character {
      case "\n", "\r":
        open = 0
      case "「":
        open += 1
      case "」":
        open = max(0, open - 1)
      default:
        break
      }
    }
    return open == 0 ? "「" : "」"
  }
}
