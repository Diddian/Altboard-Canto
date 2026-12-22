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

  var body: some View {
    Image(systemName: self.recording ? "stop.fill" : "mic.fill")
      .font(.title2.weight(.semibold))
      .foregroundStyle(.white)
      .frame(width: HostChrome.touchTarget, height: HostChrome.touchTarget)
      .background(Color.red, in: Circle())
      .hostCircularControl(size: HostChrome.recordingTarget)
  }
}
