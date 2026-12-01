import Foundation

enum KeyTouchMap {
  static let predictiveLimit = 0.12
  static let combinedLimit = 0.18
  static let visibleGap: Double = 6

  static func boundaries(
    width: Double, keyCount: Int, horizontalInset: Double,
    weights: [Double] = [], calibrations: [Double] = []
  ) -> [Double] {
    guard width.isFinite, width > 0, keyCount > 0 else { return [] }
    if keyCount == 1 { return [0, width] }
    let inset = min(max(0, horizontalInset), width * 0.35)
    let cell = (width - 2 * inset) / Double(keyCount)
    guard cell > 0 else { return [] }
    var result = [0.0]
    for i in 1..<keyCount {
      let midpoint = inset + Double(i) * cell
      let left = i - 1
      let right = i
      func validWeight(_ index: Int) -> Double {
        guard index < weights.count, weights[index].isFinite else { return 0 }
        return min(1, max(0, weights[index]))
      }
      let predictiveShift = cell * predictiveLimit * (validWeight(left) - validWeight(right))
      let learned = left < calibrations.count && calibrations[left].isFinite
        ? min(0.12, max(-0.12, calibrations[left])) * cell : 0
      let cap = cell * combinedLimit
      result.append(midpoint + min(cap, max(-cap, predictiveShift + learned)))
    }
    result.append(width)
    return result
  }

  static func keyIndex(
    at position: Double, width: Double, keyCount: Int, horizontalInset: Double,
    weights: [Double] = [], calibrations: [Double] = []
  ) -> Int? {
    guard position.isFinite, position >= 0, position <= width else { return nil }
    let edges = boundaries(
      width: width, keyCount: keyCount, horizontalInset: horizontalInset,
      weights: weights, calibrations: calibrations
    )
    guard edges.count == keyCount + 1 else { return nil }
    var low = 0
    var high = keyCount
    while low < high {
      let mid = (low + high) / 2
      if position < edges[mid + 1] { high = mid } else { low = mid + 1 }
    }
    return min(low, keyCount - 1)
  }

  static func visibleKeyBounds(
    width: Double, keyCount: Int, horizontalInset: Double, index: Int
  ) -> ClosedRange<Double>? {
    guard width > 0, keyCount > 0, index >= 0, index < keyCount else { return nil }
    let inset = min(max(0, horizontalInset), width * 0.35)
    let cell = (width - 2 * inset) / Double(keyCount)
    let left = inset + Double(index) * cell + visibleGap / 2
    let right = inset + Double(index + 1) * cell - visibleGap / 2
    return left...max(left, right)
  }
}

enum KeyTouchPrediction {
  static func weights(
    typed: String?, completions: [String], row: [String]
  ) -> [Double] {
    guard let typed, !typed.isEmpty else { return Array(repeating: 0, count: row.count) }
    let prefix = typed.lowercased()
    var counts = [String: Double]()
    for word in completions.prefix(24) {
      let lower = word.lowercased().filter { $0.isLetter }
      guard lower.hasPrefix(prefix), lower.count > prefix.count else { continue }
      let position = lower.index(lower.startIndex, offsetBy: prefix.count)
      let next = String(lower[position])
      counts[next, default: 0] += 1
    }
    let peak = counts.values.max() ?? 0
    guard peak > 0 else { return Array(repeating: 0, count: row.count) }
    return row.map { min(1, (counts[$0.lowercased()] ?? 0) / peak) }
  }
}

// One row owns one gesture at a time, but overlapping contacts are retained
// until their real terminal event. Nothing is committed on touch-down alone.
struct KeyTouchRollover {
  enum Action: Equatable {
    case began(CGPoint)
    case moved(CGPoint, from: CGPoint)
    case ended(CGPoint)
    case cancelled

    static func == (lhs: Self, rhs: Self) -> Bool {
      func samePoint(_ a: CGPoint, _ b: CGPoint) -> Bool {
        a.x == b.x && a.y == b.y
      }
      switch (lhs, rhs) {
      case (.began(let a), .began(let b)), (.ended(let a), .ended(let b)):
        return samePoint(a, b)
      case (.moved(let a, let aStart), .moved(let b, let bStart)):
        return samePoint(a, b) && samePoint(aStart, bStart)
      case (.cancelled, .cancelled): return true
      default: return false
      }
    }
  }

  private struct Contact {
    let id: UInt64
    let origin: CGPoint
    var moves = [CGPoint]()
    var release: CGPoint?
  }

  static let capacity = 32
  private var contacts = [Contact]()
  var count: Int { contacts.count }

  mutating func begin(_ id: UInt64, at point: CGPoint) -> [Action]? {
    guard contacts.count < Self.capacity,
          !contacts.contains(where: { $0.id == id }) else { return nil }
    let isFirst = contacts.isEmpty
    contacts.append(Contact(id: id, origin: point))
    return isFirst ? [.began(point)] : []
  }

  mutating func move(_ id: UInt64, to point: CGPoint) -> [Action] {
    guard let index = contacts.firstIndex(where: { $0.id == id }),
          contacts[index].release == nil else { return [] }
    if index == 0 { return [.moved(point, from: contacts[0].origin)] }
    // Bound a waiting contact's transient path just like the swipe decoder.
    if contacts[index].moves.count < 384 {
      contacts[index].moves.append(point)
    } else {
      contacts[index].moves[383] = point
    }
    return []
  }

  mutating func end(_ releases: [(UInt64, CGPoint)]) -> [Action] {
    for (id, point) in releases {
      if let index = contacts.firstIndex(where: { $0.id == id }),
         contacts[index].release == nil {
        contacts[index].release = point
      }
    }
    guard let point = contacts.first?.release else { return [] }
    contacts.removeFirst()
    return [.ended(point)] + promoteWaiting()
  }

  mutating func cancel(_ ids: Set<UInt64>) -> [Action] {
    let cancelsCurrent = contacts.first.map { ids.contains($0.id) } ?? false
    contacts.removeAll { ids.contains($0.id) }
    return cancelsCurrent ? [.cancelled] + promoteWaiting() : []
  }

  mutating func reset() { contacts.removeAll(keepingCapacity: true) }

  private mutating func promoteWaiting() -> [Action] {
    var actions = [Action]()
    while let next = contacts.first {
      actions.append(.began(next.origin))
      actions.append(contentsOf: next.moves.map { .moved($0, from: next.origin) })
      if let release = next.release {
        actions.append(.ended(release))
        contacts.removeFirst()
      } else {
        contacts[0].moves.removeAll(keepingCapacity: false)
        break
      }
    }
    return actions
  }
}
