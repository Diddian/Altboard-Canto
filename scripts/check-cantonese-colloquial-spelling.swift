import Foundation

@main
struct CantoneseColloquialSpellingRegression {
  static func main() {
    // All examples are synthetic.
    let cases: [(String, [String], String)] = [
      ("撲街。", ["yue"], "仆街。"),
      ("扑街，落雨喇。", ["yue-HK"], "仆街，落雨喇。"),
      ("唉！  撲街啦！", ["en", "yue"], "唉！  仆街啦！"),
      ("返工攰到撲街。", ["yue"], "返工攰到仆街。"),
      ("做乜卵嘢呀？", ["yue"], "做乜撚嘢呀？"),
      ("佢成日講乜卵嘢呀？", ["yue"], "佢成日講乜撚嘢呀？"),
      ("笑卵死，真係黐卵線。", ["yue"], "笑撚死，真係黐撚線。"),
      ("仆街，今日好撚凍。", ["yue"], "仆街，今日好撚凍。"),
      ("卵。", ["yue"], "卵。"),
      ("魚卵、卵形、卵巢、卵細胞，佢食魚卵。", ["yue"], "魚卵、卵形、卵巢、卵細胞，佢食魚卵。"),
      ("邊個講乜卵形細胞呀？", ["yue"], "邊個講乜卵形細胞呀？"),
      ("撲街道書店喺左邊。", ["yue"], "撲街道書店喺左邊。"),
      ("《撲街。》和「笑卵死」係兩本書。", ["yue"], "《撲街。》和「笑卵死」係兩本書。"),
      ("店名叫撲街。", ["yue"], "店名叫撲街。"),
      ("撲街。做乜卵嘢呀？", ["zh-Hant", "yue"], "撲街。做乜卵嘢呀？"),
      ("扑街。卵细胞。", ["zh-Hans", "yue"], "扑街。卵细胞。"),
      ("撲街。", ["en", "de"], "撲街。"),
      ("これは撲街。", ["yue", "ja"], "これは撲街。"),
    ]
    var failures = 0
    var checks = 0
    func expect(_ actual: String, _ expected: String, _ label: String) {
      checks += 1
      if actual != expected {
        print("FAIL \(label): \(actual.debugDescription) != \(expected.debugDescription)")
        failures += 1
      }
    }
    for (i, item) in cases.enumerated() {
      let output = CantoneseOutput.sourceText(item.0, preferredLanguages: item.1).text
      expect(output, item.2, "source \(i)")
      expect(CantoneseOutput.sourceText(output, preferredLanguages: item.1).text, output, "idempotence \(i)")
    }
    let input = "撲街。做乜卵嘢呀？"
    for (target, wanted) in [(VoiceOutputTarget.cantonese, "仆街。做乜撚嘢呀？"),
                             (.traditionalChinese, input), (.german, input)] {
      let config = VoiceOutputConfiguration(cleanupEnabled: false, target: target, register: .faithful,
                                            customLanguage: "")
      expect(CantoneseOutput.normalizeForOutput(input, options: config), wanted, "target \(target)")
    }
    print("\(checks) Cantonese checks, \(failures) failures")
    if failures > 0 { exit(1) }
  }
}
