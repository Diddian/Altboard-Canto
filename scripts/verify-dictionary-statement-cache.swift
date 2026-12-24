import Foundation
import SQLite3

@main
struct VerifyDictionaryStatementCache {
  @MainActor static func main() {
    var raw: OpaquePointer?
    precondition(sqlite3_open(":memory:", &raw) == SQLITE_OK)
    guard let db = raw else { preconditionFailure("Database not opened") }
    defer { sqlite3_close_v2(db) }
    do {
      let cache = DictionaryStatementCache()
      let sql = "SELECT ?"
      for number in [1, 7, 42, -1, 123] {
        let result = cache.withStatement(db, sql: sql) { stmt in
          precondition(sqlite3_bind_int(stmt, 1, Int32(number)) == SQLITE_OK)
          precondition(sqlite3_step(stmt) == SQLITE_ROW)
          return sqlite3_column_int(stmt, 0)
        }
        precondition(result == Int32(number))
      }
      let cleared = cache.withStatement(db, sql: sql) { stmt in
        precondition(sqlite3_step(stmt) == SQLITE_ROW)
        return sqlite3_column_type(stmt, 0)
      }
      precondition(cleared == SQLITE_NULL, "Old input leaked into the next lookup")
      let nested = cache.withStatement(db, sql: sql) { stmt in
        sqlite3_bind_int(stmt, 1, 11)
        let inner = cache.withStatement(db, sql: sql) { innerStmt in
          sqlite3_bind_int(innerStmt, 1, 22)
          precondition(sqlite3_step(innerStmt) == SQLITE_ROW)
          return sqlite3_column_int(innerStmt, 0)
        }
        precondition(inner == 22)
        precondition(sqlite3_step(stmt) == SQLITE_ROW)
        return sqlite3_column_int(stmt, 0)
      }
      precondition(nested == 11, "Nested read replaced the active cursor")
      let invalid = cache.withStatement(db, sql: "invalid SQL") { _ in true }
      precondition(invalid == nil)
      for number in 0..<40 {
        let value = cache.withStatement(db, sql: "SELECT \(number)") { stmt in
          precondition(sqlite3_step(stmt) == SQLITE_ROW)
          return sqlite3_column_int(stmt, 0)
        }
        precondition(value == Int32(number))
      }
      var count = 0
      var cursor = sqlite3_next_stmt(db, nil)
      while let statement = cursor {
        count += 1
        cursor = sqlite3_next_stmt(db, statement)
      }
      precondition(count <= 32, "Unbounded prepared statements")
    }
    precondition(sqlite3_next_stmt(db, nil) == nil, "Cached statements were not finalized")
    print("Dictionary statement reuse: binding reset, nested cursor, error and bounded lifetime PASS")
  }
}
