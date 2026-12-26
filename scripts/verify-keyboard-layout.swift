import Foundation

@main
struct VerifyKeyboardLayout {
  static func main() {
    for kind in KeyboardKind.allCases {
      let normal = KeyboardLayoutGeometry.height(kind: kind, microphoneLayout: .defaultLayout)
      let compact = KeyboardLayoutGeometry.height(kind: kind, microphoneLayout: .compact)
      if kind == .standard {
        precondition(normal == 277 && compact == 150)
      } else {
        precondition(normal == 277 && compact == 277)
      }
    }
    precondition(KeyboardLayoutGeometry.alphabetToolbarTopInset == 6)
    precondition(KeyboardLayoutGeometry.alphabetToolbarBottomInset == 6)
    precondition(KeyboardLayoutGeometry.topCornerRadius == 24)
    precondition(LetterKeyArrangement.german.rows[0].contains("Ü"))
    precondition(LetterKeyArrangement.german.rows[1].contains("Ö"))
    precondition(LetterKeyArrangement.german.rows[1].contains("Ä"))
    precondition(LetterKeyArrangement.german.rows[2].contains("ß"))
    precondition(LetterKeyArrangement.qwerty.rows.flatMap { $0 }.count == 26)
    precondition(LetterKeyArrangement.qwertz.rows.flatMap { $0 }.count == 26)
    let firstKeyTop = KeyboardLayoutGeometry.alphabetToolbarTopInset
      + KeyboardLayoutGeometry.keyHeight
      + KeyboardLayoutGeometry.alphabetToolbarBottomInset
    precondition(firstKeyTop == 57)
    let lastRowBottom = firstKeyTop
      + 3 * KeyboardLayoutGeometry.keyHeight
      + 2 * KeyboardLayoutGeometry.alphabetRowSpacing
      + KeyboardLayoutGeometry.alphabetRowSpacing
      + KeyboardLayoutGeometry.keyHeight + 4
    precondition(lastRowBottom < KeyboardLayoutGeometry.fullTypingHeight)
    precondition(KeyboardLayoutGeometry.fullTypingHeight - lastRowBottom <= 4)
    precondition(KeyboardLayoutGeometry.alphabetEdgeInset < KeyboardLayoutGeometry.alphabetSpecialRowInset)
    let width: CGFloat = 440
    let inset = KeyboardLayoutGeometry.alphabetSymbolsRowInset
    let wide = KeyboardLayoutGeometry.alphabetSymbolsWideKeyWidth
    let groupGap = KeyboardLayoutGeometry.alphabetSymbolsGroupGap
    let keyGap = KeyboardLayoutGeometry.keySpacing
    let numericKey = (width - 2 * inset - 9 * keyGap) / 10
    let punctuation = (width - 2 * inset - 2 * wide
      - 2 * groupGap - 4 * keyGap) / 5
    precondition(abs(inset * 3 - 20) < 0.05)
    precondition(abs(numericKey * 3 - 112) < 1)
    precondition(abs((inset + wide + groupGap) * 3 - 214) < 0.1)
    precondition(abs(punctuation * 3 - 164) < 0.1)
    let backspaceX = width - inset - wide
    precondition(abs(backspaceX * 3 - 1150) < 0.1)
    let letterCell = (width - 2 * KeyboardLayoutGeometry.alphabetSpecialRowInset
      - 2 * KeyboardLayoutGeometry.alphabetSymbolsWideKeyWidth
      - 2 * KeyboardLayoutGeometry.alphabetSpecialGap) / 7
    let firstY = KeyboardLayoutGeometry.alphabetSpecialRowInset
      + KeyboardLayoutGeometry.alphabetSymbolsWideKeyWidth
      + KeyboardLayoutGeometry.alphabetSpecialGap + 3
    let lastM = firstY + 6 * letterCell
    precondition(abs(firstY * 3 - 214) < 0.1)
    precondition(abs(lastM * 3 - 994) < 0.2)
    let crowded = KeyboardLayoutGeometry.compactMicControlWidths(
      availableWidth: 382, leftCount: 3, rightCount: 2,
      preferredSideWidth: KeyboardLayoutGeometry.auxiliaryKeyWidth(kind: .standard, showsOutputOrAI: true)
    )
    let leftRail = 4 + 3 * crowded.side + 2 * KeyboardLayoutGeometry.keySpacing
    let micLeft = (390 - crowded.mic) / 2
    precondition(crowded.side == 43 && crowded.mic == 86)
    precondition(abs(micLeft - leftRail - 7) < 0.0001)
    let narrow = KeyboardLayoutGeometry.compactMicControlWidths(
      availableWidth: 312, leftCount: 3, rightCount: 2, preferredSideWidth: 43
    )
    precondition(narrow.side < crowded.side && abs(narrow.mic - 44) < 0.0001)
    precondition(KeyboardLayoutGeometry.auxiliaryKeyWidth(kind: .standard, showsOutputOrAI: false) == 45)
    precondition(KeyboardLayoutGeometry.auxiliaryKeyWidth(kind: .alphabetic, showsOutputOrAI: true) == 48)
    // Actual layout budget consumed by both live editor views. Test normal,
    // iPad scale, short proposal (rotation), and degenerate measurement.
    for (height, scale) in [(277.0, 1.0), (312.0, 293.0/260.0), (220.0, 1.0),
                            (150.0, 1.0), (0.0, 1.0), (-1.0, 1.0),
                            (Double.nan, 1.0), (277.0, Double.nan)] {
      for hasComponents in [false, true] {
        let g = KeyboardLayoutGeometry.cantoneseEditorPad(
          availableHeight: CGFloat(height), hasComponents: hasComponents, scale: CGFloat(scale))
        let values = [g.inset, g.gap, g.headerHeight, g.draftHeight, g.componentsHeight, g.keyHeight]
        precondition(values.allSatisfy { $0.isFinite && $0 >= 0 })
        let occupied = 2*g.inset + CGFloat(hasComponents ? 6 : 5)*g.gap
          + g.headerHeight + g.draftHeight + g.componentsHeight + 4*g.keyHeight
        let expected = height.isFinite ? max(0, height) : 0
        precondition(abs(occupied - CGFloat(expected)) < 0.00001)
        precondition((g.componentsHeight == 0) == (!hasComponents || expected == 0))
        if height == 277 && scale == 1 {
          precondition(g.keyHeight >= 38 && g.keyHeight <= 48)
          precondition(g.inset == 6)
        }
      }
    }
    print("Fixed keyboard geometry and compact microphone isolation verified")
  }
}
