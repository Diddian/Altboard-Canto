import Foundation

@main struct VerifyCustomLatinDurability {
  static func main() {
    typealias L = ConfirmedChoiceLearning
    typealias D = LatinSwipeDecoder
    let suite = "AltCanto.CustomLatinDurability." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var pass = 0, fail = 0
    func expect(_ value: @autoclosure () -> Bool, _ title: String) {
      if value() { pass += 1 } else { fail += 1; print("FAIL: " + title) }
    }
    func learn(_ id: String) {
      #if BASELINE
      let previous = L.latinCounts(defaults: defaults)
      #else
      let previous = L.learnedLatinCounts(defaults: defaults)
      #endif
      defaults.set(L.increment(id, in: previous, trimAt: 900, retain: 500), forKey: L.latinKey)
    }
    func save(_ id: String) -> Bool {
      #if BASELINE
      // Actual prior rememberCustom used only the ordinary frequency write.
      learn(id)
      return true
      #else
      guard L.saveCustomLatinWord(id, defaults: defaults) else { return false }
      learn(id)
      return true
      #endif
    }
    let custom = "en|whatchu", ordinary = "en|ordinary"
    expect(save(custom), "explicit confirmed custom save")
    defaults.set([custom: 1, ordinary: 1, "en|hello": 4094], forKey: L.latinKey)
    learn("en|next")
    expect(L.latinCounts(defaults: defaults)[custom] == 1, "explicit word survives exact age threshold")
    expect(L.latinCounts(defaults: defaults)[ordinary] == nil, "ordinary unpinned evidence ages normally")
    let reopened = UserDefaults(suiteName: suite)!
    expect(L.latinCounts(defaults: reopened)[custom] == 1, "explicit word survives reopening store")
    let entries = L.latinCounts(defaults: reopened)
    let words = entries.compactMap { key, count -> (String, Int)? in
      let parts = key.split(separator: "|", maxSplits: 1)
      guard parts.count == 2, parts[0] == "en" else { return nil }
      return (String(parts[1]), count)
    }
    let surface = Dictionary(uniqueKeysWithValues: words)
    let centers = D.centers(arrangement: .qwerty, fullWidth: 440)
    let path = "whatchu".compactMap { centers[String($0)] }
    let candidates = D.learnedWords(for: path, arrangement: .qwerty, fullWidth: 440, counts: surface)
    expect(candidates.contains("whatchu"), "actual swipe engine sees durable custom word")
    expect(D.rank(path: path, arrangement: .qwerty, fullWidth: 440, words: candidates).first == "whatchu",
           "actual swipe rank preserves exact custom word after aging")
    var capped = [custom: 1]
    for i in 0..<899 { capped["en|synthetic\(i)"] = 2 }
    defaults.set(capped, forKey: L.latinKey)
    learn("en|new")
    expect(L.latinCounts(defaults: defaults)[custom] == 1, "custom word survives exact 900-entry trim")
    expect(L.latinCounts(defaults: defaults).count <= 501, "ordinary evidence remains bounded")
    let listed = L.words(defaults: defaults, cantoneseKey: "test.cantonese")
    expect(listed.filter { $0.id == custom }.count == 1, "existing learning settings list exact custom word once")
    let hidden = L.HiddenWords.setHidden(true, word: "whatchu", defaults: defaults)
    expect(hidden && !L.HiddenWords(defaults: defaults).allows("whatchu"), "existing Hide applies to custom word")
    expect(L.HiddenWords.setHidden(false, word: "whatchu", defaults: defaults), "existing Show restores visibility")
    if let row = listed.first(where: { $0.id == custom }) {
      expect(L.forget(row, defaults: defaults, cantoneseKey: "test.cantonese"), "existing Forget removes custom word")
    } else { expect(false, "existing Forget can locate custom word") }
    expect(L.latinCounts(defaults: reopened)[custom] == nil, "forgotten custom word stays absent after reopen")
    #if !BASELINE
    expect(L.saveCustomLatinWord("und|newword", defaults: defaults), "ambiguous language explicit save")
    expect(!L.saveCustomLatinWord("en|wrong word", defaults: defaults), "phrase rejected")
    expect(!L.saveCustomLatinWord("en|word2", defaults: defaults), "numeric word rejected")
    expect(!L.saveCustomLatinWord("EN|word", defaults: defaults), "invalid language code rejected")
    expect(!L.saveCustomLatinWord("en|Word", defaults: defaults), "noncanonical ID rejected")
    expect(!L.saveCustomLatinWord("en|word", defaults: nil), "missing authorized store rejected")
    for i in 0..<L.customLatinLimit - 1 {
      let word = "a" + String(UnicodeScalar(97 + i / 26)!) + String(UnicodeScalar(97 + i % 26)!) + "word"
      expect(L.saveCustomLatinWord("en|" + word, defaults: defaults), "bounded explicit pin")
    }
    expect(L.customLatinWords(defaults: reopened).count == L.customLatinLimit, "capacity exact")
    expect(!L.saveCustomLatinWord("en|overflow", defaults: defaults), "reject full store without silent eviction")
    expect(L.customLatinWords(defaults: reopened).contains("und|newword"), "prior confirmed word remains")
    expect(L.saveCustomLatinWord("und|newword", defaults: defaults), "duplicate at cap idempotent")
    defaults.removeObject(forKey: L.customLatinKey); defaults.removeObject(forKey: L.latinKey)
    expect(L.latinCounts(defaults: reopened).isEmpty, "explicit reset removes both stores")
    #endif
    print("Explicit custom Latin durability: \(pass) passed, \(fail) failed")
    if fail > 0 { exit(1) }
  }
}
