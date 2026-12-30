import Foundation
@main struct Verify { static func main() {
let P = LatinWordSuggestionPolicy.self
let cases:[(String,Bool)] = [
 ("Tiếng whole word",P.trailingWord(in:"Tiếng") == "Tiếng"),
 ("decomposed whole word",P.trailingWord(in:"Tie\u{302}\u{301}ng") == "Tie\u{302}\u{301}ng"),
 ("reject destructive suffix",!P.canReplaceExplicitWord("ng",before:"Tiếng",after:nil,selection:nil)),
 ("reject adjacent Greek alphabet",!P.canReplaceExplicitWord("ng",before:"Ωng",after:nil,selection:nil)),
 ("preserve adjacent Chinese",P.canReplaceExplicitWord("ng",before:"係ng",after:"嗎",selection:nil)),
 ("reject active selection",!P.canReplaceExplicitWord("Tiếng",before:"Tiếng",after:nil,selection:"x")),
 ("reject right continuation",!P.canReplaceExplicitWord("ng",before:"ng",after:"ế",selection:nil)),
 ("exclude math sign",!P.isLatinLetter("×")),
 ("automatic replacement rejects adjacent accented right",!P.canAutomaticallyReplace("test",before:"test",after:"ế",selection:nil)),
 ("automatic replacement rejects non-Han continuation",!P.canAutomaticallyReplace("test",before:"test",after:"Ω",selection:nil)),
 ("automatic replacement retains Canto boundary",P.canAutomaticallyReplace("test",before:"係test",after:"嗎",selection:nil)),
 ("German remains whole",P.trailingWord(in:"für schön") == "schön"),
 ("preserve Vietnamese exact code units",P.trailingWord(in:"Tiếng")?.unicodeScalars.map(\.value) == "Tiếng".unicodeScalars.map(\.value))]
for (name,ok) in cases { print("\(ok ? "PASS" : "FAIL") \(name)") }; print("\(cases.filter{$0.1}.count)/\(cases.count)"); if cases.contains(where:{!$0.1}) { exit(1) }
}}
