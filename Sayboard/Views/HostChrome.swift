import SwiftUI
import UIKit

/// Floating controls in the companion app only. The keyboard extension has its own chrome.
enum HostChrome {
  static let touchTarget: CGFloat = 44
  static let recordingTarget: CGFloat = 64
  static let pageInset: CGFloat = 16
  static let dockInset: CGFloat = 8
}

extension View {
  func hostFloatingSurface<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
    self.modifier(HostFloatingSurface(shape: shape, interactive: interactive))
  }

  func hostCircularControl(size: CGFloat = HostChrome.touchTarget, interactive: Bool = true) -> some View {
    self.frame(width: size, height: size)
      .hostFloatingSurface(in: Circle(), interactive: interactive)
      .contentShape(Circle())
  }
}

/// Shared keyboard-adjacent composer chrome for History and typed Translation.
/// The caller owns text, focus and any optional microphone/action controls.
struct HostCompactInputDock<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    HStack(spacing: 8, content: self.content)
      .padding(.leading, HostChrome.pageInset)
      .padding(.trailing, 4)
      .padding(.vertical, 4)
      .hostFloatingSurface(in: RoundedRectangle(cornerRadius: 24))
  }
}

private struct HostFloatingSurface<S: Shape>: ViewModifier {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let shape: S
  let interactive: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26.0, *), !self.reduceTransparency {
      content.glassEffect(self.interactive && !self.reduceMotion ? .regular.interactive() : .regular,
                          in: self.shape)
    } else {
      content.background(Color(uiColor: .secondarySystemGroupedBackground), in: self.shape)
    }
  }
}

struct HostRecordingControlLabel: View {
  let recording: Bool
  var working = false
  var inline = false
  var size: CGFloat = HostChrome.recordingTarget

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if self.inline {
        // History already has a glass dock; avoid glass on top of glass.
        self.glyph
          .frame(width: self.size, height: self.size)
          .contentShape(Circle())
      } else {
        self.glyph.hostCircularControl(size: self.size)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if self.recording && !self.working {
        Image(systemName: "waveform")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.red)
          .padding(self.inline ? 3 : 6)
          .accessibilityHidden(true)
          .allowsHitTesting(false)
      }
    }
  }

  @ViewBuilder private var glyph: some View {
    if self.working && !self.reduceMotion {
      ProgressView().controlSize(.small)
    } else if self.working {
      Image(systemName: "hourglass")
        .font(.body.weight(.medium))
        .foregroundStyle(.secondary)
    } else {
      Image(systemName: self.recording ? "stop.fill" : "mic.fill")
        .font(self.inline ? .body.weight(.medium) : .title2.weight(.semibold))
        .foregroundStyle(.red)
    }
  }
}
