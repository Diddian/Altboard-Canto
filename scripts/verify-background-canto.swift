import Foundation
// Only platform adapters; dictionary, ranking, learning, segmentation unchanged.
enum AppGroup { static let identifier = "altcanto.mixed.synthetic.20261230" }
enum DiagnosticLog { static func write(_ message:String) {} }
enum FeatureDiagnostics { enum Feature {case cantonesePronunciation}; enum State {case unavailable,ready,slow,selected}; static func record(_ f:Feature,_ s:State,durationMs:Int?=nil) {} }

enum SharedKey { static let keyboardRomanizationScheme = "keyboardRomanizationScheme" }
import Foundation
@main struct Background {
 @MainActor static func main() async {
   let d = JyutpingDictionary.shared
   let expected = d.candidates(for:"heunggongjan",limit:12)
   let worker = BackgroundCantoneseLookup.shared
   let result = await worker.lookup(prefix:"heunggongjan",sentence:nil,limit:12,recognizedLatin:["ideal"])
   let phrase = await worker.sentenceCandidates(for:"ngo gor ideal hai",recognizedLatin:["ideal"])
   precondition(result?.ranked == expected)
   precondition(phrase?.contains{ $0.text.contains(" ideal ") } == true)
   print("PASS background reader matches foreground exact list and mixed English")
   let old = Task { await worker.lookup(prefix:"Waaaaaaaaaaaaaaa",sentence:"gummmmmm ah???",limit:12,recognizedLatin:[]) }
   old.cancel()
   let cancelled = await old.value
   precondition(cancelled == nil)
   let current = await worker.lookup(prefix:"diuuuu",sentence:nil,limit:12,recognizedLatin:[])
   precondition(current?.ranked.first?.text == "屌")
   precondition(current?.ranked.allSatisfy(\.requiresSelection) == true)
   print("PASS cancellation and later request, tap-only")
 }
}
