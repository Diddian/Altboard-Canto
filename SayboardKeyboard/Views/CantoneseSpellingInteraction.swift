import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Stable candidate identity prevents a pending timer from targeting a reused row.
struct CantoneseSpellingHold: ViewModifier {
  struct Identity: Equatable {
    let word: String
    let code: String
    let caret: ChineseShapeBoundaryPolicy.Caret?
    var explicitLatinAnchor: LatinWordSuggestionPolicy.ExplicitAnchor? = nil

    func matchesTouch(_ next: Self) -> Bool {
      guard word == next.word, code == next.code else { return false }
      if let anchor = explicitLatinAnchor, let nextAnchor = next.explicitLatinAnchor {
        return anchor.matches(nextAnchor)
      }
      return self == next
    }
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

/// Ordinary candidates share the physical-touch owner with Cantonese
/// candidates, without pronunciation timers or custom accessibility actions.
/// The original Button is retained as the single accessibility activation.
struct CandidateTap: ViewModifier {
  let enabled: Bool
  let identity: CantoneseSpellingHold.Identity
  let select: () -> Void

  @ViewBuilder func body(content: Content) -> some View {
    if enabled {
      content.overlay {
        CantoneseSpellingTouchSurface(identity: identity, mode: .tapOnly, receive: { event in
          if event == .select { self.select() }
        })
        .accessibilityHidden(true)
      }
    } else {
      content
    }
  }
}

/// A transparent touch surface owns physical touches only. The original Button
/// remains the accessible activation path. Ancestor scroll pans can win before
/// recognition; motion, cancellation and cell reuse invalidate both deadlines.
private struct CantoneseSpellingTouchSurface: UIViewRepresentable {
  let identity: CantoneseSpellingHold.Identity
  var mode: CantoneseSpellingTouch.Mode = .spelling
  let receive: (CantoneseSpellingTouch.Event) -> Void

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.backgroundColor = .clear
    view.isAccessibilityElement = false
    let recognizer = CantoneseSpellingRecognizer(target: nil, action: nil)
    recognizer.identity = identity
    recognizer.mode = mode
    recognizer.receive = receive
    view.addGestureRecognizer(recognizer)
    return view
  }

  func updateUIView(_ uiView: UIView, context: Context) {
    guard let recognizer = uiView.gestureRecognizers?.first as? CantoneseSpellingRecognizer else { return }
    if !recognizer.accepts(identity, mode: mode) { recognizer.invalidate() }
    recognizer.identity = identity
    recognizer.mode = mode
    recognizer.receive = receive
  }

  static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
    (uiView.gestureRecognizers?.first as? CantoneseSpellingRecognizer)?.invalidate()
  }
}

private final class CantoneseSpellingRecognizer: UIGestureRecognizer {
  var identity: CantoneseSpellingHold.Identity?
  var mode: CantoneseSpellingTouch.Mode = .spelling
  var receive: ((CantoneseSpellingTouch.Event) -> Void)?
  private var model: CantoneseSpellingTouch?
  private var touchIdentity: CantoneseSpellingHold.Identity?
  private var tapReceiveAtStart: ((CantoneseSpellingTouch.Event) -> Void)?

  func accepts(_ next: CantoneseSpellingHold.Identity, mode nextMode: CantoneseSpellingTouch.Mode) -> Bool {
    guard mode == nextMode else { return false }
    return (touchIdentity ?? identity)?.matchesTouch(next) == true
  }
  private var origin = CGPoint.zero
  private var started: TimeInterval = 0
  private var first: DispatchWorkItem?
  private var second: DispatchWorkItem?

  private func send(_ events: [CantoneseSpellingTouch.Event]) {
    let handler = tapReceiveAtStart ?? receive
    events.forEach { handler?($0) }
  }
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
    model = CantoneseSpellingTouch(mode: mode)
    touchIdentity = identity
    if mode == .tapOnly { tapReceiveAtStart = receive; return }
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
    touchIdentity = nil
    tapReceiveAtStart = nil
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

/// The overlay receives the same measured content height as the normal
/// keyboard. Neither editor may request a different host height.
private struct CantoneseEditorPadFrame<Content: View>: View {
  let hasComponents: Bool
  let content: (KeyboardLayoutGeometry.CantoneseEditorPad) -> Content

  init(hasComponents: Bool, @ViewBuilder content: @escaping (KeyboardLayoutGeometry.CantoneseEditorPad) -> Content) {
    self.hasComponents = hasComponents
    self.content = content
  }

