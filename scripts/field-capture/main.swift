import Foundation

func check(_ value: @autoclosure () -> Bool, _ label: String) {
  guard value() else { fatalError(label) }
  print("PASS \(label)")
}
let resolve = FieldCaptureSession.ContextGate.resolve
check(resolve(false, true, false, true, true) == nil, "secure/verification unavailable blocked")
check(resolve(true, false, false, true, true) == nil, "specialized field blocked")
check(resolve(true, true, true, true, true) == .hintContextHidden, "hint context hidden")
check(resolve(true, true, false, false, true) == .cachedMismatch, "cached mismatch")
check(resolve(true, true, false, true, false) == .restrictedPolicy, "policy hidden")
check(resolve(true, true, false, true, true) == .available, "verified ordinary field")
let fixture = FieldCaptureSession.Snapshot(traits: "default · send · none · no", contextGate: .available, before: .unavailable,
  after: .empty, selection: .nonempty, hasText: true, manualSuggestions: true,
  explicitLatinSuggestions: true, autoFillBar: false, autoCorrectionDisabled: true,
  capitalization: 1, typingLayout: "alphabetic", fullAccess: true)
var session = FieldCaptureSession(uptime: 100, date: Date(timeIntervalSince1970: 0))
check(session.record(.started, snapshot: fixture, uptime: 100) == nil, "start")
check(session.record(.phoneticLookup, snapshot: fixture, uptime: 100.12, count: 300, rank: -1, durationMs: 200_000) == nil, "bounded metadata")
check(session.items[1].count == 200 && session.items[1].rank == 0 && session.items[1].durationMs == 120_000, "clamped metadata")
check(session.record(.hostChanged, snapshot: fixture, uptime: 220) == .timeout, "timeout before append")
check(session.items.count == 2, "timeout no append")
let report = session.report(reason: .user)
let bytes = try FieldCaptureSession.encoded(report)
let decoded = try FieldCaptureSession.decode(bytes)
check(decoded.events == report.events && decoded.reason == .user, "roundtrip")
let json = String(decoding: bytes, as: UTF8.self)
check(json.contains("unavailable") && json.contains("nonempty") && json.contains("empty"), "context distinctions")
let dictionary = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
check(Set(dictionary.keys) == Set(["schemaVersion", "started", "reason", "events"]), "allowlist report schema")
let event = (dictionary["events"] as! [[String: Any]])[0]
check(Set(event.keys) == Set(["event", "elapsedMs", "snapshot"]), "allowlist event schema")
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: dir) }
try FieldCaptureSession.save(report, in: dir)
let readback = try FieldCaptureSession.load(from: dir)
check(readback?.events == report.events, "save/readback")
try FieldCaptureSession.save(session.report(reason: .hidden), in: dir)
let replaced = try FieldCaptureSession.load(from: dir)
check(replaced?.reason == .hidden, "one latest report")
try FieldCaptureSession.delete(from: dir)
let cleared = try FieldCaptureSession.load(from: dir)
check(cleared == nil, "delete")
var full = FieldCaptureSession(uptime: 0, date: Date())
for i in 0..<FieldCaptureSession.eventLimit - 1 { _ = full.record(.hostChanged, snapshot: fixture, uptime: Double(i) / 10) }
check(full.record(.hostChanged, snapshot: fixture, uptime: 25) == .capacity, "capacity stop")
check(full.record(.hostChanged, snapshot: fixture, uptime: 25) == .capacity && full.items.count == 240, "capacity never exceeded")
