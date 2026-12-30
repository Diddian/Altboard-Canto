import Foundation
@main enum VerifyTypingIdentities {
  static func main() {
    var count = 0
    func expect(_ outcome: @autoclosure () -> Bool, _ label: String) {
      precondition(outcome(), label); count += 1
    }
    let source = ["yue-HK","en-GB","en-US","de-DE","zh-Hant","zh-Hans","vi","el"]
    let ids = LanguagePriority.typingIdentifiers(source)
    expect(ids == ["yue-hk","en-gb","en-us","de-de","zh-hant","zh-hans","vi","el"], "exact region/script identifiers")
    expect(LanguagePriority.typingCodes(ids) == ["yue","en","de","zh","vi","el"], "existing family projection unchanged")
    expect(LanguagePriority.typingIdentifiers(["ZH-HK","zh-hant-HK","cmn-Hant","EN_us","en-US","und","invalid!", "de-12"]) == ["yue-hk","zh-hant","en-us"], "legacy aliases and invalid IDs")
    expect(LanguagePriority.typingIdentifiers(["yue","en","de"]) == ["yue","en","de"], "do not invent region for legacy")
    expect(LanguagePriority.latinCodesForMixedEvidence(source, exactChinese: true).isEmpty, "Canto-first exact preserves priority")
    expect(LanguagePriority.latinIdentifiersForMixedEvidence(["en-GB","de-DE","yue-hk","en-US"], exactChinese:true) == ["en-gb","de-de"], "locale-aware earlier-language eligibility")
    let available = ["en_US","en_GB","de_DE","fr_FR"]
    let exact = LatinWordSuggestionPolicy.checkerLocales(preferred: ["en-gb","de-de","en-us"], available: available)
    expect(exact.map(\.identifier) == ["en_GB","de_DE","en_US"], "exact installed regional dictionaries in order")
    expect(LatinWordSuggestionPolicy.checkerLocales(preferred: ["en-gb","en"], available: available).map(\.identifier) == ["en_GB"], "same-family generic does not override exact")
    expect(LatinWordSuggestionPolicy.checkerLocales(preferred: ["fr-ca","en-gb"], available: available).map(\.identifier) == ["fr_FR","en_GB"], "unavailable locale keeps family fallback explicit")
    expect(LanguagePriority.moving(ids, offsets: [1], to: 0).first == "en-gb", "stable exact-ID reorder")
    expect(KeyboardSetupPolicy.capability(for:"yue-hk") == .cantoneseMethods, "Cantonese four real methods")
    expect(KeyboardSetupPolicy.capability(for:"zh-hant") == .voiceOutputOnly && KeyboardSetupPolicy.capability(for:"zh-hans") == .voiceOutputOnly, "Mandarin scripts not fake typing")
    expect(KeyboardSetupPolicy.capability(for:"ru") == .deviceDictionary, "device dictionary not native script layout")
    expect(KeyboardSetupPolicy.capability(for:"en-gb") == .latinKeyboard && KeyboardSetupPolicy.capability(for:"de-de") == .latinKeyboard, "existing English/German layouts")
    print("\(count) typing identity / capability assertions PASS")
  }
}