  var body: some View {
    GeometryReader { bounds in
      let geometry = KeyboardLayoutGeometry.cantoneseEditorPad(
        availableHeight: bounds.size.height, hasComponents: hasComponents, scale: KeyboardMetrics.scale)
      content(geometry)
        .padding(.vertical, geometry.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
    }
  }
}

/// Save failure occupies the existing title row, never a new keyboard row.
private struct CantoneseEditorTitle<Content: View>: View {
  let failed: Bool
  let content: () -> Content

  init(failed: Bool, @ViewBuilder content: @escaping () -> Content) {
    self.failed = failed
    self.content = content
  }

  var body: some View {
    Group {
      if failed {
        Text("Couldn’t save personal spelling.", tableName: "KeyboardSetup")
          .font(.caption2).foregroundStyle(.secondary)
      } else {
        content()
      }
    }
    .lineLimit(1).minimumScaleFactor(0.65)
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
    CantoneseEditorPadFrame(hasComponents: false) { geometry in
      VStack(spacing: geometry.gap) {
        HStack {
          Button(action: self.onCancel) { Text("Cancel spelling edit", tableName: "KeyboardSetup") }
          Spacer()
          CantoneseEditorTitle(failed: self.failed) {
            Text(verbatim: self.word + " · " + self.canonical).font(.system(size: 16.kbScaled, weight: .semibold))
          }
          Spacer()
          Button { self.failed = !self.onSave(self.spelling) } label: { Text("Save spelling", tableName: "KeyboardSetup") }
            .disabled(CantonesePersonalSpelling.normalized(self.spelling) == nil)
        }
        .font(.system(size: 13.kbScaled, weight: .semibold))
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(height: geometry.headerHeight)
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
        .frame(height: geometry.draftHeight)
        .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 6.kbScaled))
        ForEach(self.rows, id: \.self) { row in
          HStack(spacing: 3.kbScaled) {
            ForEach(Array(row), id: \.self) { letter in
              Button {
                if self.spelling.count < 48 { self.spelling.append(letter) }; self.failed = false
              } label: {
                Text(verbatim: String(letter)).font(.system(size: 17.kbScaled))
                  .frame(maxWidth: .infinity)
                  .frame(height: geometry.keyHeight)
                  .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 5.kbScaled))
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
    }
    .foregroundStyle(.primary)
    .background(Color(uiColor: KeyboardPalette.backdrop), in: RoundedRectangle(cornerRadius: 9.kbScaled))
    .accessibilityIdentifier("personal-spelling-editor")
  }
}

/// Build a missing word inside the extension. The same offline Cantonese
/// dictionary supplies each selected component and its reading; Save is the
/// only persistent action and never writes to the host field.
struct CantoneseVocabularyPad: View {
  @State private var draft: CantonesePersonalSpelling.VocabularyDraft
  @State private var code = ""
  @State private var matches: [JyutpingCandidate] = []
  @State private var editingCode = false
  @State private var failed = false
  let onSave: (CantonesePersonalSpelling.Entry) -> Bool
  let onCancel: () -> Void
  private let rows = ["123456", "qwertyuiop", "asdfghjkl", "zxcvbnm"]

  init(spelling: String, onSave: @escaping (CantonesePersonalSpelling.Entry) -> Bool,
       onCancel: @escaping () -> Void) {
    self._draft = State(initialValue: .init(spelling: spelling))
    self.onSave = onSave
    self.onCancel = onCancel
  }

