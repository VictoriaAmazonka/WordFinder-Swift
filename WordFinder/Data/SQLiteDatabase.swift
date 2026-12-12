import Foundation
import SQLite3

/// Thin wrapper over the system SQLite library. All values are bound as parameters.
/// (The plan suggested GRDB; plain SQLite keeps the app free of third-party packages
/// and is enough for a handful of simple queries.)
final class SQLiteDatabase {
    enum Value {
        case int(Int)
        case text(String)
        case null
    }

    struct DatabaseError: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    struct Row {
        fileprivate let statement: OpaquePointer

        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func bool(_ column: Int32) -> Bool { sqlite3_column_int64(statement, column) != 0 }
        func optionalInt(_ column: Int32) -> Int? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : int(column)
        }
        func string(_ column: Int32) -> String {
            guard let text = sqlite3_column_text(statement, column) else { return "" }
            return String(cString: text)
        }
    }

    nonisolated(unsafe) private var handle: OpaquePointer?  // only closed in deinit
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: String, readOnly: Bool = false) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        if sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open database"
            sqlite3_close(handle)
            handle = nil
            throw DatabaseError(message: message)
        }
    }

    deinit {
        sqlite3_close(handle)
    }

    @discardableResult
    func execute(_ sql: String, _ values: [Value] = []) throws -> Int {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW { code = sqlite3_step(statement) }
        guard code == SQLITE_DONE else { throw error() }
        return Int(sqlite3_changes(handle))
    }

    func query<T>(_ sql: String, _ values: [Value] = [], map: (Row) throws -> T) throws -> [T] {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        var rows: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_ROW {
                rows.append(try map(Row(statement: statement)))
            } else if code == SQLITE_DONE {
                return rows
            } else {
                throw error()
            }
        }
    }

    func scalarInt(_ sql: String, _ values: [Value] = []) throws -> Int? {
        try query(sql, values) { $0.optionalInt(0) }.first ?? nil
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            _ = try? execute("ROLLBACK")
            throw error
        }
    }

    var userVersion: Int {
        get { (try? scalarInt("PRAGMA user_version")) ?? 0 }
    }

    func setUserVersion(_ version: Int) throws {
        // PRAGMA cannot take bound parameters; the value is an Int, never user input.
        try execute("PRAGMA user_version = \(version)")
    }

    func tableExists(_ name: String) throws -> Bool {
        try scalarInt("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?", [.text(name)]) ?? 0 > 0
    }

    // MARK: - Private

    private func prepare(_ sql: String, _ values: [Value]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw error()
        }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .int(let number): sqlite3_bind_int64(statement, index, Int64(number))
            case .text(let text): sqlite3_bind_text(statement, index, text, -1, Self.transient)
            case .null: sqlite3_bind_null(statement, index)
            }
        }
        return statement
    }

    private func error() -> DatabaseError {
        DatabaseError(message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown SQLite error")
    }
}
