import Foundation

@main
enum VerifyVoiceOutputSelection {
  private struct Selection: Equatable {
    let target: String
    let register: String
  }

  static func main() {
    let defaults = ["yue", "en", "de", "zh", "zh-hans"]
    let inputs: [[String]] = [[], ["yue"], ["tr", "de"], ["en", "fr"]]
    for input in inputs {
      let codes = VoiceOutputSelectionPolicy.outputCodes(
        preferred: input, defaults: defaults, saved: "JA"
      )
      precondition(codes.contains("en") && codes.contains("ja"))
      precondition(codes.starts(with: input) && Set(codes).count == codes.count)
    }
    precondition(VoiceOutputSelectionPolicy.outputCodes(
      preferred: ["fr"], defaults: defaults, saved: "FR"
    ) == ["fr"] + defaults)
    var draft = VoiceOutputSelectionPolicy.Draft()
    precondition(draft.update(bytes: [0xE4, 0xBD], now: 1) == nil)
    precondition(draft.update(bytes: Array("你好".utf8), now: 1) == "你好")
    precondition(draft.update(bytes: Array("你好啊".utf8), now: 1.1) == nil)
    precondition(draft.update(bytes: Array("你好啊".utf8), now: 1.3) == "你好啊")
    precondition(draft.update(bytes: Array("<think>draft".utf8), now: 2) == nil)
    let long = String(repeating: "a", count: 300) + "b"
    precondition(draft.update(bytes: Array(long.utf8), now: 3) == String(long.suffix(240)))
    let spoken = Selection(target: "original", register: "faithful")
    let german = Selection(target: "german", register: "faithful")
    let english = Selection(target: "english", register: "faithful")
    let formalGerman = Selection(target: "german", register: "formal")
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: german, current: german, attempt: 1) == .deliver)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: spoken, current: german, attempt: 1) == .retry)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: german, current: spoken, attempt: 1) == .retry)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: german, current: english, attempt: 2) == .retry)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: german, current: formalGerman, attempt: 2) == .retry)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: german, current: english, attempt: 3) == .reject)
    precondition(VoiceOutputSelectionPolicy.decide(
      processed: english, current: english, attempt: 3) == .deliver)
    print("Late voice output selection and stale-translation rejection passed")
  }
}
