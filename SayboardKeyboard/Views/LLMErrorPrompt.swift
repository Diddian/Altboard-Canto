
import SwiftUI

enum LLMError {
  case noTextBeforeCursor
  case selectText
  case clipboardUnavailable
  case storageUnavailable
  case translationTargetRequired

  var icon: String {
    switch self {
    case .noTextBeforeCursor, .selectText: "character.cursor.ibeam"
    case .clipboardUnavailable: "doc.on.clipboard"
    case .storageUnavailable, .translationTargetRequired: "exclamationmark.triangle"
    }
  }

  var message: LocalizedStringKey {
    switch self {
    case .noTextBeforeCursor:
      "To use AI actions, make sure the text field has text and the cursor is after it"
    case .selectText:
      "Select text to rewrite, then tap AI again. If selection is unavailable, copy the text and choose Use Clipboard."
    case .clipboardUnavailable:
      "Clipboard text is unavailable. Copy the text first and retry."
    case .translationTargetRequired:
      "Choose an output language with the Output key, then select Translate again."
    case .storageUnavailable:
      "AI shared storage is unavailable. Enable Full Access and reopen AltCanto Board."
    }
  }
}

// Same close target and surface treatment for all app-owned clipboard/insert
// states. This is intentionally not an iOS system paste sheet or edit menu.
private struct KeyboardNoticeCloseButton: View {
  let onDismiss: () -> Void

  var body: some View {
    Button(action: self.onDismiss) {
      Image(systemName: "xmark")
        .font(.system(size: 14.kbScaled, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Dismiss")
  }
}

private struct KeyboardNoticeSurface: ViewModifier {
  let cornerRadius: CGFloat
  let fill: Color
  let border: Color

  func body(content: Content) -> some View {
    content
      .background(self.fill,
                  in: RoundedRectangle(cornerRadius: self.cornerRadius, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: self.cornerRadius, style: .continuous)
          .strokeBorder(self.border, lineWidth: 1)
          .allowsHitTesting(false)
      }
  }
}

struct LLMErrorPrompt: View {
  let error: LLMError
  let onDismiss: () -> Void
  var onUseClipboard: (() -> Void)? = nil

  var body: some View {
    ZStack {
      // Cover the fixed keyboard bounds and keep inactive controls from taking
      // a gesture. The owning KeyboardView retains the underlying layout.
      Color(uiColor: KeyboardPalette.backdrop)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6.kbScaled) {
        HStack(alignment: .top, spacing: 8.kbScaled) {
          Image(systemName: self.error.icon)
            .font(.system(size: 19.kbScaled, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 26.kbScaled, height: 44)
            .accessibilityHidden(true)
          ViewThatFits(in: .vertical) {
            self.message.fixedSize(horizontal: false, vertical: true)
            ScrollView { self.message }
              .frame(maxHeight: 96.kbScaled)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 8.kbScaled)
          KeyboardNoticeCloseButton(onDismiss: self.onDismiss)
            .accessibilityIdentifier("keyboard-llm-prompt-close")
        }
        if case .selectText = self.error, let useClipboard = self.onUseClipboard {
          Button(action: useClipboard) {
            Label("Use Clipboard", systemImage: "doc.on.clipboard")
              .font(.subheadline.weight(.semibold))
              .frame(maxWidth: .infinity, minHeight: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
          .accessibilityIdentifier("keyboard-use-clipboard")
        }
      }
      .padding(8.kbScaled)
      .modifier(KeyboardNoticeSurface(cornerRadius: 13.kbScaled,
        fill: Color(uiColor: KeyboardPalette.keyFill),
        border: Color(uiColor: KeyboardPalette.suggestionSeparator).opacity(0.55)))
      .frame(maxWidth: 380.kbScaled)
      .padding(.horizontal, 12.kbScaled)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
  }

  private var message: some View {
    Text(self.error.message)
      .font(.subheadline)
      .foregroundStyle(.primary)
      .multilineTextAlignment(.leading)
  }
}

struct KeyboardOutputNotice: View {
  let preview: KeyboardOutputPreview
  let onDismiss: () -> Void

  private var icon: String {
    switch self.preview.kind {
    case .inserted: "checkmark.circle"
    case .clipboard: "doc.on.clipboard"
    case .notice: "info.circle"
    }
  }

  var body: some View {
    HStack(spacing: 8.kbScaled) {
      Image(systemName: self.icon)
        .font(.system(size: 16.kbScaled, weight: .medium))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(verbatim: self.preview.text)
        .font(.caption.weight(.medium))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
      KeyboardNoticeCloseButton(onDismiss: self.onDismiss)
        .accessibilityIdentifier("keyboard-output-notice-close")
    }
    .padding(.leading, 12.kbScaled)
    .padding(.trailing, 3.kbScaled)
    .modifier(KeyboardNoticeSurface(cornerRadius: 13.kbScaled,
        fill: Color(uiColor: KeyboardPalette.keyFill),
        border: Color(uiColor: KeyboardPalette.suggestionSeparator).opacity(0.55)))
    .accessibilityElement(children: .contain)
  }
}
