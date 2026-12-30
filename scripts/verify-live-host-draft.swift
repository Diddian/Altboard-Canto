import Foundation
@main enum VerifyLiveHostDraft {
  static func main() {
    var draft = LiveHostDraft(token: "t")
    precondition(draft.suffix(for: "first", token: "wrong") == nil)
    precondition(draft.suffix(for: "first", token: "t") == "first")
    draft.confirm("first", token: "t")
    precondition(draft.suffix(for: "first", token: "t") == "")
    precondition(draft.suffix(for: "first second", token: "t") == " second")
    precondition(draft.suffix(for: "changed first", token: "t") == nil)
    draft.confirm("changed first", token: "t")
    precondition(draft.source == "first")
    let long = "first second " + String(repeating: "long ", count: 100)
    precondition(draft.suffix(for: long, token: "t") == String(long.dropFirst(5)))
    draft.confirm(long, token: "t")
    precondition(draft.suffix(for: long, token: "t") == "")
    precondition(draft.suffix(for: long + "end", token: "t") == "end")
    precondition(draft.suffix(for: "different final", token: "t") == nil)
    let id = UUID(), epoch = UUID()
    let focus = DictationRequestPolicy.Focus(document: id, epoch: epoch, before: "a", after: nil)
    precondition(focus.appending("b").matches(.init(document: id, epoch: epoch, before: "ab", after: nil)))
    precondition(!focus.appending("b").matches(.init(document: id, epoch: UUID(), before: "ab", after: nil)))
    precondition(!focus.appending("b").matches(.init(document: id, epoch: epoch, before: "ax", after: nil)))
    print("13/13 stable segment/caret checks")
  }
}
