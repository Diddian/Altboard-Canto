/// The idle keyboard illustration never advertises recovery UI. The alphabetic
/// layout keeps its dim setup shortcut; the mic layouts omit an unusable AI key.
enum KeyboardPreviewPolicy {
  static func showsAI(kind: KeyboardKind, enabled: Bool, hasUsableModel: Bool) -> Bool {
    enabled && (hasUsableModel || kind == .alphabetic)
  }
}
