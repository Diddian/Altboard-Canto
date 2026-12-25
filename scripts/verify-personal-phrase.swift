import Foundation
@main struct Verify {
 @MainActor static func main() {
  typealias Store = CantonesePersonalSpelling
  var pass=0, fail=0
  func check(_ condition: @autoclosure ()->Bool,_ name:String) { if condition() {pass+=1} else {fail+=1;print("FAIL \(name)")} }
  let suite="SyntheticPersonalPhrase."+UUID().uuidString; let defaults=UserDefaults(suiteName:suite)!
  defer {defaults.removePersistentDomain(forName:suite)}
  let url=URL(fileURLWithPath:CommandLine.arguments[1]);let dictionary=JyutpingDictionary(fixtureURL:url, fixtureDefaults:defaults)
  check(dictionary.isAvailable,"actual dictionary opens")
  let alias=Store.make(spelling:"haak1",text:"刻",canonical:"hak1")!;check(Store.save(alias,defaults:defaults),"save explicit tone alias")
  check(Store.read(defaults:defaults).matches("HAAK") == [alias],"toneless spelling retrieves saved explicit tone")
  check(Store.read(defaults:defaults).matches("haak2").isEmpty,"wrong explicit tone rejected")
  for code in ["Haak","HAAK1"] {check(dictionary.candidates(for:code).first?.text=="刻","single saved alias \(code)")}
  for code in ["Jikhaak","zikhaak","JIK HAAK","zik1haak","zik1haak1","jik1haak1","jikhaak1"] {
    let candidates=dictionary.candidates(for:code,limit:12)
    check(candidates.first?.text=="即刻" && candidates.first?.requiresSelection==true,"first visible personal phrase \(code): \(candidates.prefix(3))")
    check(candidates.filter{$0.text=="即刻"}.count==1,"dedup \(code)")
  }
  check(!dictionary.candidates(for:"zik2haak1").contains{$0.text=="即刻" && $0.requiresSelection},"wrong prior tone does not create alias phrase")
  check(!dictionary.candidates(for:"jikhaak2").contains{$0.text=="即刻" && $0.requiresSelection},"wrong suffix tone does not create alias phrase")
  let other=Store.make(spelling:"nay5",text:"你",canonical:"nei5")!;check(Store.save(other,defaults:defaults),"second unrelated saved alias")
  let extra=Store.make(spelling:"how2",text:"好",canonical:"hou2")!;check(Store.save(extra,defaults:defaults),"second component")
  for code in ["nayhow","NAY HOW","nay5how2","nayhou","neihow"] {let values=dictionary.candidates(for:code);check(values.first?.text=="你好" && values.first?.requiresSelection==true,"generalized real indexed phrase \(code): \(values.prefix(2))")}
  let reopened=JyutpingDictionary(fixtureURL:url,fixtureDefaults:UserDefaults(suiteName:suite)!)
  check(reopened.candidates(for:"Jikhaak").first?.text=="即刻","new dictionary reopens persisted component")
  check(Store.remove(alias,defaults:defaults),"remove saved alias")
  check(!dictionary.candidates(for:"Jikhaak").contains{$0.text=="即刻" && $0.requiresSelection},"cache invalidates removal")
  check(dictionary.candidates(for:"zikhak").contains{$0.text=="即刻" && !$0.requiresSelection},"canonical phrase survives alias removal")
  check(dictionary.candidates(for:"FF").allSatisfy{!$0.requiresSelection},"English acronym not a personal alias")
  #if !BASELINE
  var entries=[Store.Entry](); for i in 0..<900 {let a=String(UnicodeScalar(97+i/676)!);let b=String(UnicodeScalar(97+(i/26)%26)!);let c=String(UnicodeScalar(97+i%26)!);entries.append(Store.make(spelling:"q"+a+b+c,text:"刻",canonical:"hak1")!)}
  entries.append(alias);let index=Store.PhraseIndex(entries);let start=ProcessInfo.processInfo.systemUptime
  for _ in 0..<100 {check(index.rewrites("zikhaak").contains("zikhak"),"bounded indexed rewrite on synthetic901 aliases");check(index.validates("zikhaak",text:"即刻",canonical:"zik1 hak1"),"validated alias aligns exact word")}
  print("Synthetic 901-alias rewrite + validation average \((ProcessInfo.processInfo.systemUptime-start)*10) ms")
  #endif
  print("Actual indexed dictionary \(pass) pass, \(fail) fail");if fail != 0 {exit(1)}
 }
}
