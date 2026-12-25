import Foundation

@main
struct PersonalCantoneseSpellingRegression {
  static func main() {
    typealias Store = CantonesePersonalSpelling
    var passed = 0
    func expect(_ condition: @autoclosure () -> Bool, _ why: String) {
      precondition(condition(), why); passed += 1
    }
    let suite = "TestPersonalCantoneseSpelling." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let immediate = Store.make(spelling: "JIT", text: "即", canonical: "zik1")!
    let moment = Store.make(spelling: "HAAK", text: "刻", canonical: "hak1")!
    let phrase = Store.make(spelling: "JIT HAAK", text: "即刻", canonical: "zik1 hak1")!
    expect(immediate.spelling == "jit", "case normalization")
    expect(moment.spelling == "haak", "do not invent pronunciation")
    expect(phrase.spelling == "jithaak", "explicit phrase alias")
    expect(Store.normalized("HAK1") == "hak1" && Store.normalized("HAK2") == "hak2", "tone retained exactly")
    for invalid in ["", "FF", "GG", "f f", "G G", "2hak", "hak7", "hak12", "hak-", "hāk", "刻", String(repeating: "a", count: 49)] {
      expect(Store.normalized(invalid) == nil, "reject invalid or reserved alias: \(invalid)")
    }
    expect(Store.make(spelling: "jit", text: "即", canonical: "jik") == nil, "canonical must contain real tone")
    expect(Store.make(spelling: "jit", text: "即刻", canonical: "zik1") == nil, "no invented phrase pronunciation")
    expect(Store.make(spelling: "jit", text: "AB", canonical: "zik1 hak1") == nil, "Chinese candidates only")
    expect(Store.make(spelling: "jit", text: "即", canonical: "zik1", scope: "en") == nil, "no English method")
    expect(Store.read(defaults: defaults) == .empty, "migrate missing records without writes")
    Store.observe(immediate, defaults: defaults)
    expect(Store.read(defaults: defaults).matches("jit").isEmpty, "observed choice never becomes a candidate")
    expect(Store.read(defaults: defaults).priorSpellings(text: "即", canonical: "zik1") == ["jit"], "observed spelling labeled as evidence")
    expect(Store.read(defaults: defaults).priorSpellings(text: "刻", canonical: "hak1").isEmpty, "no cross-character inference")
    expect(Store.save(immediate, defaults: defaults), "explicit confirmation saves")
    expect(Store.save(moment, defaults: defaults) && Store.save(phrase, defaults: defaults), "generic multiple independent aliases")
    expect(Store.read(defaults: defaults).matches("HAAK") == [moment], "saved alias is found despite capitalization")
    expect(Store.read(defaults: defaults).matches("haak1").isEmpty, "tone-specific and toneless aliases do not collide")
    expect(Store.read(defaults: defaults).matches("haak", scope: "yue.quick").isEmpty, "shape method isolated")
    expect(Store.read(defaults: defaults).matches("jit haak") == [phrase], "phrase retained")
    expect(Store.save(moment, defaults: defaults), "idempotent save")
    expect(Store.read(defaults: defaults).aliases.count == 3, "no duplicates")
    let reopened = UserDefaults(suiteName: suite)!
    expect(Store.read(defaults: reopened).matches("jit") == [immediate], "reopen retains exact saved alias")
    let revised = Store.make(spelling: "HAK", text: "刻", canonical: "hak1")!
    expect(Store.save(revised, replacing: moment, defaults: defaults), "revision confirmed")
    expect(Store.read(defaults: defaults).matches("haak").isEmpty, "old spelling removed")
    expect(Store.read(defaults: defaults).matches("hak") == [revised], "new spelling exact")
    expect(!Store.save(moment, replacing: moment, defaults: defaults), "stale revision rejected")
    expect(Store.remove(revised, defaults: defaults), "delete alias")
    expect(Store.read(defaults: defaults).matches("hak").isEmpty, "deletion visible immediately")
    expect(!Store.remove(revised, defaults: defaults), "stale deletion rejected")
    Store.clearObserved(defaults: defaults)
    expect(Store.read(defaults: defaults).observed.isEmpty, "learned reset removes evidence")
    expect(Store.read(defaults: defaults).aliases.count == 2, "learned reset preserves explicit vocabulary")
    for i in 0..<Store.maximum - 2 {
      let code = "a" + String(repeating: "b", count: i / 26) + String(UnicodeScalar(97 + i % 26)!) + "c"
      expect(Store.save(Store.make(spelling: code, text: "刻", canonical: "hak1")!, defaults: defaults), "bounded insertion \(i)")
    }
    expect(Store.read(defaults: defaults).aliases.count == Store.maximum, "limit reached")
    expect(!Store.save(revised, defaults: defaults), "no silent eviction")
    expect(Store.read(defaults: defaults).matches("jit") == [immediate], "existing alias survives full store")
    let data = defaults.data(forKey: Store.storageKey)!
    let corrupted = Data("{\"schemaVersion\":7,\"aliases\":[],\"observed\":[]}".utf8)
    defaults.set(corrupted, forKey: Store.storageKey)
    expect(Store.read(defaults: defaults) == .empty && !Store.save(moment, defaults: defaults), "unknown future schema fails closed")
    expect(defaults.data(forKey: Store.storageKey) == corrupted, "unknown data not overwritten")
    defaults.set(data, forKey: Store.storageKey)
    expect(Store.read(defaults: reopened).aliases.count == Store.maximum, "restore and reopen exact prior data")
    let synthetic = PersonalVocabularyExport.SpellingEntry(scope: Store.scope, spelling: "jit", text: "即", canonical: "zik1", confirmed: true)
    let exported = try! PersonalVocabularyExport.encode(cantonese: [:], latin: [:], romanization: [:], personalSpellings: [synthetic])
    let json = try! JSONSerialization.jsonObject(with: exported) as! [String: Any]
    let aliases = json["personalCantoneseSpellings"] as! [[String: Any]]
    expect(aliases.count == 1 && aliases[0]["spelling"] as? String == "jit" && aliases[0]["confirmed"] as? Bool == true, "user-initiated export includes alias and confirmation")
    print("\(passed) personal Cantonese spelling assertions passed")
  }
}
