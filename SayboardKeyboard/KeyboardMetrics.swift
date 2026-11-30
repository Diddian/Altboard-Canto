import UIKit

@MainActor
enum KeyboardMetrics {

  static let baseHeight = KeyboardLayoutGeometry.fullTypingHeight
  static let baseExtendedHeight = KeyboardLayoutGeometry.fullTypingHeight
  static let baseCompactHeight = KeyboardLayoutGeometry.microphoneCompactHeight
  private static let ipadScaleReferenceHeight: CGFloat = 260
  static let standardMicDiameter: CGFloat = 96
  static let rowGap: CGFloat = 6

  static var isCompactStandard: Bool {
    SharedSettings().microphoneKeyboardLayout == .compact
  }

  static var scale: CGFloat {
    UIDevice.current.userInterfaceIdiom == .pad ? 293 / ipadScaleReferenceHeight : 1
  }

  static var height: CGFloat {
    totalHeight(actionBarVisible: false, kind: .standard)
  }

  static var extendedHeight: CGFloat {
    totalHeight(actionBarVisible: false, kind: .extended)
  }

  static func totalHeight(actionBarVisible _: Bool, kind: KeyboardKind) -> CGFloat {
    KeyboardLayoutGeometry.height(
      kind: kind, microphoneLayout: SharedSettings().microphoneKeyboardLayout
    ) * scale
  }
}

extension CGFloat {
  @MainActor
  var kbScaled: CGFloat {
    self * KeyboardMetrics.scale
  }
}

extension Double {
  @MainActor
  var kbScaled: CGFloat {
    CGFloat(self) * KeyboardMetrics.scale
  }
}

extension Int {
  @MainActor
  var kbScaled: CGFloat {
    CGFloat(self) * KeyboardMetrics.scale
  }
}
