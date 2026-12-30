import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public struct SQLiteError: LocalizedError, CustomStringConvertible {
    public let message: String
    public var description: String { "SQLite: \(message)" }
    /// (Said as it is — "SQLite: database or disk is full" —, not as "The operation couldn't be completed".)
    public var errorDescription: String? { description }
}

/// Minimal SQLite wrapper. One connection per instance; callers serialize access.
final class SQLiteDB {
    private(set) var handle: OpaquePointer?

    init(path: String, readOnly: Bool) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
                             : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw SQLiteError(message: "\(msg) (\(path))")
        }
    }

    deinit { sqlite3_close_v2(handle) }

    /// Its file was put aside since it was opened: another put in its place (an index made again), or removed. The
    /// system's SQLite reads nothing more from it then ("disk I/O error"), and asks no more of it.
    var fileWasPutAside: Bool {
        var moved: Int32 = 0
        return sqlite3_file_control(handle, "main", SQLITE_FCNTL_HAS_MOVED, &moved) != SQLITE_OK || moved != 0
    }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "exec failed"
            sqlite3_free(err)
            throw SQLiteError(message: msg)
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError(message: String(cString: sqlite3_errmsg(handle)) + " in: \(sql)")
        }
        return SQLiteStatement(stmt, of: self)
    }
}

final class SQLiteStatement {
    private let stmt: OpaquePointer
    /// The connection it was prepared on, which stays open as long as it does. An index lets go of its connection
    /// first and of its statements after: closed under them, the system's SQLite put the close off and wrote an
    /// error in the log for the close and one more for each statement let go after it (a hundred lines at each start).
    private let db: SQLiteDB
    init(_ stmt: OpaquePointer, of db: SQLiteDB) { self.stmt = stmt; self.db = db }
    deinit { sqlite3_finalize(stmt) }

    func reset() { sqlite3_reset(stmt); sqlite3_clear_bindings(stmt) }
    func bind(_ i: Int32, _ s: String) { sqlite3_bind_text(stmt, i, s, -1, SQLITE_TRANSIENT) }
    func bind(_ i: Int32, _ v: Int) { sqlite3_bind_int64(stmt, i, Int64(v)) }
    func bind(_ i: Int32, _ s: String?) { if let s { bind(i, s) } else { sqlite3_bind_null(stmt, i) } }

    /// Returns true when a row is available.
    @discardableResult
    func step() throws -> Bool {
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        throw SQLiteError(message: "step failed (\(rc))")
    }

    func text(_ i: Int32) -> String {
        guard let p = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: p)
    }
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    /// nil for NULL or an empty string.
    func optionalText(_ i: Int32) -> String? {
        guard sqlite3_column_type(stmt, i) != SQLITE_NULL else { return nil }
        let t = text(i)
        return t.isEmpty ? nil : t
    }
}
