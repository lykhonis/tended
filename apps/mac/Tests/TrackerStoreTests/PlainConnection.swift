import SQLite3

struct PlainSQLError: Error {
  let statement: String
  let message: String
}

/// A connection of its own to the database file, on SQLite's C interface. A statement waits up to five seconds for a
/// lock of another connection, as `TrackerDatabase` does, so that a `COMMIT` during another connection's short read is
/// not refused at once. It sets no other pragma.
final class PlainConnection {
  private static let lockWaitMilliseconds: Int32 = 5_000

  private let handle: OpaquePointer

  init(path: String) throws {
    var opened: OpaquePointer?
    let code = sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE, nil)
    guard code == SQLITE_OK, let opened, sqlite3_busy_timeout(opened, Self.lockWaitMilliseconds) == SQLITE_OK else {
      sqlite3_close(opened)
      throw PlainSQLError(statement: "open", message: "open failed with code \(code)")
    }
    handle = opened
  }

  deinit {
    sqlite3_close(handle)
  }

  /// Runs one statement and returns how many rows it changed.
  @discardableResult
  func execute(_ sql: String) throws -> Int {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw lastError(sql) }
    return Int(sqlite3_changes(handle))
  }

  func rows(_ sql: String) throws -> [[String?]] {
    var prepared: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK else { throw lastError(sql) }
    defer { sqlite3_finalize(prepared) }
    var rows: [[String?]] = []
    while true {
      switch sqlite3_step(prepared) {
      case SQLITE_ROW:
        rows.append(
          (0..<sqlite3_column_count(prepared)).map { column in
            sqlite3_column_text(prepared, column).map { String(cString: $0) }
          })
      case SQLITE_DONE: return rows
      default: throw lastError(sql)
      }
    }
  }

  /// Every column of every row, as SQL literals, so two dumps are equal only when the stored bytes are.
  func dump(_ table: String) throws -> [[String?]] {
    let columns = try rows("SELECT name FROM pragma_table_info('\(table)')").compactMap { $0[0] }
    return try rows("SELECT \(columns.map { "quote(\"\($0)\")" }.joined(separator: ", ")) FROM \(table) ORDER BY rowid")
  }

  private func lastError(_ sql: String) -> PlainSQLError {
    PlainSQLError(statement: sql, message: String(cString: sqlite3_errmsg(handle)))
  }
}
