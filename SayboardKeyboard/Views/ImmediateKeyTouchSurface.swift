import SwiftUI
import UIKit

struct ImmediateKeyTouchSurface: UIViewRepresentable {
  var resetToken = 0
  var allowsRollover = false
  let onBegan: (CGPoint) -> Void
  let onMoved: (CGPoint, CGPoint) -> Void
  let onEnded: (CGPoint) -> Void
  let onCancelled: () -> Void

  func makeUIView(context: Context) -> ImmediateKeyTouchView {
    let view = ImmediateKeyTouchView()
    view.backgroundColor = .clear
    view.isOpaque = false
    view.isAccessibilityElement = false
    self.updateUIView(view, context: context)
    return view
  }

  func updateUIView(_ uiView: ImmediateKeyTouchView, context: Context) {
    if uiView.resetToken != self.resetToken ||
        uiView.isMultipleTouchEnabled != self.allowsRollover {
      uiView.resetToken = self.resetToken
      uiView.isMultipleTouchEnabled = self.allowsRollover
      uiView.resetActiveTouch()
    }
    uiView.onBegan = self.onBegan
    uiView.onMoved = self.onMoved
    uiView.onEnded = self.onEnded
    uiView.onCancelled = self.onCancelled
  }
}

final class ImmediateKeyTouchView: UIView {
  var resetToken = 0
  var onBegan: ((CGPoint) -> Void)?
  var onMoved: ((CGPoint, CGPoint) -> Void)?
  var onEnded: ((CGPoint) -> Void)?
  var onCancelled: (() -> Void)?

  private var contacts = KeyTouchRollover()
  private var physicalIDs = [ObjectIdentifier: UInt64]()
  private var nextID: UInt64 = 0
  private var generation: UInt64 = 0
  private var lastQueuedAt = -Double.infinity
  private var lastBlockedAt = -Double.infinity
  private var lastSlowAt = -Double.infinity

  func resetActiveTouch() {
    self.generation &+= 1
    self.contacts.reset()
    self.physicalIDs.removeAll(keepingCapacity: true)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if self.window == nil { self.resetActiveTouch() }
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    let generation = self.generation
    let ordered = touches.sorted { left, right in
      if left.timestamp != right.timestamp { return left.timestamp < right.timestamp }
      let l = left.location(in: self), r = right.location(in: self)
      return l.x == r.x ? l.y < r.y : l.x < r.x
    }
    for touch in ordered {
      guard generation == self.generation else { break }
      let key = ObjectIdentifier(touch)
      guard self.physicalIDs[key] == nil else { continue }
      let overlaps = self.contacts.count > 0
      guard !overlaps || self.isMultipleTouchEnabled else { continue }
      self.nextID &+= 1
      let id = self.nextID
      let now = ProcessInfo.processInfo.systemUptime
      guard let actions = self.contacts.begin(id, at: touch.location(in: self)) else {
        if now - self.lastBlockedAt >= 2 {
          self.lastBlockedAt = now
          FeatureDiagnostics.record(.keyboardTyping, .blocked)
        }
        continue
      }
      self.physicalIDs[key] = id
      if overlaps, now - self.lastQueuedAt >= 2 {
        self.lastQueuedAt = now
        FeatureDiagnostics.record(.keyboardTyping, .queued)
      }
      self.dispatch(actions)
    }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    let generation = self.generation
    for touch in touches {
      guard generation == self.generation else { break }
      guard let id = self.physicalIDs[ObjectIdentifier(touch)] else { continue }
      let actions = self.contacts.move(id, to: touch.location(in: self))
      self.dispatch(actions)
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    var releases = [(UInt64, CGPoint)]()
    for touch in touches {
      if let id = self.physicalIDs.removeValue(forKey: ObjectIdentifier(touch)) {
        releases.append((id, touch.location(in: self)))
      }
    }
    let actions = self.contacts.end(releases)
    self.dispatch(actions)
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    var ids = Set<UInt64>()
    for touch in touches {
      if let id = self.physicalIDs.removeValue(forKey: ObjectIdentifier(touch)) {
        ids.insert(id)
      }
    }
    let actions = self.contacts.cancel(ids)
    self.dispatch(actions)
  }

  private func dispatch(_ actions: [KeyTouchRollover.Action]) {
    guard !actions.isEmpty else { return }
    let generation = self.generation
    let startedAt = ProcessInfo.processInfo.systemUptime
    for action in actions {
      guard generation == self.generation else { break }
      switch action {
      case .began(let point): self.onBegan?(point)
      case .moved(let point, let start): self.onMoved?(point, start)
      case .ended(let point): self.onEnded?(point)
      case .cancelled: self.onCancelled?()
      }
    }
    let now = ProcessInfo.processInfo.systemUptime
    if self.isMultipleTouchEnabled, now - startedAt >= 0.016,
       now - self.lastSlowAt >= 2 {
      self.lastSlowAt = now
      FeatureDiagnostics.record(.keyboardTyping, .slow,
                                durationMs: Int((now - startedAt) * 1_000))
    }
  }
}
