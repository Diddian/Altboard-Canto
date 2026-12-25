import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Stable candidate identity prevents a pending timer from targeting a reused row.
struct CantoneseSpellingHold: ViewModifier {
  struct Identity: Equatable {
    let word: String
    let code: String
    let caret: ChineseShapeBoundaryPolicy.Caret?
  }
  let identity: Identity
  let select: () -> Void
  let showReading: (CGRect) -> Void
  let editAlias: (CGRect) -> Void
  let hideReading: () -> Void
  @State private var anchor = CGRect.zero

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("cantonese-keyboard-content")) } action: { self.anchor = $0 }
      .overlay {
        CantoneseSpellingTouchSurface(identity: self.identity, receive: { event in
          switch event {
          case .select: self.select()
          case .reading: self.showReading(self.anchor)
          case .edit: self.editAlias(self.anchor)
          case .hideReading: self.hideReading()
          }
        })
        .accessibilityHidden(true)
      }
      .accessibilityAction(named: Text("Pronunciation", tableName: "KeyboardSetup")) { self.showReading(self.anchor) }
      .accessibilityAction(named: Text("Personal spelling", tableName: "KeyboardSetup")) { self.editAlias(self.anchor) }
  }
}

/// A transparent touch surface owns physical touches only. The original Button
/// remains the accessible activation path. Ancestor scroll pans can win before
/// recognition; motion, cancellation and cell reuse invalidate both deadlines.
private struct CantoneseSpellingTouchSurface: UIViewRepresentable {
  let identity: CantoneseSpellingHold.Identity
  let receive: (CantoneseSpellingTouch.Event) -> Void

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.backgroundColor = .clear
    view.isAccessibilityElement = false
    let recognizer = CantoneseSpellingRecognizer(target: nil, action: nil)
    recognizer.identity = identity
    recognizer.receive = receive
    view.addGestureRecognizer(recognizer)
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    guard let recognizer = uiView.gestureRecognizers?.first as? CantoneseSpellingRecognizer else { return }
    if recognizer.identity != identity { recognizer.invalidate() }
    recognizer.identity = identity
    recognizer.receive = receive
  }

  static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
    (uiView.gestureRecognizers?.first as? CantoneseSpellingRecognizer)?.invalidate()
  }
}

private final class CantoneseSpellingRecognizer: UIGestureRecognizer {
  var identity: CantoneseSpellingHold.Identity?
  var receive: ((CantoneseSpellingTouch.Event) -> Void)?
  private var model: CantoneseSpellingTouch?
  private var origin = CGPoint.zero
  private var started: TimeInterval = 0
  private var first: DispatchWorkItem?
  private var second: DispatchWorkItem?

  private func send(_ events: [CantoneseSpellingTouch.Event]) { events.forEach { receive?($0) } }
  private func elapsed() -> TimeInterval { max(0, ProcessInfo.processInfo.systemUptime - started) }
  private func stopTimers() { first?.cancel(); second?.cancel(); first = nil; second = nil }
  private func advance() {
    guard var model, model.active else { return }
    let events = model.advance(elapsed: elapsed())
    self.model = model
    if !events.isEmpty, state == .possible { state = .began }
    send(events)
  }
  private func distance(_ point: CGPoint) -> Double { Double(hypot(point.x - origin.x, point.y - origin.y)) }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    guard model == nil, touches.count == 1, let touch = touches.first, let view else { invalidate(); return }
    origin = touch.location(in: view)
    started = touch.timestamp
    model = CantoneseSpellingTouch()
    let first = DispatchWorkItem { [weak self] in self?.advance() }
    let second = DispatchWorkItem { [weak self] in self?.advance() }
    self.first = first; self.second = second
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, CantoneseSpellingTouch.readingTime - elapsed()), execute: first)
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, CantoneseSpellingTouch.editTime - elapsed()), execute: second)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    guard var model, let touch = touches.first, let view else { invalidate(); return }
    let events = model.move(distance: distance(touch.location(in: view)))
    self.model = model
    if !model.active { stopTimers(); state = state == .possible ? .failed : .cancelled; send(events) }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
    guard var model, let touch = touches.first, let view else { invalidate(); return }
    stopTimers()
    let events = model.finish(elapsed: max(0, touch.timestamp - started), distance: distance(touch.location(in: view)))
    self.model = model
    state = .ended
    send(events)
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { invalidate() }
  func invalidate() {
    stopTimers()
    if var model { let events = model.cancel(); self.model = model; send(events) }
    if state == .possible { state = .failed }
    else if state == .began || state == .changed { state = .cancelled }
  }
  override func reset() {
    stopTimers()
    if var model { send(model.cancel()) }
    model = nil
    super.reset()
  }
}

