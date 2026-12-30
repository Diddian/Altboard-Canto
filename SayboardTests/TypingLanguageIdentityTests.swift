import Foundation
import Testing
@testable import Sayboard

@Suite("Typing language identifiers and speech independence")
struct TypingLanguageIdentityTests {
  @Test func preservesExactIdentifiersInExistingAppGroupKey() throws {
    let name = "app.sayboard.tests.typing.identity." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(["yue", "en", "de"], forKey: SharedKey.preferredTypingLanguages)
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.preferredTypingLanguageIdentifiers == ["yue", "en", "de"])
    settings.preferredTypingLanguageIdentifiers = ["yue-HK", "en-GB", "en-US", "zh-Hant", "zh-Hans"]
    let exact = ["yue-hk", "en-gb", "en-us", "zh-hant", "zh-hans"]
    #expect(defaults.stringArray(forKey: SharedKey.preferredTypingLanguages) == exact)
    #expect(settings.preferredTypingLanguages == ["yue", "en", "zh"])
    settings.preferredSpokenLanguages = ["de"]
    #expect(settings.preferredTypingLanguageIdentifiers == exact)
    #expect(settings.preferredSpokenLanguages == ["de"])
  }
}
