import Foundation

// Emit only synthetic policy flags and observations, never a real host or field.
@main struct VerifyHostTrace {
  static func main() {
    typealias Access = KeyboardInteractionPolicy.HostSuggestionAccess
    func bit(_ n: Int, _ b: Int) -> Bool { n & (1 << b) != 0 }
    func access(_ n: Int) -> Access {
      .init(manual: bit(n,0), explicitLatin: bit(n,1), autoFillBar: bit(n,2), taggedField: bit(n,3))
    }
    func b(_ value: Bool) -> Int { value ? 1 : 0 }
    for i in 0..<16 {
      print("probe\t\(i)\t\(b(access(i).canProbeContext))")
      for j in 0..<16 {
        for v in [false,true] {
          print("adopt\t\(i)\t\(j)\t\(b(v))\t\(b(access(i).canAdopt(access(j), verifiedNonSecure:v)))")
        }
      }
    }
    #if !APPSTORE
    for n in 0..<64 {
      var reads = 0
      let outcome = KeyboardFieldDiagnosticContext.capture(cachedAllowed:bit(n,0),cachedHint:bit(n,1),liveAllowed:bit(n,2),liveHint:bit(n,3),verifiedNonSecure:bit(n,4),securityKnown:bit(n,5)) {
        reads += 1
        return (false,true,false)
      }
      print("read\t\(n)\t\(reads)\t\(b(outcome.hiddenLines == nil))")
    }
    #endif
  }
}
