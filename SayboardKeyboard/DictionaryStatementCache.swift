import SQLite3

// Read-only dictionaries use a small set of SQL templates repeatedly while
// typing. Reuse prepared statements, never candidate results or raw text.
// Each dictionary owns one non-Sendable cache. Main dictionaries stay on the
// main actor; the background phonetic dictionary is owned by its own actor.
// All statement use is synchronous and never crosses executor boundaries.
final class DictionaryStatementCache {
  private final class Entry {
    let handle: OpaquePointer
    var inUse = false
    init(_ handle: OpaquePointer) { self.handle = handle }
    deinit { _ = sqlite3_finalize(handle) }
  }

  private let capacity = 32
  private var connection: OpaquePointer?
  private var entries = [String: Entry]()
  private var insertionOrder = [String]()

  func withStatement<T>(_ database: OpaquePointer, sql: String,
                        _ body: (OpaquePointer) -> T) -> T? {
    if self.connection != database {
      self.entries.removeAll()
      self.insertionOrder.removeAll()
      self.connection = database
    }
    let entry: Entry
    let previous = self.entries[sql]
    if let cached = previous, !cached.inUse {
      entry = cached
    } else {
      var statement: OpaquePointer?
      guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
            let statement else {
        sqlite3_finalize(statement)
        return nil
      }
      entry = Entry(statement)
      // The current callers are non-reentrant. If a future caller nests the
      // same template, give it an uncached statement, not the active cursor.
      if previous == nil {
        if self.entries.count >= self.capacity, let oldest = self.insertionOrder.first {
          self.entries.removeValue(forKey: oldest)
          self.insertionOrder.removeFirst()
        }
        self.entries[sql] = entry
        self.insertionOrder.append(sql)
      }
    }
    entry.inUse = true
    defer {
      entry.inUse = false
      // No bound text survives a query, including errors or an early return.
      let reset = sqlite3_reset(entry.handle)
      let clear = sqlite3_clear_bindings(entry.handle)
      if (reset != SQLITE_OK || clear != SQLITE_OK) && self.entries[sql] === entry {
        self.entries.removeValue(forKey: sql)
        self.insertionOrder.removeAll { $0 == sql }
      }
    }
    return body(entry.handle)
  }
}

