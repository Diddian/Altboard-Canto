import Foundation

@main
struct CantoneseGermanMeaningRegression {
  static func main() {
    // Synthetic test inputs, not customer conversations.
    let tests: [(String, String, Bool, Bool)] = [
      ("大佬呀，等等先！", "Mann, warte doch mal!", true, true),
      ("大佬呀，等等先！", "Warte, Großvater!", true, false),
      ("大佬呀，等等先！", "Warte mal, GROSSVATER.", true, false),
      ("大佬呀，等等先！", "Opa, warte!", true, false),
      ("我大佬聽日到。", "Mein älterer Bruder kommt morgen.", true, true),
      ("佢係老大，江湖大佬。", "Er ist der Boss.", true, true),
      ("阿爺同我大佬都嚟。", "Mein Großvater und mein älterer Bruder kommen.", true, true),
      ("我個 grandfather 搵我大佬。", "Mein Großvater sucht meinen älteren Bruder.", true, true),
      ("個展覽叫 OPA，我大佬去咗。", "Mein Bruder ist zur Ausstellung OPA gegangen.", true, true),
      ("爺爺聽日到。", "Mein Großvater kommt morgen.", true, true),
      ("大佬呀，等等先！", "Opa, warte!", false, true),
      ("大佬你做乜呀？", "Opi, was machst du?", true, false),
      ("喂，大佬呀！", "He, Großvater!", true, false),
      ("大佬，睇吓Opal！", "Opa, schau dir Opal an!", true, false),
      ("大佬，Grandpark開咗。", "Opa, Grandpark hat geöffnet.", true, false),
      ("大佬，阿爺嚟咗。", "Mann, Opa ist gekommen.", true, true),
      ("大佬，grandfather嚟咗。", "Mann, Großvater ist da.", true, true),
      ("我大佬去咗奧帕展覽。", "Mein älterer Bruder ging zur Ausstellung OPA.", true, true),
      ("大佬，講吓Großvaterland。", "Mann, erzähl von Großvaterland.", true, true),
      ("江湖大佬帶個孫去公園。", "Der Boss ging als Opa mit seinem Enkel in den Park.", true, true),
      ("大佬，grandpas都嚟。", "Mann, die Großväter kommen.", true, true),
      ("大佬！", "Alter!", true, true),
      ("大佬！", "Opa!", true, false),
    ]
    for (index, test) in tests.enumerated() {
      precondition(CantoneseGermanMeaning.preservesKinship(source: test.0, output: test.1, enabled: test.2) == test.3,
                   "Case \(index) failed")
    }
    let source = "大佬呀，等等先！"
    let first = CantoneseGermanMeaning.promptHint(source: source, enabled: true, retry: false)
    precondition(first.contains("Mann") && first.contains("älterer Bruder") && first.contains("Boss"))
    precondition(!first.contains("verb placement"))
    precondition(CantoneseGermanMeaning.promptHint(source: source, enabled: true, retry: true).contains("verb placement"))
    precondition(!CantoneseGermanMeaning.promptHint(source: "等等先！", enabled: true, retry: false).contains("Großvater"))
    precondition(CantoneseGermanMeaning.promptHint(source: source, enabled: false, retry: true).isEmpty)
    print("PASS 28 synthetic Cantonese/German policy cases; no model inference involved.")
  }
}
