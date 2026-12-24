import SwiftUI

/// Companion-only, read-only snapshot of the same policy the extension uses.
/// A preview must not change the live method, lock, or enabled-method cycle.
struct KeyboardCantonesePreviewState: Equatable {
  let available: Bool
  let mode: ChineseInputMode
  let locked: Bool

  static func read(settings: SharedSettings = SharedSettings()) -> Self {
    let available = InputMethodCatalog.isAvailable(
      for: settings.preferredTypingLanguages, asciiOnly: false
    )
    let enabled = ChineseInputMode.cycleModes(
      settings.defaults.string(forKey: SharedKey.keyboardChineseInputModeCycle)
        ?? ChineseInputMode.defaultCycleRaw
    )
    let mode = available ? ChineseInputMode.effectiveMode(
      stored: settings.defaults.string(forKey: SharedKey.keyboardChineseInputMode) ?? "",
      enabled: enabled
    ) : .phonetic
    return Self(available: available, mode: mode,
                locked: settings.defaults.bool(forKey: SharedKey.keyboardChineseInputModeLocked))
  }
}

struct KeyboardCantonesePreviewBadge: View {
  let state: KeyboardCantonesePreviewState
  let width: CGFloat

  var body: some View {
    Text(verbatim: self.state.mode.shortTitle)
      .font(.system(size: 20))
      .frame(width: self.width, height: KeyboardLayoutGeometry.keyHeight)
      .background(Color(uiColor: KeyboardPalette.keyFill),
                  in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay(alignment: .bottomTrailing) {
        if self.state.locked {
          Image(systemName: "lock.fill")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(4)
            .accessibilityHidden(true)
        }
      }
      .accessibilityLabel(Text("中文輸入：\(self.state.mode.title)"))
      .accessibilityValue(Text(self.state.locked ? "已鎖定" : "未鎖定"))
  }
}

struct KeyboardPreviewRadicalHint: View {
  let key: String
  let mode: ChineseInputMode

  var body: some View {
    if let hint = ChineseShapeKeys.hint(for: self.key, mode: self.mode) {
      Text(verbatim: hint)
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .padding(.top, 3)
        .padding(.trailing, 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

/// The same five stroke glyphs, hints and two-row geometry as the extension.
/// Settings taps test haptics only; tutorial cards remain inert illustrations.
struct KeyboardStrokePreviewGrid: View {
  let interactive: Bool
  static let height = 3 * KeyboardLayoutGeometry.keyHeight
    + 2 * KeyboardLayoutGeometry.alphabetRowSpacing

  var body: some View {
    GeometryReader { geometry in
      let inset: CGFloat = 6
      let gap: CGFloat = 8
      let fullWidth = max(0, geometry.size.width - 2 * inset)
      let keyWidth = max(0, (fullWidth - 2 * gap) / 3)
      let deleteWidth: CGFloat = 50
      let strokeHeight = (Self.height - gap) / 2
      let leading = max(0, fullWidth - 2 * keyWidth - deleteWidth - 3 * gap)
      VStack(spacing: gap) {
        HStack(spacing: gap) {
          ForEach(0..<3, id: \.self) { index in
            self.strokeKey(index, width: keyWidth, height: strokeHeight)
          }
        }
        HStack(alignment: .bottom, spacing: gap) {
          Color.clear.frame(width: leading, height: 1)
          self.strokeKey(3, width: keyWidth, height: strokeHeight)
          self.strokeKey(4, width: keyWidth, height: strokeHeight)
          self.previewControl {
            Image(systemName: "delete.left")
              .font(.system(size: 18))
              .frame(width: deleteWidth, height: KeyboardLayoutGeometry.keyHeight)
              .background(Color(uiColor: KeyboardPalette.keyFill),
                          in: RoundedRectangle(cornerRadius: 8, style: .continuous))
              .accessibilityLabel("Delete preview")
          }
        }
      }
      .padding(.horizontal, inset)
    }
    .frame(height: Self.height)
  }

  private func strokeKey(_ index: Int, width: CGFloat, height: CGFloat) -> some View {
    let key = ChineseStrokeKeys.keys[index]
    let options = ChineseStrokeKeys.alternates[index]
    let hint = index < 3 ? options.prefix(4).joined(separator: " ") + "\n"
      + options.suffix(4).joined(separator: " ") : options.joined(separator: " ")
    return self.previewControl {
      ZStack(alignment: .topTrailing) {
        Text(verbatim: key.glyph)
          .font(.system(size: 49))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(verbatim: hint)
          .font(.system(size: 9.5))
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.trailing)
          .padding(.top, 4)
          .padding(.trailing, 5)
      }
      .frame(width: width, height: height)
      .background(Color(uiColor: KeyboardPalette.keyFill),
                  in: RoundedRectangle(cornerRadius: 9, style: .continuous))
      .accessibilityLabel(Text(verbatim: key.accessibilityName))
    }
  }

  @ViewBuilder private func previewControl<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    if self.interactive {
      Button { KeyboardHaptics.key() } label: { content() }
        .buttonStyle(.plain)
    } else {
      content()
    }
  }
}
