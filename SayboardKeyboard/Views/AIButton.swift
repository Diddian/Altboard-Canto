
import SwiftUI

struct AIButton: View {

  let fixedWidth: CGFloat
  let onTap: () -> Void
  let onLongPress: () -> Void
  let longPressEnabled: Bool
  var isActive = false
  var shape = KeyShape.rounded

  var body: some View {
    Group {
      if self.longPressEnabled {
        self.label
          .scaleEffect(self.isHolding ? Self.pressedScale : 1.0)
          .animation(.spring(duration: 0.25, bounce: 0.3), value: self.isHolding)
          .keyboardTapOrHold(holding: self.$isHolding, onTap: self.tapWithFeedback,
                             onHold: self.holdWithFeedback)
          .accessibilityElement(children: .ignore)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction { self.tapWithFeedback() }
          .accessibilityAction(named: Text("Run assigned AI action", tableName: "AIControls")) {
            self.holdWithFeedback()
          }
      } else {
        Button(action: self.onTap) { self.iconView }
          .buttonStyle(RectKeyStyle(
            fixedWidth: self.fixedWidth,
            shape: self.shape,
            pressedBinding: self.$isPressed
          ))
          .onChange(of: self.isPressed) { _, pressed in
            if pressed { KeyboardHaptics.key() }
          }
      }
    }
    .accessibilityLabel(self.isActive
      ? Text("Close AI actions", tableName: "AIControls") : Text("AI"))
  }

  private func tapWithFeedback() {
    KeyboardHaptics.key()
    self.onTap()
  }

  private func holdWithFeedback() {
    FeatureDiagnostics.record(.keyboardHold, .completed)
    KeyboardHaptics.key(strength: 0.8)
    self.onLongPress()
  }

  private static let pressedScale: CGFloat = 1.15

  @State private var isPressed = false
  @GestureState private var isHolding = false

  private var iconView: some View {
    Image(systemName: self.isActive ? "xmark" : "sparkles")
      .font(.system(size: 18.kbScaled))
      .foregroundStyle(.primary)
      .contentTransition(.symbolEffect(.replace, options: .speed(2)))
      .animation(.easeOut(duration: 0.15), value: self.isActive)
  }

  private var label: some View {
    let fill = Color(self.isHolding ? .keyPressedBackground : .keyBackground)
    return self.iconView
      .frame(width: self.fixedWidth, height: 45.kbScaled)
      .keyBackground(shape: self.shape, fill: fill, isPressed: self.isHolding)
  }

}
