
import SwiftUI

struct AIButton: View {

  let fixedWidth: CGFloat
  let onTap: () -> Void
  let onLongPress: () -> Void
  let longPressEnabled: Bool
  var isActive = false
  var shape = KeyShape.rounded

  var body: some View {
    if self.longPressEnabled {
      self.label
        .scaleEffect(self.isPressed ? Self.pressedScale : 1.0)
        .animation(.spring(duration: 0.25, bounce: 0.3), value: self.isPressed)
        .onLongPressGesture(
          minimumDuration: Double(SharedSettings().keyboardHoldMilliseconds) / 1_000,
          pressing: { pressing in
            self.isPressed = pressing
            if pressing {
              self.longPressFired = false
              KeyboardHaptics.key()
            }
          },
          perform: {
            self.longPressFired = true
            FeatureDiagnostics.record(.keyboardHold, .completed)
            KeyboardHaptics.key(strength: 0.8)
            self.onLongPress()
          },
        )
        .simultaneousGesture(
          TapGesture()
            .onEnded {
              if !self.longPressFired {
                self.onTap()
              }
            }
        )
    } else {
      Button {
        self.onTap()
      } label: {
        self.iconView
      }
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

  private static let pressedScale: CGFloat = 1.15

  @State private var isPressed = false
  @State private var longPressFired = false

  private var iconView: some View {
    Image(systemName: self.isActive ? "xmark" : "sparkles")
      .font(.system(size: 18.kbScaled))
      .foregroundStyle(.primary)
      .contentTransition(.symbolEffect(.replace, options: .speed(2)))
      .animation(.easeOut(duration: 0.15), value: self.isActive)
  }

  private var label: some View {
    let fill = Color(self.isPressed ? .keyPressedBackground : .keyBackground)
    return self.iconView
      .frame(width: self.fixedWidth, height: 45.kbScaled)
      .keyBackground(shape: self.shape, fill: fill, isPressed: self.isPressed)
  }

}
