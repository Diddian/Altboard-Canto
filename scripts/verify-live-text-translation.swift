import Foundation

/// Actual production request-controller smoke. Inference is injected, not claimed.
@main struct LiveTextTranslationSmoke {
  @MainActor final class Fixture {
    var calls: [String] = []
    var blocked: CheckedContinuation<LiveTextTranslationModel.Receipt, Never>?
    func translate(_ request: LiveTextTranslationModel.Request) async -> LiveTextTranslationModel.Receipt {
      self.calls.append(request.source)
      if request.source == "old" {
        return await withCheckedContinuation { self.blocked = $0 }
      }
      if request.source == "fail" { return .failed("Unavailable") }
      return .result("Output: " + request.source)
    }
  }
  @MainActor static func main() async {
    var passed = 0
    func check(_ condition: Bool, _ label: String) {
      guard condition else { fatalError("FAIL: " + label) }
      passed += 1
    }
    let model = LiveTextTranslationModel()
    let fixture = Fixture()
    func request(_ text: String, delay: Int = 100, source: String = "yue", target: String = "de") -> LiveTextTranslationModel.Request {
      .init(source: text, sourceCode: source, targetCode: target, delayMilliseconds: delay, modelCode: "fixture")
    }
    func submit(_ request: LiveTextTranslationModel.Request) {
      model.submit(request, translate: fixture.translate)
    }
    func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    func until(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
      for _ in 0..<200 { if condition() { return true }; await pause(10) }
      return condition()
    }
    submit(request("")); check(model.state == .empty, "empty no inference")
    submit(request("abc", source: "de", target: "de")); check(model.state == .selectingLanguages, "same language no inference")
    check(fixture.calls.isEmpty, "empty and same language zero calls")
    check(LiveTextTranslationModel.boundedDelay(-1) == 100 && LiveTextTranslationModel.boundedDelay(9000) == 2000, "delay bounds")
    submit(request("A", delay: 300)); await pause(100)
    submit(request("AB", delay: 300)); await pause(100)
    submit(request("ABC", delay: 300)); await pause(200)
    check(fixture.calls.isEmpty && model.state == .waiting, "coalesce before last 300ms")
    check(await until { model.state == .result("Output: ABC") }, "latest only accepted")
    check(fixture.calls == ["ABC"], "single call for three edits")
    submit(request("old")); check(await until { fixture.blocked != nil }, "old inference started")
    submit(request("middle")); await pause(30); submit(request("new")); await pause(150)
    check(fixture.calls == ["ABC", "old"], "new waits for previous cancelled native owner")
    check(model.state == .waiting, "old result is not shown for new request")
    fixture.blocked?.resume(returning: .result("STALE")); fixture.blocked = nil
    check(await until { model.state == .result("Output: new") }, "only current result accepted")
    check(fixture.calls == ["ABC", "old", "new"], "middle never inferred")
    submit(request("fail")); check(await until { model.state == .failed("Unavailable") }, "true failure visible")
    check(model.currentRequest?.source == "fail", "failed source kept")
    submit(request("blocked", delay: 300)); model.cancel(); await pause(350)
    check(!fixture.calls.contains("blocked") && model.state == .empty, "leave cancels pending")
    submit(request("old")); check(await until { fixture.blocked != nil }, "cancel in-flight fixture")
    submit(request("")); fixture.blocked?.resume(returning: .result("STALE")); fixture.blocked = nil
    await pause(30); check(model.state == .empty, "clearing invalidates inflight output")
    submit(request("automatic input", source: "auto", target: "de"))
    check(await until { model.state == .result("Output: automatic input") }, "Auto never triggers same-language skip")
    check(model.currentRequest?.sourceCode == "auto", "Auto source remains immutable in accepted receipt")
    print("\(passed) live text controller checks passed")
  }
}
