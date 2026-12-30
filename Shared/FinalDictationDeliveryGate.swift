import Foundation

/// Preserve a completed delivery until an exact, distinct caret receipt is observed.
/// The result-level claim must be durable and exclusive, including across relaunch.
enum FinalDictationDeliveryGate {
  enum Outcome: Equatable { case confirmed, uncertain, notAttempted }

  static func attempt<Receipt: Equatable>(before: Receipt, expected: Receipt,
                      claim: () -> Bool, write: () -> Void,
                      verify: () -> Receipt?, acknowledge: () -> Bool) -> Outcome {
    // Unchanged bounded fingerprint cannot prove a mutation. Keep the saved result.
    guard expected != before else { return .notAttempted }
    guard claim() else { return .uncertain }
    write()
    guard verify() == expected else { return .uncertain }
    return acknowledge() ? .confirmed : .uncertain
  }
}
