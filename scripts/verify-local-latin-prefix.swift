import Foundation
@main enum LocalLatinPrefixSmoke {
 static func main() {
  let a = LocalLatinOwner(document: UUID(), epoch: UUID())
  let b = LocalLatinOwner(document: a.document, epoch: UUID())
  let c = LocalLatinOwner(document: UUID(), epoch: a.epoch)
  var checks = 0
  func expect(_ value: @autoclosure () -> Bool) { precondition(value()); checks += 1 }
  let first = LocalLatinPrefix.appending("H", to: nil, owner: a)!
  let second = LocalLatinPrefix.appending("e", to: first, owner: a)!
  expect(second.text == "He")
  expect(second.suffix(for: "Hello", currentOwner: a) == "llo")
  expect(second.suffix(for: "hello", currentOwner: a) == nil)
  expect(second.suffix(for: "He", currentOwner: a) == nil)
  expect(second.suffix(for: "Help", currentOwner: b) == nil)
  expect(second.suffix(for: "Help", currentOwner: c) == nil)
  expect(second.suffix(for: "He\n", currentOwner: a) == nil)
  expect(second.suffix(for: "He🔒", currentOwner: a) == nil)
  expect(LocalLatinPrefix.appending(" ", to: second, owner: a) == nil)
  expect(LocalLatinPrefix.appending("é", to: second, owner: a) == nil)
  expect(LocalLatinPrefix.appending("x", to: second, owner: b)?.text == "x")
  expect(LocalLatinPrefix.appending("x", to: .init(text: String(repeating: "a", count: 32), owner: a), owner: a) == nil)
  expect(second.suffix(for: "He" + String(repeating: "a", count: 35), currentOwner: a) == nil)
  for hint in [KeyboardInteractionPolicy.FieldHint.none,.username,.oneTimeCode,.protected] {
   for verified in [false,true] { for ordinary in [false,true] { for content in [false,true] { for composer in [false,true] { for send in [false,true] { for autofill in [false,true] {
    let allowed = KeyboardInteractionPolicy.allowsLocalLatinCompletion(verifiedNonSecure: verified,
      ordinaryKeyboard: ordinary, ordinaryContent: content, composerReturn: composer,
      sendsMessage: send, autoFillBar: autofill, hint: hint)
    let safeHint: Bool
    switch hint { case .none: safeHint = true; case .username: safeHint = send; default: safeHint = false }
    expect(allowed == (verified && ordinary && content && composer && !autofill && safeHint))
   }}}}}}
  }
  expect(!KeyboardInteractionPolicy.HostSuggestionAccess(manual:false,explicitLatin:true,autoFillBar:false,taggedField:true).canProbeContext)
  expect(KeyboardInteractionPolicy.HostSuggestionAccess(manual:true,explicitLatin:true,autoFillBar:false,taggedField:false).canProbeContext)
  expect(ChineseInputMode.phonetic.next == .quick)
  expect(ChineseInputMode.quick.next == .cangjie)
  expect(ChineseInputMode.cangjie.next == .stroke)
  expect(ChineseInputMode.stroke.next == .phonetic)
  print("PASS \(checks) local-prefix and field-policy assertions")
 }
}
