import Foundation
@main struct VerifyPunctuationLanguages {
  static func main() {
    let c: Set<String> = ["yue"]
    func render(_ text: String, _ language: String?, _ overrides: Set<String>? = ["yue"]) -> String {
      VoicePunctuationPolicy.render(text, enabled: true, overrides: overrides, language: language)
    }
    precondition(render("你好，世界！今日點呀？", "yue") == "你好 世界 今日點呀")
    precondition(render("你好,世界!! 今日點呀?", "yue-HK") == "你好 世界 今日點呀")
    precondition(render("Hello, world!", "en") == "Hello, world!")
    precondition(render("Hallo,\nWelt! Wie geht's?", "de-DE") == "Hallo,\nWelt! Wie geht's?")
    precondition(render("你好，世界！", "zh-Hant-HK") == "你好，世界！")
    precondition(render("你好，世界！", "zh-Hans") == "你好，世界！")
    precondition(render("你好，世界！", nil) == "你好，世界！")
    precondition(render("你好，see you tomorrow! 唔該。", "yue") == "你好 see you tomorrow! 唔該")
    precondition(render("去 https://example.com/a?b=1.5，唔該\n下一行。", "yue") == "去 https://example.com/a?b=1.5 唔該\n下一行")
    precondition(render("你好，x@example.com，3.5、3,5；don't stop! 🙂", "yue") == "你好 x@example.com 3.5 3,5 don't stop! 🙂")
    precondition(render("Hello, world!", "en", ["en"]) == "Hello world")
    precondition(render("Hallo,\nWelt! Wie geht's?", "de", ["de"]) == "Hallo\nWelt Wie geht's")
    precondition(render("你好，世界！", "zh-hant", ["zh-hant"]) == "你好 世界")
    precondition(render("你好，世界！", "zh-hans", ["zh-hant"]) == "你好，世界！")
    precondition(VoicePunctuationPolicy.decodeOverrides(nil) == nil)
    precondition(VoicePunctuationPolicy.decodeOverrides("") == [])
    precondition(VoicePunctuationPolicy.decodeOverrides("yue,invalid") == c)
    precondition(VoicePunctuationPolicy.encodeOverrides(["yue","de"]) == "de,yue")
    precondition(VoicePunctuationPolicy.outputLanguage(target:"custom",customLanguage:"zh-HK",originalLanguage:"yue") == "zh-hant")
    precondition(VoicePunctuationPolicy.originalLanguage(preferred:["yue","en","de"],knownCantonese:true,hint:nil) == "yue")
    precondition(VoicePunctuationPolicy.originalLanguage(preferred:["yue","zh-hant"],knownCantonese:true,hint:nil) == nil)
    precondition(VoicePunctuationPolicy.originalLanguage(preferred:["en","de"],knownCantonese:false,hint:nil) == nil)
    precondition(render("你好，", "yue") == "你好")
    precondition(render("你好，世界", "yue").hasPrefix(render("你好，", "yue")))
    let long = "你好" + String(repeating: "!!!", count: 10000) + "世界"
    precondition(render(long, "yue") == "你好 世界")
    print("25/25 locale punctuation and migration checks")
  }
}
