import Foundation
import ObjectiveC

enum KeyboardDocumentIdentifier {
  static func read(from proxy: NSObjectProtocol) -> UUID? {
    let selector = NSSelectorFromString("documentIdentifier")
    guard proxy.responds(to: selector),
          let object = proxy.perform(selector)?.takeUnretainedValue(),
          let objcIdentifier = object as? NSUUID else {
      return nil
    }
    return UUID(uuidString: objcIdentifier.uuidString)
  }

  static func isSameOrUnavailable(current: UUID?, previous: UUID?) -> Bool {
    current == nil || current == previous
  }
}
