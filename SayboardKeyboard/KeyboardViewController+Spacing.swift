
import UIKit

extension KeyboardViewController {

  @discardableResult
  func insertSpacedText(_ text: String) -> (leading: String, trailing: String) {
    let proxy = textDocumentProxy
    let isAddressField = proxy.keyboardType == .URL || proxy.keyboardType == .emailAddress
    let separators = DictationSpacing.separators(
      for: text,
      before: proxy.documentContextBeforeInput,
      after: proxy.documentContextAfterInput,
      isAddressField: isAddressField,
    )
    proxy.insertText(separators.leading + text + separators.trailing)
    self.previousSpaceTap = nil
    return separators
  }

  func insertSpace() {
    let proxy = textDocumentProxy
    // A real Space tap remains usable even when the host will not permit
    // contextual editing. Never try to infer the field contents in this case.
    guard self.allowsCurrentAIHostContext(), let document = self.availableDocumentIdentifier() else {
      self.previousSpaceTap = nil
      proxy.insertText(" ")
      return
    }
    let uptime = ProcessInfo.processInfo.systemUptime
    let before = proxy.documentContextBeforeInput
    let after = proxy.documentContextAfterInput
    if
      SharedSettings().periodShortcutEnabled,
      proxy.selectedText?.isEmpty ?? true,
      let replacement = PeriodShortcut.replacement(
        before: before,
        after: after,
        uptime: uptime,
        previousTap: self.previousSpaceTap?.documentIdentifier == document ? self.previousSpaceTap : nil,
      )
    {
      proxy.deleteBackward()
      proxy.insertText(replacement)
      self.previousSpaceTap = nil
    } else {
      proxy.insertText(" ")
      self.previousSpaceTap = PeriodShortcut.Tap(
        uptime: uptime,
        before: before.map { String($0.suffix(16)) },
        after: after.map { String($0.prefix(16)) },
        documentIdentifier: document
      )
    }
  }
}
