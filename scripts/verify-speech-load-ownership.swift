import Foundation
@main enum VerifySpeechLoadOwnership {
  static func main() {
    var count = 0
    var state = SpeechModelLoadOwnership()
    func expect(_ result: @autoclosure () -> Bool, _ label: String) {
      precondition(result(), label); count += 1
    }
    let first = state.begin(.whisperTiny)!
    expect(state.readyVariant == nil && state.pending == first, "pending never ready")
    expect(state.begin(.whisperTiny) == first, "same request coalesces")
    expect(state.begin(.whisperBase) == nil, "different pending variant refused")
    expect(state.complete(first, loaded: true), "current generation success")
    expect(state.readyVariant == .whisperTiny, "exact loaded variant")
    expect(state.complete(first, loaded: true), "same-generation waiter sees success")
    let next = state.begin(.whisperBase)!
    expect(state.readyVariant == nil && state.pending == next, "different same-engine load cannot claim old ready")
    expect(!state.complete(first, loaded: true), "stale completion rejected")
    expect(!state.complete(next, loaded: false), "failed current operation isn't ready")
    expect(state.failedVariant == .whisperBase && state.readyVariant == nil, "failure identity preserved")
    let retry = state.begin(.whisperBase)!
    expect(retry != next, "retry fresh generation")
    expect(!state.complete(next, loaded: true), "same-variant old success cannot overwrite retry")
    state.clear()
    expect(state.pending == nil && state.readyVariant == nil && state.failedVariant == nil, "unload clears claims")
    expect(!state.complete(retry, loaded: true), "late completion after unload rejected")
    let final = state.begin(.senseVoiceSmall)!
    expect(state.complete(final, loaded: true), "new model can recover")
    expect(state.readyVariant == .senseVoiceSmall && state.failedVariant == nil, "new exact model ready")
    print("\(count) runtime-identity generation assertions PASS")
  }
}
