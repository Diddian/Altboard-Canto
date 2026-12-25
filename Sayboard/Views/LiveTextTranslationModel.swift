import Foundation
import Observation

/// Text never leaves this in-memory draft. A new edit invalidates every older
/// receipt immediately; cancellation alone is not sufficient for native inference.
@MainActor @Observable
final class LiveTextTranslationModel {
  enum State: Equatable {
    case empty, selectingLanguages, waiting, translating, busy
    case result(String), failed(String)
  }
  struct Request: Equatable, Sendable {
    let source: String
    let sourceCode: String
    let targetCode: String
    let delayMilliseconds: Int
    let modelCode: String
  }
  enum Receipt: Sendable { case result(String), failed(String), busy }
  private(set) var state: State = .empty
  private(set) var currentRequest: Request?
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var task: Task<Void, Never>?

  static func boundedDelay(_ milliseconds: Int) -> Int { min(2000, max(100, milliseconds)) }

  func submit(_ request: Request, translate: @escaping @MainActor (Request) async -> Receipt) {
    let previous = self.task
    previous?.cancel()
    let id = UUID()
    self.generation = id
    self.currentRequest = request
    guard !request.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      self.state = .empty
      return
    }
    guard request.sourceCode != request.targetCode else {
      self.state = .selectingLanguages
      return
    }
    self.state = .waiting
    self.task = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(Self.boundedDelay(request.delayMilliseconds))) }
      catch { /* Still await the prior owner so later requests cannot jump the queue. */ }
      // A cancelled inference may still be releasing the existing shared model.
      // Wait for that owner before another request attempts inference.
      await previous?.value
      guard !Task.isCancelled, self?.generation == id else { return }
      self?.state = .translating
      let receipt = await translate(request)
      guard !Task.isCancelled, self?.generation == id else { return }
      switch receipt {
      case .result(let output): self?.state = .result(output)
      case .failed(let reason): self?.state = .failed(reason)
      case .busy: self?.state = .busy
      }
    }
  }

  func cancel() {
    self.generation = UUID()
    self.task?.cancel()
    if self.state == .waiting || self.state == .translating { self.state = .empty }
  }
}
