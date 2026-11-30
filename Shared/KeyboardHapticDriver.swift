import Foundation

enum KeyboardHapticDriver: String, CaseIterable, Sendable {
  case coreHaptics
  case sensoryFeedback
  case uiKit

  var displayName: String {
    switch self {
    case .coreHaptics: "Core Haptics"
    case .sensoryFeedback: "SwiftUI (original Altboard)"
    case .uiKit: "UIKit (legacy)"
    }
  }
}
