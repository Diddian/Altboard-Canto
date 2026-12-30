import Foundation
func check(_ value: @autoclosure () -> Bool, _ label: String) {
  guard value() else { fatalError(label) }; print("PASS \(label)")
}
let policy = LiveCantoneseSafety.canReplaceComposition
check(policy("nei5", "你", "hello nei5", nil), "tone-qualified ordinary composition")
check(policy("Nei5", "你", "hello Nei5", ""), "case-preserving exact captured suffix")
check(!policy("nei5", "你", "hello Nei5", nil), "raw suffix case mismatch rejected")
check(!policy("nei5", "你", "hello nei4", nil), "stale tone/context rejected")
check(!policy("nei5", "你", nil, nil), "unavailable context rejected")
check(!policy("nei5", "你", "hello nei5", "selected"), "active selection rejected")
check(!policy(" ", "你", " ", nil), "nonphonetic rejected")
check(!policy("123", "你", "123", nil), "numeric-only composition rejected")
check(!policy("nei7", "你", "nei7", nil), "invalid Cantonese tone rejected")
check(!policy("nei5", "", "nei5", nil), "empty replacement rejected")
check(!policy("nei5", "你\n", "nei5", nil), "control replacement rejected")
let d = Date(timeIntervalSince1970:0)
let denied = FieldCaptureSession.deniedStartReport(verificationUnknown: true, untaggedOrdinary: true, date:d)!
check(denied.events.isEmpty && denied.reason == .verificationUnavailable, "unknown ordinary field reason-only report")
let encoded = try FieldCaptureSession.encoded(denied)
let object = try JSONSerialization.jsonObject(with: encoded) as! [String:Any]
check(Set(object.keys)==Set(["schemaVersion","started","reason","events"]), "no host metadata in refusal")
check((object["events"] as? [Any])?.isEmpty == true, "zero snapshots in refusal")
check(FieldCaptureSession.deniedStartReport(verificationUnknown:false,untaggedOrdinary:true,date:d) == nil,"known security refusal never creates report")
check(FieldCaptureSession.deniedStartReport(verificationUnknown:true,untaggedOrdinary:false,date:d) == nil,"tagged/specialized refusal never creates report")
var reads=0
check(!SentenceCapitalization.shouldUseHostUppercase(mode:.sentences,contextAllowed:false,hostHasText:false,otherContextHasText:{reads+=1;return false},context:{reads+=1;return ""}),"denied capitalization returns no shift")
check(reads==0,"denied capitalization no text reads")
