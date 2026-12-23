import Foundation

struct CantoneseCorrectionRule: Codable, Equatable, Identifiable, Sendable {
  let id: UUID
  let heard: String
  let intended: String

  init(id: UUID = UUID(), heard: String, intended: String) {
    self.id = id
    self.heard = heard
    self.intended = intended
  }
}

struct CantoneseCorrectionResult: Equatable {
  let text: String
  let matchedRules: Int
}

enum CantoneseCorrections {
  static func apply(_ recognized: String, customRules: [CantoneseCorrectionRule]) -> String {
    applyDetailed(recognized, customRules: customRules).text
  }

  static func applyDetailed(
    _ recognized: String, customRules: [CantoneseCorrectionRule], afterChineseConversion: Bool = false
  ) -> CantoneseCorrectionResult {
    guard !recognized.isEmpty else {
      return CantoneseCorrectionResult(text: recognized, matchedRules: 0)
    }
    var text = recognized
    var count = 0

    for rule in customRules.prefix(50) {
      let heard = rule.heard.trimmingCharacters(in: .whitespacesAndNewlines)
      let intended = rule.intended.trimmingCharacters(in: .whitespacesAndNewlines)
      let significant = heard.filter { char in
        char.unicodeScalars.allSatisfy { !self.optionalSeparators.contains($0) }
      }
      guard significant.count >= 2, heard.count <= 80,
            !intended.isEmpty, intended.count <= 80, heard != intended else { continue }

      let pattern: String
      if significant.unicodeScalars.allSatisfy({
        (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value)
      }) {
        pattern = significant.map {
          NSRegularExpression.escapedPattern(for: String($0))
        }.joined(separator: #"[ \t,，、]{0,3}"#)
      } else {
        guard !afterChineseConversion else { continue }
        pattern = LatinSpeechCorrectionLearning.wordPattern(heard)
      }
      guard let expression = try? NSRegularExpression(pattern: pattern) else { continue }
      let matches = expression.matches(
        in: text, range: NSRange(text.startIndex..., in: text)
      )
      for match in matches.reversed() {
        guard let range = Range(match.range, in: text) else { continue }
        text.replaceSubrange(range, with: intended)
        count += 1
      }
    }

    text = self.greetingAtStart.stringByReplacingMatches(
      in: text,
      range: NSRange(text.startIndex..., in: text),
      withTemplate: "$1$2喂"
    )
    return CantoneseCorrectionResult(text: text, matchedRules: count)
  }

  // Cantonese only, after script conversion; ICU can also turn 仆 into 僕.
  // Change only the confusable glyph, not punctuation, neighboring words or titles.
  static func normalizeColloquialSpelling(_ text: String) -> String {
    guard text.contains(where: { "撲扑僕卵".contains($0) }) else { return text }
    let matches = self.colloquialSpelling.matches(
      in: text, range: NSRange(text.startIndex..., in: text)
    ).compactMap { match -> (Range<String.Index>, String)? in
      if let range = Range(match.range(withName: "street"), in: text) {
        return (range, "仆")
      }
      if let range = Range(match.range(withName: "intensifier"), in: text) {
        return (range, "撚")
      }
      return nil
    }
    var result = text
    for (range, replacement) in matches.reversed() {
      result.replaceSubrange(range, with: replacement)
    }
    return result
  }

  private static let colloquialSpelling: NSRegularExpression = try! NSRegularExpression(
    pattern: #"""
      《[^《》\r\n]*》|〈[^〈〉\r\n]*〉|「[^「」\r\n]*」|『[^『』\r\n]*』|“[^“”\r\n]*”|"[^"\r\n]*"
      |(?:(?:^|(?<=[。！？!?，,；;\r\n]))\h*|(?<=[攰餓煩笑]到))
        (?<street>[撲扑僕])(?=街(?:啦|喇|呀|啊|囉)?\h*(?:$|[。！？!?，,；;\r\n]))
      |(?:(?<=[做講]乜)(?=卵嘢)|(?<=[黐痴])(?=卵線)|(?<=笑)(?=卵死))(?<intensifier>卵)
      """#,
    options: .allowCommentsAndWhitespace
  )

  private static let optionalSeparators = CharacterSet(charactersIn: " ,，、\t")

  private static let greetingAtStart: NSRegularExpression = try! NSRegularExpression(
    pattern: #"(^|[。！？!?\n])([ \t]*)餵(?=[，,！？!?]|你(?:做乜|點呀|喺邊|聽唔聽到)|阿)"#
  )
}