/// Measures the real compact reading and places it inside the keyboard.
struct CantoneseSpellingTooltipLayout: Layout {
  let anchor: CGRect
  let horizontalInset: CGFloat
  let verticalInset: CGFloat
  let maximumWidth: CGFloat
  let gap: CGFloat

  // Resolve keyboard-scale metrics in the main-actor view, before the
  // nonisolated Layout protocol witness performs pure geometry.
  @MainActor init(anchor: CGRect) {
    self.anchor = anchor
    self.horizontalInset = 4.kbScaled
    self.verticalInset = 2.kbScaled
    self.maximumWidth = 180.kbScaled
    self.gap = 4.kbScaled
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let child = subviews.first else { return }
    let safe = bounds.insetBy(dx: horizontalInset, dy: verticalInset)
    guard safe.width > 0, safe.height > 0 else { return }
    let intrinsic = child.sizeThatFits(.unspecified)
    let available = ProposedViewSize(width: min(intrinsic.width, maximumWidth, safe.width), height: nil)
    var measured = child.sizeThatFits(available)
    if anchor.minY - gap - measured.height < safe.minY {
      // A thumb covers the area below the key. Restrict on the roomier
      // side and remeasure rather than putting the reading under the finger.
      let left = anchor.minX - gap - safe.minX
      let right = safe.maxX - anchor.maxX - gap
      let sideWidth = max(left, right)
      guard sideWidth > 0 else { return }
      measured = child.sizeThatFits(.init(width: min(measured.width, sideWidth), height: nil))
    }
    let center = CantoneseSpellingTooltipPlacement.center(anchor: anchor, size: measured, bounds: safe, gap: gap)
    child.place(at: center, anchor: .center, proposal: ProposedViewSize(width: measured.width, height: measured.height))
  }
}

/// The keyboard extension must not route editor input into its host app. This
/// compact pad owns its draft locally; only Save writes a validated alias.
struct CantonesePersonalSpellingPad: View {
  let word: String
  let canonical: String
  @State var spelling: String
  let onSave: (String) -> Bool
  let onCancel: () -> Void
  @State private var failed = false
  private let rows = ["123456", "qwertyuiop", "asdfghjkl", "zxcvbnm"]

  init(word: String, canonical: String, spelling: String,
       onSave: @escaping (String) -> Bool, onCancel: @escaping () -> Void) {
    self.word = word; self.canonical = canonical
    self._spelling = State(initialValue: spelling)
    self.onSave = onSave; self.onCancel = onCancel
  }

  var body: some View {
    VStack(spacing: 4.kbScaled) {
      HStack {
        Button(action: self.onCancel) { Text("Cancel spelling edit", tableName: "KeyboardSetup") }
        Spacer()
        Text(verbatim: self.word + " · " + self.canonical).font(.system(size: 16.kbScaled, weight: .semibold))
        Spacer()
        Button { self.failed = !self.onSave(self.spelling) } label: { Text("Save spelling", tableName: "KeyboardSetup") }
          .disabled(CantonesePersonalSpelling.normalized(self.spelling) == nil)
      }
      .font(.system(size: 15.kbScaled, weight: .semibold))
      HStack(spacing: 8.kbScaled) {
        Text(verbatim: self.spelling.isEmpty ? "…" : self.spelling)
          .font(.system(size: 18.kbScaled, design: .monospaced))
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityLabel(Text("Personal spelling", tableName: "KeyboardSetup"))
          .accessibilityValue(self.spelling)
        Button {
          if !self.spelling.isEmpty { self.spelling.removeLast() }; self.failed = false
        } label: { Image(systemName: "delete.left") }
          .accessibilityLabel(Text("Delete spelling character", tableName: "KeyboardSetup"))
      }
      .padding(.horizontal, 10.kbScaled)
      .frame(height: 32.kbScaled)
      .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 6.kbScaled))
      if self.failed {
        Text("Couldn’t save personal spelling.", tableName: "KeyboardSetup").font(.caption2).foregroundStyle(.secondary)
      }
      ForEach(self.rows, id: \.self) { row in
        HStack(spacing: 3.kbScaled) {
          ForEach(Array(row), id: \.self) { letter in
            Button {
              if self.spelling.count < 48 { self.spelling.append(letter) }; self.failed = false
            } label: {
              Text(verbatim: String(letter)).font(.system(size: 17.kbScaled))
                .frame(maxWidth: .infinity, minHeight: 33.kbScaled)
                .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 5.kbScaled))
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
    .padding(8.kbScaled)
    .foregroundStyle(.primary)
    .background(Color(uiColor: KeyboardPalette.backdrop), in: RoundedRectangle(cornerRadius: 9.kbScaled))
    .accessibilityIdentifier("personal-spelling-editor")
  }
}
