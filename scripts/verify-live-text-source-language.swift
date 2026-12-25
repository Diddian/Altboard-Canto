import Foundation

@main struct LiveTextSourceLanguageSmoke {
  static func main() {
    var passed = 0
    func check(_ actual: String?, _ expected: String?, _ label: String) {
      guard actual == expected else { fatalError("FAIL \(label): \(String(describing: actual)) vs \(String(describing: expected))") }
      passed += 1
    }
    let auto = LiveTextSourceLanguage.automatic
    func detected(_ code: String, _ confidence: Double = 0.95, _ runnerUp: Double = 0.02) -> (String) -> (code: String, confidence: Double, runnerUp: Double)? {
      { _ in (code, confidence, runnerUp) }
    }
    check(LiveTextSourceLanguage.resolve("你好", selection: "yue", detect: detected("en")), "yue", "explicit Cantonese wins")
    check(LiveTextSourceLanguage.resolve("我愛你", selection: "zh-hant", detect: detected("yue")), "zh-hant", "explicit traditional remains distinct")
    check(LiveTextSourceLanguage.resolve("我愛你", selection: "zh-hans", detect: detected("yue")), "zh-hans", "explicit simplified remains distinct")
    check(LiveTextSourceLanguage.resolve("唔知", selection: auto, detect: detected("zh-Hant")), "yue", "shared colloquial marker beats recognizer")
    check(LiveTextSourceLanguage.resolve("我而家去 supermarket", selection: auto, detect: detected("en")), "yue", "mixed Cantonese stays contextual")
    for value in ["你", "你好", "我愛你", "我爱你", "今天晚上七點見面", "今天晚上七点见面", "中文 hello"] {
      check(LiveTextSourceLanguage.resolve(value, selection: auto, detect: detected("zh-Hant")), nil, "ambiguous Han \(value)")
    }
    check(LiveTextSourceLanguage.resolve("ok", selection: auto, detect: detected("en")), nil, "short ambiguous Latin")
    check(LiveTextSourceLanguage.resolve("long enough words", selection: auto, detect: detected("en", 0.61, 0.30)), nil, "low confidence")
    check(LiveTextSourceLanguage.resolve("long enough words", selection: auto, detect: detected("en", 0.80, 0.65)), nil, "close competing evidence")
    check(LiveTextSourceLanguage.resolve("This is longer English text", selection: auto, detect: detected("en")), "en", "strong Latin hypothesis")
    check(LiveTextSourceLanguage.resolve("こんにちは日本語です", selection: auto, detect: detected("ja")), "ja", "Japanese Kana")
    check(LiveTextSourceLanguage.resolve("こんにちは hello", selection: auto, detect: detected("ja")), nil, "mixed Kana Latin uncertainty")
    check(LiveTextSourceLanguage.resolve("Das ist ein längerer deutscher Beispielsatz mit vielen Wörtern.", selection: auto), "de", "actual local NaturalLanguage German")
    check(LiveTextSourceLanguage.resolve("This is a longer English sentence with several ordinary words.", selection: auto), "en", "actual local NaturalLanguage English")
    let opts = VoiceOutputConfiguration(cleanupEnabled: false, target: .german, register: .faithful, customLanguage: "de")
    let typed = ConversationTranslationContext(sourceLanguage: nil, isTypedText: true).prompt(for: opts, retry: false)
    let spoken = ConversationTranslationContext(sourceLanguage: nil).prompt(for: opts, retry: false)
    precondition(typed.contains("Translate this typed text") && typed.contains("do not invent a dialect") && spoken.contains("Translate one conversation turn"))
    passed += 1
    print("\(passed) actual typed source policy and prompt checks passed")
  }
}
