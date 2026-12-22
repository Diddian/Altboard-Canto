import SwiftUI

/// A display-only visual vocabulary for the companion's input surfaces, not the keyboard extension.
enum CompanionInstrument {
  static var cobalt: Color { Color(red: 0.13, green: 0.21, blue: 0.64) }
  static var chassis: Color { Color(red: 0.06, green: 0.08, blue: 0.15) }
  static var well: Color { Color(red: 0.10, green: 0.13, blue: 0.22) }
  static var ink: Color { Color(red: 0.97, green: 0.98, blue: 1) }
  static var mutedInk: Color { Color(red: 0.74, green: 0.80, blue: 0.91) }
  static var accent: Color { Color(red: 0.81, green: 0.97, blue: 0.43) }
  static var edge: Color { Color(red: 0.48, green: 0.55, blue: 0.68) }

  static func editorSurface(isFocused: Bool, increaseContrast: Bool) -> some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return shape
      .fill(Self.well)
      .overlay {
        shape.strokeBorder(
          isFocused ? Self.accent : Self.edge,
          lineWidth: isFocused || increaseContrast ? 2 : 1,
        )
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

struct CompanionInstrumentHeader: View {
  let eyebrow: LocalizedStringKey
  let title: Text
  let symbol: String
  var isCompact = false

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 10) {
        Text(self.eyebrow)
          .font(.caption.weight(.bold).monospaced())
          .tracking(1)
          .foregroundStyle(CompanionInstrument.accent)
        self.title
          .font((self.isCompact ? Font.title2 : .largeTitle).weight(.heavy))
          .foregroundStyle(CompanionInstrument.ink)
          .accessibilityAddTraits(.isHeader)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .layoutPriority(1)

      if !self.dynamicTypeSize.isAccessibilitySize {
        self.keyTile
          .accessibilityHidden(true)
          .allowsHitTesting(false)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, self.isCompact ? 16 : 24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      CompanionInstrument.cobalt,
      in: RoundedRectangle(cornerRadius: 24, style: .continuous),
    )
  }

  private var keyTile: some View {
    Image(systemName: self.symbol)
      .font(.system(size: self.isCompact ? 21 : 26, weight: .semibold))
      .foregroundStyle(CompanionInstrument.chassis)
      .frame(width: self.isCompact ? 44 : 58, height: self.isCompact ? 44 : 58)
      .background(CompanionInstrument.accent, in: RoundedRectangle(cornerRadius: 14))
      .background {
        RoundedRectangle(cornerRadius: 14)
          .fill(CompanionInstrument.chassis)
          .offset(y: 4)
      }
  }
}
