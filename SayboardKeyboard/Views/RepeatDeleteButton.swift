import SwiftUI

struct RepeatDeleteButton: View {
  let proxy: KeyboardProxy
  let fixedWidth: CGFloat
  var onDeleteIntercept: (() -> Bool)? = nil
  var onTapDeleteIntercept: (() -> Bool)? = nil
  var onHostDeletion: (() -> Void)? = nil
  var hasLocalDeletion: (() -> Bool)? = nil
  var nativeEmojiStyle = false

  @State private var deletionTask: Task<Void, Never>?
  @State private var didRepeat = false
  @State private var pressed = false

  var body: some View {
    Image(systemName: "delete.left")
      .font(.system(size: 19.25.kbScaled))
      .foregroundStyle(.primary)
      .frame(width: self.fixedWidth, height: 45.kbScaled)
      .background {
        if !self.nativeEmojiStyle {
          RoundedRectangle(cornerRadius: 8.5.kbScaled)
            .fill(Color(self.pressed ? .keyPressedBackground : .keyBackground))
        }
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { _ in
            guard !self.pressed else { return }
            self.pressed = true
            KeyboardHaptics.key(playsSound: false, sound: .delete)
            self.didRepeat = false
            let delay = SharedSettings().keyboardHoldMilliseconds
            self.deletionTask = Task { @MainActor in
              try? await Task.sleep(for: .milliseconds(delay))
              guard !Task.isCancelled else { return }
              self.didRepeat = true
              FeatureDiagnostics.record(.keyboardHold, .completed)
              KeyboardTouchLearning.shared.invalidate()
              FeatureDiagnostics.record(.keyboardSound, .started)
              var repeats = 0
              while !Task.isCancelled {
                self.performDelete(repeating: true, repeats: repeats)
                repeats += 1
                try? await Task.sleep(for: .milliseconds(repeats < 24 ? 85 : 155))
              }
            }
          }
          .onEnded { _ in
            self.deletionTask?.cancel()
            self.deletionTask = nil
            if self.pressed {
              if !self.didRepeat {
                self.performDelete(repeating: false)
              } else {
                FeatureDiagnostics.record(.keyboardSound, .completed)
              }
            }
            self.pressed = false
          }
      )
      .onDisappear {
        self.deletionTask?.cancel()
        self.deletionTask = nil
        if self.pressed && self.didRepeat { FeatureDiagnostics.record(.keyboardSound, .cancelled) }
        self.didRepeat = false
        self.pressed = false
        KeyboardTouchLearning.shared.invalidate()
      }
      .accessibilityLabel("Delete; hold to delete characters, then words")
      .accessibilityAddTraits(.isButton)
      .accessibilityAction {
        KeyboardHaptics.key(playsSound: false, sound: .delete)
        self.performDelete(repeating: false)
      }
  }

  private func performDelete(repeating: Bool, repeats: Int = 0) {
    // Interceptors own local composition/search text; host availability is
    // checked separately so a hold at the start of a field stays quiet.
    let hadLocalText = self.hasLocalDeletion?() ?? true
    let intercepted = (repeating ? self.onDeleteIntercept : self.onTapDeleteIntercept)?() ?? false
    let hadText = intercepted ? hadLocalText : self.proxy.canDeleteBackward()
    if !intercepted {
      if !repeating {
        KeyboardTouchLearning.shared.recordDelete()
        self.proxy.deleteBackward()
      } else if repeats < 24 {
        self.proxy.deleteBackward()
      } else {
        if repeats == 24 { KeyboardHaptics.key(playsSound: false) }
        self.proxy.deleteWordBackward()
      }
    } else if !repeating {
      KeyboardTouchLearning.shared.invalidate()
    }
    if hadText { KeyboardHaptics.playKeySound(.delete) }
    if !repeating || !intercepted { self.onHostDeletion?() }
  }
}
