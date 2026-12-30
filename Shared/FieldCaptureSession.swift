import Foundation

#if !APPSTORE
/// Deliberately excludes all host text, app names, raw candidate values and identifiers.
/// The user may separately provide a synthetic reproduction phrase in their bug report.
struct FieldCaptureSession {
  enum Event: String, Codable, Equatable {
    case started, hostChanged, selectionChanged, insertRequested, insertReturned, deleteRequested, deleteReturned
    case phoneticLookup, latinLookup, candidateSelected, candidateRejected, shapeLookup
  }
  enum Context: String, Codable, Equatable { case unavailable, empty, nonempty }
  enum ContextGate: String, Codable, Equatable {
    case available, restrictedPolicy, cachedMismatch, hintContextHidden
    static func resolve(verifiedNonSecure: Bool, eligible: Bool, taggedHint: Bool,
                        cachedMatches: Bool, cachedCanProbe: Bool) -> Self? {
      guard verifiedNonSecure, eligible else { return nil }
      if taggedHint { return .hintContextHidden }
      if !cachedMatches { return .cachedMismatch }
      if !cachedCanProbe { return .restrictedPolicy }
      return .available
    }
  }
  enum StopReason: String, Codable, Equatable {
    case user, timeout, capacity, fieldChanged, restricted, hidden, disabled, verificationUnavailable
  }
  struct Snapshot: Codable, Equatable {
    let traits: String // Fixed, redacted traits descriptor or generic restricted hint.
    let contextGate: ContextGate
    let before: Context
    let after: Context
    let selection: Context
    let hasText: Bool
    let manualSuggestions: Bool
    let explicitLatinSuggestions: Bool
    let autoFillBar: Bool
    let autoCorrectionDisabled: Bool
    let capitalization: Int
    let typingLayout: String
    let fullAccess: Bool
  }
  struct Item: Codable, Equatable {
    let event: Event
    let elapsedMs: Int
    let snapshot: Snapshot
    let count: Int?
    let rank: Int?
    let durationMs: Int?
  }
  struct Report: Codable {
    let schemaVersion: Int
    let started: Date
    let reason: StopReason
    let events: [Item]
  }
  enum Status: Equatable { case idle, recording, saved, failed, unavailable }
  static let eventLimit = 240
  static let durationLimit: TimeInterval = 120
  static let fileName = "keyboard-field-capture-v1.json"

  private let startUptime: TimeInterval
  private let started: Date
  private(set) var items: [Item] = []

  init(uptime: TimeInterval, date: Date) {
    self.startUptime = uptime
    self.started = date
  }
  mutating func record(_ event: Event, snapshot: Snapshot, uptime: TimeInterval,
                       count: Int? = nil, rank: Int? = nil, durationMs: Int? = nil) -> StopReason? {
    guard uptime - self.startUptime < Self.durationLimit else { return .timeout }
    guard self.items.count < Self.eventLimit else { return .capacity }
    self.items.append(Item(event: event,
      elapsedMs: max(0, Int((uptime - self.startUptime) * 1_000)), snapshot: snapshot,
      count: count.map { min(max(0, $0), 200) }, rank: rank.map { min(max(0, $0), 200) },
      durationMs: durationMs.map { min(max(0, $0), 120_000) }))
    return self.items.count == Self.eventLimit ? .capacity : nil
  }
  func report(reason: StopReason) -> Report {
    Report(schemaVersion: 1, started: self.started, reason: reason, events: self.items)
  }
  /// Explicitly requested diagnostic for an untagged ordinary field whose
  /// secure trait is unavailable. No field snapshot, keystroke or context is read.
  /// Actual protected/tagged or specialized fields receive no report at all.
  static func deniedStartReport(verificationUnknown: Bool, untaggedOrdinary: Bool,
                                date: Date) -> Report? {
    guard verificationUnknown, untaggedOrdinary else { return nil }
    return .init(schemaVersion: 1, started: date, reason: .verificationUnavailable, events: [])
  }
  static func encoded(_ report: Report) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    return try encoder.encode(report)
  }
  static func decode(_ data: Data) throws -> Report {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Report.self, from: data)
  }
  static func save(_ report: Report, in directory: URL) throws {
    let data = try encoded(report)
    let url = directory.appendingPathComponent(fileName)
    #if os(iOS)
    try data.write(to: url, options: [.atomic, .completeFileProtection])
    #else
    try data.write(to: url, options: .atomic)
    #endif
  }
  static func load(from directory: URL) throws -> Report? {
    let url = directory.appendingPathComponent(fileName)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try decode(Data(contentsOf: url))
  }
  static func delete(from directory: URL) throws {
    let url = directory.appendingPathComponent(fileName)
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    try FileManager.default.removeItem(at: url)
  }
}
#endif
