import Foundation

@main
struct VerifyMicrophonePress {
  @MainActor static func main() async {
    await verifyHandoff()
    var gesture = MicrophonePressPolicy()
    precondition(!gesture.isActive)
    precondition(gesture.begin(at: 10, state: .idle))
    precondition(gesture.isActive)
    precondition(!gesture.begin(at: 10.02, state: .idle))
    precondition(!gesture.activateHold(at: 10.2))
    precondition(gesture.release(at: 10.21) == .tap)
    precondition(!gesture.isActive)
    precondition(gesture.release(at: 10.5) == .none)

    precondition(gesture.begin(at: 20, state: .idle))
    precondition(gesture.activateHold(at: 20.3))
    precondition(!gesture.activateHold(at: 20.4))
    precondition(gesture.release(at: 21.8) == .stop)

    precondition(gesture.begin(at: 30, state: .idle))
    precondition(gesture.release(at: 30.4) == .startThenStop)

    precondition(gesture.begin(at: 40, state: .recording))
    precondition(!gesture.activateHold(at: 40.4))
    precondition(gesture.release(at: 40.5) == .stop)

    precondition(gesture.begin(at: 50, state: .recording))
    precondition(gesture.release(at: 50.1) == .tap)
    precondition(gesture.begin(at: 60, state: .starting))
    precondition(gesture.release(at: 60.5) == .stop)
    precondition(gesture.begin(at: 70, state: .locked))
    precondition(gesture.release(at: 70.5) == .tap)
    precondition(gesture.begin(at: 80, state: .idle))
    gesture.cancel()
    precondition(gesture.release(at: 81) == .none)

    precondition(gesture.begin(at: 90, state: .idle, holdThreshold: 0.6))
    precondition(!gesture.activateHold(at: 90.3))
    precondition(gesture.release(at: 90.4) == .tap)
    precondition(gesture.begin(at: 100, state: .idle, holdThreshold: 0.2))
    precondition(gesture.activateHold(at: 100.21))
    precondition(gesture.release(at: 100.3) == .stop)
    precondition(gesture.begin(at: 110, state: .idle, holdThreshold: 0.6))
    precondition(gesture.release(at: 110.7) == .startThenStop)
    precondition(gesture.begin(at: 120, state: .recording, holdThreshold: 0.6))
    precondition(gesture.release(at: 120.3) == .tap)

    let suite = "altboard.test.mic.hold." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { fatalError("No test defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }
    precondition(!MicrophoneHoldStopIntent.request(for: nil, defaults: defaults))
    precondition(MicrophoneHoldStopIntent.request(for: "session-a", defaults: defaults))
    precondition(!MicrophoneHoldStopIntent.consume(for: "session-b", defaults: defaults))
    precondition(MicrophoneHoldStopIntent.isRequested(for: "session-a", defaults: defaults))
    precondition(MicrophoneHoldStopIntent.consume(for: "session-a", defaults: defaults))
    precondition(!MicrophoneHoldStopIntent.consume(for: "session-a", defaults: defaults))
    precondition(MicrophoneHoldStopIntent.request(for: "old-session", defaults: defaults))
    MicrophoneHoldStopIntent.clear(defaults: defaults)
    precondition(!MicrophoneHoldStopIntent.isRequested(for: "old-session", defaults: defaults))

    let token = UUID().uuidString
    let field = UUID()
    let fingerprint = DictationRequestPolicy.destinationFingerprint(
      sessionToken: token, document: field
    )
    precondition(fingerprint != nil)
    precondition(DictationRequestPolicy.isSameDestination(
      sessionToken: token, document: field, fingerprint: fingerprint
    ))
    precondition(!DictationRequestPolicy.isSameDestination(
      sessionToken: token, document: UUID(), fingerprint: fingerprint
    ))
    precondition(!DictationRequestPolicy.isSameDestination(
      sessionToken: UUID().uuidString, document: field, fingerprint: fingerprint
    ))
    precondition(!DictationRequestPolicy.isSameDestination(
      sessionToken: token, document: nil, fingerprint: fingerprint
    ))
    precondition(DictationRequestPolicy.destinationFingerprint(
      sessionToken: nil, document: field
    ) == nil)
    let epoch = UUID()
    let focused = DictationRequestPolicy.Focus(
      document: field, epoch: epoch, before: "粵語 und English", after: " Ende"
    )
    precondition(focused.matches(focused))
    precondition(!focused.matches(nil))
    precondition(!focused.matches(.init(
      document: UUID(), epoch: epoch, before: "粵語 und English", after: " Ende"
    )))
    precondition(!focused.matches(.init(
      document: field, epoch: UUID(), before: "粵語 und English", after: " Ende"
    )))
    precondition(!focused.matches(.init(
      document: field, epoch: epoch, before: "粵語 und", after: " English Ende"
    )))
    precondition(!focused.matches(.init(
      document: field, epoch: epoch, before: "粵語 und English", after: " Start"
    )))
    let origin = DictationRequestPolicy.originProcessMarker(
      token: token, process: (pid: 1234, version: 7)
    )
    precondition(origin != nil)
    precondition(DictationRequestPolicy.originProcessMarker(
      token: token, process: (pid: 1234, version: 7)
    ) == origin)
    precondition(DictationRequestPolicy.originProcessMarker(
      token: token, process: (pid: 1235, version: 7)
    ) != origin)
    precondition(DictationRequestPolicy.originProcessMarker(
      token: nil, process: (pid: 1234, version: 7)
    ) == nil)
    precondition(LiveDictationChunkPolicy.firstWindowOptions.first == 1_600)
    precondition(LiveDictationChunkPolicy.retryFirstWindow(after: 1_600) == 3_200)
    typealias Windows = LiveDictationChunkPolicy
    precondition(Windows.readyWindow(requested: 1_600, available: 18_000) == 16_000)
    precondition(Windows.readyWindow(requested: 8_000, available: 2_000) == 8_000)
    precondition(Windows.readyWindow(requested: 3_200, available: 80_000) == 24_000)
    precondition(Windows.samples(isQwen: false, hasAttemptedFirst: false) == 24_000)
    precondition(Windows.samples(isQwen: false, hasAttemptedFirst: true) == 48_000)
    let gib: UInt64 = 1_073_741_824
    precondition(LiveDictationChunkPolicy.defaultFirstWindowSamples(physicalMemoryBytes: 12 * gib) == 1_600)
    precondition(LiveDictationChunkPolicy.defaultFirstWindowSamples(physicalMemoryBytes: 8 * gib) == 3_200)
    precondition(LiveDictationChunkPolicy.defaultFirstWindowSamples(physicalMemoryBytes: 6 * gib) == 8_000)
    precondition(LiveDictationChunkPolicy.defaultFirstWindowSamples(physicalMemoryBytes: 4 * gib) == 24_000)
    precondition(DictationRequestPolicy.shouldRequestWarmSession(
      keyboardActive: false, appActive: true, heartbeat: 1, now: 10,
      practiceFocused: false
    ))
    precondition(DictationRequestPolicy.shouldRequestWarmSession(
      keyboardActive: false, appActive: false, heartbeat: 9.5, now: 10,
      practiceFocused: false
    ))
    precondition(!DictationRequestPolicy.shouldRequestWarmSession(
      keyboardActive: false, appActive: false, heartbeat: 1, now: 10,
      practiceFocused: false
    ))
    precondition(DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
      requestToken: token, currentToken: token, cancelled: false,
      acknowledged: false, heartbeat: 1, now: 10
    ))
    precondition(!DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
      requestToken: token, currentToken: token, cancelled: false,
      acknowledged: false, heartbeat: 9.5, now: 10
    ))
    precondition(!DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
      requestToken: token, currentToken: token, cancelled: false,
      acknowledged: true, heartbeat: 1, now: 10
    ))
    precondition(!DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
      requestToken: token, currentToken: token, cancelled: true,
      acknowledged: false, heartbeat: 1, now: 10
    ))
    precondition(!DictationRequestPolicy.shouldRestartUnacknowledgedRecording(
      requestToken: token, currentToken: UUID().uuidString, cancelled: false,
      acknowledged: false, heartbeat: 1, now: 10
    ))
    print("Microphone tap, hold, release and token-scoped stop checks passed")
  }

  @MainActor private final class Decoder {
    var busy = true
  }

  @MainActor private static func verifyHandoff() async {
    let gate = SpeechWorkerGate()
    let clock = ContinuousClock()
    let expired = await gate.wait(until: clock.now.advanced(by: .milliseconds(5)))
    precondition(!expired)
    let cancelled = Task { @MainActor in
      await gate.wait(until: clock.now.advanced(by: .seconds(4)))
    }
    await Task.yield()
    cancelled.cancel()
    let result = await cancelled.value
    precondition(!result)
    gate.signal()
    let stale = await gate.wait(until: clock.now.advanced(by: .milliseconds(5)))
    precondition(!stale)

    func median(_ values: [Double]) -> Double {
      let sorted = values.sorted()
      let mid = sorted.count / 2
      return (sorted[mid - 1] + sorted[mid]) / 2
    }
    for polling in [true, false] {
      var waits = [Double]()
      var totals = [Double]()
      for _ in 0..<5 {
        for delay in [5, 55, 25, 85, 45, 95, 35, 75, 15, 65] {
          let decoder = Decoder()
          let started = ProcessInfo.processInfo.systemUptime
          let worker = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delay))
            let released = ProcessInfo.processInfo.systemUptime
            decoder.busy = false
            gate.signal()
            return released
          }
          let deadline = clock.now.advanced(by: .seconds(4))
          while decoder.busy && clock.now < deadline {
            if polling {
              try? await Task.sleep(for: .milliseconds(100))
            } else {
              let signalled = await gate.wait(until: deadline)
              precondition(signalled)
            }
          }
          precondition(!decoder.busy)
          let released = await worker.value
          let resumed = ProcessInfo.processInfo.systemUptime
          waits.append((resumed - released) * 1000)
          totals.append((resumed - started) * 1000)
        }
      }
      print("Speech handoff polling=\(polling) n=\(totals.count) median_ms=\(median(waits)) stop_ms=\(median(totals))")
    }
  }
}
