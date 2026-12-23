import Foundation

/// Local, opt-in, exact-token chat shorthand. It is not a dictionary seed,
/// autocorrection source or learning input.
enum HongKongShorthand {
  static let enabledKey = "canto.keyboard.hongKongShorthand.v1"
  static let ambiguousEnabledKey = "canto.keyboard.hongKongShorthand.ambiguous.v1"

  // Dictionary entries and published Hong Kong chat examples; see the companion
  // documentation for provenance and intentionally excluded ambiguous forms.
  private static let expansions: [String: String] = [
    "dllm": "屌你老母",
    "dnlm": "屌你老母",
    "dlm": "屌你老母", // App-specific spelling variant.
    "cls": "黐撚線",
    "jm9": "做乜鳩",
    "sls": "笑撚死",
    "lm": "留名",
    "sldpk": "笑撚到仆街",
    "9up": "鳩噏",
    "on9": "戇鳩",
    "jhgg": "即係咁講",
    "9 up": "鳩噏",
    "ching": "師兄",
    "c-hing": "師兄",
    "0傾": "冇傾",
    "ng g": "唔知",
    "g ng g": "知唔知",
    "mo la la": "無啦啦",
    "siu sum": "小心",
    "ho dor": "好多",
    "narm sun": "男神",
    "sheung tong": "上堂",
    "sik farn": "食飯",
    "gong for": "功課",
    "dik hon": "滴汗",
    "nei joe mud": "你做乜",
    "ng hai ah ma": "唔係呀嘛",
    "ho farn": "好煩",
    "sau pei": "收皮",
  ]
  private static let ambiguous: [String: String] = [
    "1999": "一舊舊", "67": "碌柒", "7": "柒", "5g": "唔知",
    "pk": "仆街", "mk": "旺角", "a0": "未拍過拖", "c9": "師奶",
    "d": "啲", "ng": "唔", "jor": "咗", "la": "啦", "lah": "啦",
    "lor": "囉", "lo": "囉", "meh": "咩", "mo": "冇",
  ]
  private static let longestAlias = max(
    expansions.keys.map(\.count).max() ?? 1, ambiguous.keys.map(\.count).max() ?? 1
  )

  struct Match: Equatable {
    let source: String
    let expansion: String
    let requiresIsolation: Bool
  }

  enum Intent { case validate, commit }
  enum Placement: Equatable { case replaceSuffix, pendingShape }

  struct Request: Equatable {
    let match: Match
    let before: String
    let epoch: UUID
    let placement: Placement

    var deleteCount: Int {
      self.placement == .replaceSuffix ? self.match.source.count : 0
    }

    func validates(before: String?, after: String?, selection: String?,
                   includeAmbiguous: Bool = false) -> Bool {
      guard let before, before == self.before,
            selection?.isEmpty != false,
            after?.first.map({ HongKongShorthand.isBoundary($0, isolated: self.match.requiresIsolation) }) != false
      else { return false }
      switch self.placement {
      case .replaceSuffix:
        return HongKongShorthand.match(before: before, includeAmbiguous: includeAmbiguous) == self.match
      case .pendingShape:
        // Shape-code input buffers letters without inserting them in iOS's host.
        // Never delete anything for this path.
        return before.last.map({ HongKongShorthand.isBoundary($0, isolated: self.match.requiresIsolation) }) != false
          && HongKongShorthand.literal(self.match.source, includeAmbiguous: includeAmbiguous) == self.match
      }
    }
  }

  /// An actual key press, independent of when UIKit acknowledges the text.
  /// This arms a hint, not an edit; the installed text must match before a
  /// Request can be constructed and revalidated against live host traits.
  struct TypedTrigger: Equatable {
    private static let contextLimit = 24
    private let expectedSuffix: String
    private let match: Match
    private let epoch: UUID

    init?(key: String, before: String?, epoch: UUID, includeAmbiguous: Bool = false) {
      guard key.count == 1, let character = key.first, character.isASCII,
            character.isLetter || character.isNumber, let before else { return nil }
      let expected = String(before.suffix(Self.contextLimit)) + key
      guard let match = HongKongShorthand.match(before: expected, includeAmbiguous: includeAmbiguous)
      else { return nil }
      self.expectedSuffix = String(expected.suffix(Self.contextLimit))
      self.match = match
      self.epoch = epoch
    }

    func request(before: String?, epoch: UUID, includeAmbiguous: Bool = false) -> Request? {
      guard self.epoch == epoch, let before,
            before.suffix(Self.contextLimit) == self.expectedSuffix,
            HongKongShorthand.match(before: before, includeAmbiguous: includeAmbiguous) == self.match
      else { return nil }
      return Request(match: self.match, before: before, epoch: epoch, placement: .replaceSuffix)
    }
  }

  static func literal(_ source: String, includeAmbiguous: Bool = false) -> Match? {
    guard !source.isEmpty, source.count <= longestAlias else { return nil }
    let lower = source.lowercased()
    if let expansion = expansions[lower] {
      return Match(source: source, expansion: expansion, requiresIsolation: false)
    }
    guard includeAmbiguous, let expansion = ambiguous[lower] else { return nil }
    return Match(source: source, expansion: expansion, requiresIsolation: true)
  }

  static func match(before: String?, includeAmbiguous: Bool = false) -> Match? {
    guard let before, !before.isEmpty else { return nil }
    // Never scan the whole host document or re-tokenize punctuation/whitespace.
    // The longest exact alias wins: "g ng g" is not reduced to its "ng g" tail.
    let tail = before.suffix(longestAlias + 1)
    for count in stride(from: min(longestAlias, tail.count), through: 1, by: -1) {
      let split = tail.index(tail.endIndex, offsetBy: -count)
      let candidate = tail[split...]
      guard let match = literal(String(candidate), includeAmbiguous: includeAmbiguous),
            tail[..<split].last.map({ isBoundary($0, isolated: match.requiresIsolation) }) != false
      else { continue }
      return match
    }
    return nil
  }

  private static func isBoundary(_ character: Character, isolated: Bool) -> Bool {
    if character.isWhitespace || ",!?;()[]{}“”‘’\"、，。！？；（）【】《》「」『』".contains(character) {
      return true
    }
    // Natural typing in Cantonese doesn't put spaces between Han and Roman runs.
    // Other scripts, URL delimiters, and confusable full-width Latin are not boundaries.
    return !isolated && character.unicodeScalars.count == 1
      && character.unicodeScalars.allSatisfy { scalar in
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
             0x20000...0x2FA1F, 0x30000...0x323AF: true
        default: false
        }
      }
  }
}
