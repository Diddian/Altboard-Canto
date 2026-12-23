import Foundation

@main
struct TranslationSourceCoherenceRegression {
  static func main() {
    typealias Case = (String, Bool?, String?, String, Bool)
    let cases: [Case] = [
      ("扑街。做乜卵嘢呀？", nil, "zh-Hans", "仆街。做乜撚嘢呀？", true),
      ("你痴線？", nil, nil, "你痴線？", true),
      ("佢癡撚咗邊條線呀？", nil, "zh-Hant", "佢癡撚咗邊條線呀？", true),
      ("魚卵同蛋", true, nil, "魚卵同蛋", true),
      ("扑街。卵细胞。", false, "zh-Hans", "扑街。卵细胞。", false),
      ("请问青岛在哪里？", nil, "zh-Hans", "请问青岛在哪里？", false),
      ("Wie komme ich nach Berlin?", nil, "de", "Wie komme ich nach Berlin?", false),
      ("Meet me at 3:30 p.m.", nil, "en", "Meet me at 3:30 p.m.", false),
      ("これは撲街。", nil, "ja", "これは撲街。", false),
      ("電話線接去了哪裡？", nil, "zh-Hant", "電話線接去了哪裡？", false),
      ("撲街道書店喺左邊。", true, nil, "撲街道書店喺左邊。", true),
      ("電話線黐咗邊條線呀？", nil, "zh-Hant", "電話線黐咗邊條線呀？", true)
    ]
    for (input, known, detected, expected, cantonese) in cases {
      let actual = CantoneseOutput.translationSource(
        input, knownCantonese: known, detectedLanguage: detected
      )
      precondition(actual.text == expected && actual.isCantonese == cantonese, input)
    }
    precondition(CantoneseGermanMeaning.avoidsLiteralCalque(
      source: cases[11].0, output: "An welcher Leitung klebt das Telefonkabel?", enabled: true
    ))
    print("PASS 13 source-routing, preservation and literal-line checks.")
  }
}
