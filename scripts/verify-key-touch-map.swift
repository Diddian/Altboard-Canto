import Foundation

@main
struct VerifyKeyTouchMap {
  static func main() {
    let count = 10
    let width = 390.0
    let inset = 6.67
    let edges = KeyTouchMap.boundaries(width: width, keyCount: count, horizontalInset: inset)
    precondition(edges.count == count + 1)
    precondition(edges.first == 0 && edges.last == width)
    for i in 1..<edges.count { precondition(edges[i] > edges[i-1]) }
    for x in stride(from: 0.0, through: width, by: 0.25) {
      precondition(KeyTouchMap.keyIndex(at: x, width: width, keyCount: count,
                                       horizontalInset: inset) != nil)
    }
    precondition(KeyTouchMap.keyIndex(at: -1, width: width, keyCount: count,
                                     horizontalInset: inset) == nil)
    precondition(KeyTouchMap.keyIndex(at: 0, width: width, keyCount: count,
                                     horizontalInset: inset) == 0)
    precondition(KeyTouchMap.keyIndex(at: width, width: width, keyCount: count,
                                     horizontalInset: inset) == count-1)

    var left = Array(repeating: 0.0, count: count)
    left[2] = 1
    let boosted = KeyTouchMap.boundaries(
      width: width, keyCount: count, horizontalInset: inset, weights: left
    )
    precondition(boosted[3] > edges[3])
    let cell = (width - 2 * inset) / Double(count)
    for i in 1..<count {
      precondition(abs(boosted[i]-edges[i]) <= cell * 0.18 + 0.00001)
    }
    var calibrated = Array(repeating: 0.0, count: count - 1)
    calibrated[2] = -0.12
    let adjusted = KeyTouchMap.boundaries(
      width: width, keyCount: count, horizontalInset: inset,
      calibrations: calibrated
    )
    precondition(adjusted[3] < edges[3], "right-hand correction expands right key")
    for i in 1..<count {
      precondition(adjusted[i] > adjusted[i - 1])
      precondition(abs(adjusted[i] - edges[i]) <= cell * 0.18 + 0.00001)
    }
    let weights = KeyTouchPrediction.weights(
      typed: "hel", completions: ["hello", "help", "helmet"], row: ["l", "p", "x"]
    )
    precondition(weights[0] > weights[2] && weights[1] > weights[2])
    precondition(KeyTouchPrediction.weights(
      typed: nil, completions: ["hello"], row: ["h"]
    ) == [0])
    print("Key touch map: gap coverage, bounding, prediction and edge cases pass")
    verifyRollover()
  }

  static func verifyRollover() {
    typealias Action = KeyTouchRollover.Action
    let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 40, y: 20)
    let c = CGPoint(x: 70, y: 20), moved = CGPoint(x: 42, y: 21)
    var row = KeyTouchRollover()

    // One ordinary tap; no output until actual release.
    precondition(row.begin(1, at: a) == [.began(a)])
    precondition(row.end([(1, a)]) == [.ended(a)] && row.count == 0)

    // Two thumbs in one row, second releases first: preserve down order.
    precondition(row.begin(2, at: a) == [.began(a)])
    precondition(row.begin(3, at: b) == [])
    precondition(row.end([(3, b)]) == [])
    precondition(row.end([(2, a)]) == [.ended(a), .began(b), .ended(b)])
    precondition(row.count == 0)

    // First releases first: promote the still-down finger, including movement.
    precondition(row.begin(4, at: a) == [.began(a)])
    precondition(row.begin(5, at: b) == [])
    precondition(row.move(5, to: moved) == [])
    precondition(row.end([(4, a)]) == [.ended(a), .began(b), .moved(moved, from: b)])
    precondition(row.move(5, to: c) == [.moved(c, from: b)])
    precondition(row.end([(5, c)]) == [.ended(c)])

    // Batch release order is irrelevant; all completed taps arrive once.
    precondition(row.begin(6, at: a) == [.began(a)])
    precondition(row.begin(7, at: b) == [])
    precondition(row.begin(8, at: c) == [])
    precondition(row.end([(8, c), (6, a), (7, b)]) ==
      [.ended(a), .began(b), .ended(b), .began(c), .ended(c)])
    precondition(row.end([(8, c)]) == [])

    // Cancel only the primary; a genuinely released waiting key still commits.
    precondition(row.begin(9, at: a) == [.began(a)])
    precondition(row.begin(10, at: b) == [])
    precondition(row.end([(10, b)]) == [])
    precondition(row.cancel([9]) == [.cancelled, .began(b), .ended(b)])

    // Simultaneous cancellation must not replay cancelled fingers.
    precondition(row.begin(11, at: a) == [.began(a)])
    precondition(row.begin(12, at: b) == [])
    precondition(row.cancel([11, 12]) == [.cancelled] && row.count == 0)
    precondition(row.end([(11, a), (12, b)]) == [])

    // Cancel a waiting contact without disturbing the current gesture.
    precondition(row.begin(13, at: a) == [.began(a)])
    precondition(row.begin(14, at: b) == [])
    precondition(row.cancel([14]) == [])
    precondition(row.move(13, to: c) == [.moved(c, from: a)])
    precondition(row.end([(13, c)]) == [.ended(c)])

    // Keyboard replacement or dismissal invalidates every pending event.
    precondition(row.begin(15, at: a) == [.began(a)])
    precondition(row.begin(16, at: b) == [])
    row.reset()
    precondition(row.end([(15, a), (16, b)]) == [] && row.count == 0)
    precondition(row.begin(17, at: c) == [.began(c)])
    precondition(row.end([(17, c)]) == [.ended(c)])

    // No duplicate begin, bounded queue, and recovery after pressure.
    for i in 0..<KeyTouchRollover.capacity {
      precondition(row.begin(UInt64(100 + i), at: a) != nil)
    }
    precondition(row.begin(100, at: a) == nil)
    precondition(row.begin(200, at: b) == nil)
    precondition(row.end((0..<KeyTouchRollover.capacity).reversed().map {
      (UInt64(100 + $0), a)
    }).filter { $0 == Action.ended(a) }.count == KeyTouchRollover.capacity)
    precondition(row.count == 0)

    // Sustained rollover: 1,000 pairs, out-of-order releases, no lost/extra taps.
    var committed = 0
    for i in 0..<1000 {
      let id = UInt64(1000 + i * 2)
      precondition(row.begin(id, at: a) == [.began(a)])
      precondition(row.begin(id + 1, at: b) == [])
      precondition(row.end([(id + 1, b)]) == [])
      let actions = row.end([(id, a)])
      precondition(actions == [.ended(a), .began(b), .ended(b)])
      committed += actions.filter { if case .ended = $0 { return true }; return false }.count
    }
    precondition(committed == 2000 && row.count == 0)
    print("Key touch rollover: 2,000 rapid overlapping taps; order, cancellation and reset pass")
  }

}