  var body: some View {
    CantoneseEditorPadFrame(hasComponents: true) { geometry in
      VStack(spacing: geometry.gap) {
        HStack(spacing: 4.kbScaled) {
          Button(action: onCancel) { Text("Cancel spelling edit", tableName: "KeyboardSetup") }
          Spacer(minLength: 0)
          CantoneseEditorTitle(failed: self.failed) {
            Text("Add personal vocabulary", tableName: "KeyboardSetup")
              .font(.system(size: 14.kbScaled, weight: .semibold))
          }
          Spacer(minLength: 0)
          Button {
            guard let entry = self.draft.entry else { return }
            self.failed = !self.onSave(entry)
          } label: { Text("Save spelling", tableName: "KeyboardSetup") }
            .disabled(self.draft.entry == nil)
            .accessibilityIdentifier("save-personal-vocabulary")
        }
        .font(.system(size: 13.kbScaled, weight: .medium))
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(height: geometry.headerHeight)
        HStack(spacing: 6.kbScaled) {
          Button {
            self.editingCode.toggle()
          } label: {
            HStack(spacing: 3) {
              Text(verbatim: self.draft.spelling)
                .font(.system(size: 16.kbScaled, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.6)
              Image(systemName: "pencil").font(.caption2)
            }
            .padding(4.kbScaled)
            .background(self.editingCode ? Color(uiColor: KeyboardPalette.suggestionSeparator) : .clear,
                        in: RoundedRectangle(cornerRadius: 5.kbScaled))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text("Personal spelling", tableName: "KeyboardSetup"))
          .accessibilityValue(self.draft.spelling)
          .accessibilityIdentifier("vocabulary-edit-spelling")
          Image(systemName: "arrow.right").font(.caption)
          Text(verbatim: self.draft.text.isEmpty ? "…" : self.draft.text)
            .font(.system(size: 18.kbScaled, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("vocabulary-draft-word")
          Button {
            self.draft.removeLast()
            self.failed = false
          } label: { Image(systemName: "delete.left") }
            .disabled(self.draft.components.isEmpty)
            .accessibilityLabel(Text("Remove last component", tableName: "KeyboardSetup"))
        }
        .padding(.horizontal, 6.kbScaled)
        .frame(height: geometry.draftHeight)
        .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 6.kbScaled))

        HStack(spacing: 3.kbScaled) {
          if self.editingCode {
            Text("Personal spelling", tableName: "KeyboardSetup").font(.caption2)
            Spacer(minLength: 0)
            Button { self.editingCode = false } label: { Image(systemName: "checkmark") }
              .accessibilityLabel(Text("Finish spelling edit", tableName: "KeyboardSetup"))
          } else {
            Text(verbatim: self.code.isEmpty ? "…" : self.code)
              .font(.system(size: 14.kbScaled, design: .monospaced))
              .lineLimit(1).frame(maxWidth: 75.kbScaled, alignment: .leading)
            if self.code.isEmpty {
              Text("Type each syllable and select the word", tableName: "KeyboardSetup")
                .font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
              Spacer(minLength: 0)
            } else {
              ScrollView(.horizontal) {
                HStack(spacing: 6.kbScaled) {
                  ForEach(self.matches) { candidate in
                    Button {
                      if self.draft.append(text: candidate.text, canonical: candidate.romanization) {
                        self.code = ""; self.matches.removeAll(); self.failed = false
                      }
                    } label: {
                      Text(verbatim: candidate.text)
                        .font(.system(size: 19.kbScaled))
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6.kbScaled)
                        .frame(height: min(32.kbScaled, geometry.componentsHeight))
                        .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 5.kbScaled))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: candidate.text + " · " + candidate.romanization))
                  }
                }
              }
              .scrollIndicators(.hidden)
            }
          }
          Button {
            if self.editingCode {
              if !self.draft.spelling.isEmpty { self.draft.spelling.removeLast() }
            } else if !self.code.isEmpty {
              self.code.removeLast(); self.refreshMatches()
            }
            self.failed = false
          } label: { Image(systemName: "delete.left") }
            .accessibilityLabel(Text("Delete spelling character", tableName: "KeyboardSetup"))
        }
        .frame(height: geometry.componentsHeight)
        .accessibilityIdentifier("vocabulary-component-candidates")
        ForEach(self.rows, id: \.self) { row in
          HStack(spacing: 3.kbScaled) {
            ForEach(Array(row), id: \.self) { letter in
              Button {
                if self.editingCode {
                  if self.draft.spelling.count < 48 { self.draft.spelling.append(letter) }
                } else if self.code.count < 24 {
                  self.code.append(letter); self.refreshMatches()
                }
                self.failed = false
              } label: {
                Text(verbatim: String(letter)).font(.system(size: 16.kbScaled))
                  .frame(maxWidth: .infinity)
                  .frame(height: geometry.keyHeight)
                  .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 5.kbScaled))
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
    }
    .foregroundStyle(.primary)
    .background(Color(uiColor: KeyboardPalette.backdrop), in: RoundedRectangle(cornerRadius: 9.kbScaled))
    .accessibilityIdentifier("personal-vocabulary-editor")
  }

  private func refreshMatches() {
    guard !self.code.isEmpty else { self.matches = []; return }
    // A deliberate component editor can show the full bounded candidate list,
    // not only the 12 most common suggestions in the normal typing strip.
    self.matches = JyutpingDictionary.shared.candidates(for: self.code, limit: 200).filter {
      self.draft.text.count + $0.text.count <= 10
        && CantonesePersonalSpelling.make(spelling: "a", text: $0.text, canonical: $0.romanization) != nil
    }
  }
}
