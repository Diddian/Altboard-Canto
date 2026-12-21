
import os

final class AudioBufferAccumulator: Sendable {

  var samples: [Float] {
    self.buffer.withLock { $0.snapshot() }
  }

  var sampleCount: Int {
    self.buffer.withLock { $0.count }
  }

  var droppedSampleCount: Int {
    self.buffer.withLock { $0.droppedSamples }
  }

  init(maximumUnreadSamples: Int? = nil) {
    self.buffer = OSAllocatedUnfairLock(
      initialState: AudioSampleQueue(maximumUnreadSamples: maximumUnreadSamples)
    )
  }

  func append(_ newSamples: [Float]) {
    let ready = self.buffer.withLock { queue in
      queue.append(newSamples)
      return queue.takeReadyWaiter()
    }
    ready?.completion.continuation.finish()
  }

  @MainActor
  func waitForSamples(_ minimum: Int) async {
    guard !Task.isCancelled else { return }
    let next = AudioSampleQueue.Waiter(minimum: minimum)
    let ready = self.buffer.withLock { queue in queue.installWaiter(next) }
    ready?.completion.continuation.finish()
    defer { self.buffer.withLock { $0.cancelWaiter(next.id) } }
    for await _ in next.completion.stream { break }
  }

  func chunk(from offset: Int, count: Int) -> [Float]? {
    guard offset >= 0, count > 0, count <= 16_000 * 20 else { return nil }
    return self.buffer.withLock { $0.chunk(from: offset, count: count) }
  }

  func consume(count: Int) -> [Float]? {
    guard count > 0, count <= 16_000 * 20 else { return nil }
    return self.buffer.withLock { $0.consume(count: count) }
  }

  func consumeAll() -> [Float] {
    let (samples, pending) = self.buffer.withLock { queue in
      (queue.consumeAll(), queue.removeWaiter())
    }
    pending?.completion.continuation.finish()
    return samples
  }

  func reset() {
    let pending = self.buffer.withLock { queue in
      queue.reset()
      return queue.removeWaiter()
    }
    pending?.completion.continuation.finish()
  }

  private let buffer: OSAllocatedUnfairLock<AudioSampleQueue>
}
