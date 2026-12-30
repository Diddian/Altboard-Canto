import UIKit

extension KeyboardViewController {
  func moveCursorVertically(_ steps: Int) {
    guard steps != 0 else { return }
    guard self.allowsCurrentAIHostContext() else { self.resetCursorVerticalState(); return }
    guard let document = self.availableDocumentIdentifier() else {
      self.resetCursorVerticalState()
      return
    }
    if self.cursorPreferredDocumentID != document {
      self.resetCursorVerticalState()
    }
    let direction = steps < 0 ? -1 : 1
    for _ in 0..<min(6, steps.magnitude) {
      // The host can replace its proxy or restrict context between movements.
      guard self.allowsCurrentAIHostContext(), self.availableDocumentIdentifier() == document else {
        self.resetCursorVerticalState()
        break
      }
      let proxy = self.textDocumentProxy
      guard let movement = CursorLineNavigation.move(
        direction: direction,
        before: proxy.documentContextBeforeInput,
        after: proxy.documentContextAfterInput,
        preferredColumn: self.cursorPreferredColumn
      ), movement.characterOffset != 0 else { break }
      proxy.adjustTextPosition(byCharacterOffset: movement.characterOffset)
      self.cursorPreferredColumn = movement.preferredColumn
      self.cursorPreferredDocumentID = document
    }
  }

  func resetCursorVerticalState() {
    self.cursorPreferredColumn = nil
    self.cursorPreferredDocumentID = nil
  }
}
