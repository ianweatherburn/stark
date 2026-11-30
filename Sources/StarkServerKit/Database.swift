import Foundation
import Logging
import NIOPosix
import SQLiteNIO

/// Stark's SQLite database. One connection, used from this actor only.
public actor Database {
    private let connection: SQLiteConnection
    private let logger: Logger

    public static func open(path: String?, logger: Logger) async throws -> Database {
        let storage: SQLiteConnection.Storage = path.map { .file(path: $0) } ?? .memory
        let connection = try await SQLiteConnection.open(storage: storage, logger: logger)
        let database = Database(connection: connection, logger: logger)
        try await database.migrate()
        return database
    }

    private init(connection: SQLiteConnection, logger: Logger) {
        self.connection = connection
        self.logger = logger
    }

    @discardableResult
    public func query(_ sql: String, _ binds: [SQLiteData] = []) async throws -> [SQLiteRow] {
        try await connection.query(sql, binds)
    }

    public func close() async throws {
        try await connection.close()
    }

    /// Ordered schema migrations. Append only; never edit a shipped migration.
    static let migrations: [String] = [
        """
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE owner (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            username TEXT NOT NULL,
            password_hash TEXT NOT NULL,
            created_at TEXT NOT NULL
        );
        CREATE TABLE sessions (
            id_hash TEXT PRIMARY KEY,
            created_at REAL NOT NULL,
            last_seen_at REAL NOT NULL,
            expires_at REAL NOT NULL,
            user_agent TEXT,
            ip TEXT
        );
        CREATE TABLE servers (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            remote_id TEXT,
            connections_json TEXT NOT NULL,
            credential_sealed TEXT NOT NULL,
            details_json TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE audit_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            at REAL NOT NULL,
            event TEXT NOT NULL,
            detail TEXT,
            ip TEXT
        );
        """,
        // 0.2.0: alerts and the Events page, and when each Plex server last sent a webhook.
        """
        CREATE TABLE events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            at REAL NOT NULL,
            kind TEXT NOT NULL,
            server_id TEXT,
            server_name TEXT,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            severity TEXT NOT NULL,
            account TEXT,
            player TEXT,
            media TEXT,
            apprise TEXT NOT NULL
        );
        CREATE INDEX events_at ON events (at);
        CREATE TABLE webhook_receipts (
            server_id TEXT PRIMARY KEY,
            at REAL NOT NULL,
            event TEXT NOT NULL
        );
        """,
    ]

    private func migrate() async throws {
        _ = try await connection.query("PRAGMA journal_mode = WAL", [])
        _ = try await connection.query("PRAGMA foreign_keys = ON", [])
        _ = try await connection.query("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER NOT NULL)", [])
        let rows = try await connection.query("SELECT version FROM schema_version", [])
        var current = rows.first?.column("version")?.integer ?? 0
        if rows.isEmpty {
            _ = try await connection.query("INSERT INTO schema_version (version) VALUES (0)", [])
        }
        while current < Self.migrations.count {
            let script = Self.migrations[Int(current)]
            _ = try await connection.query("BEGIN", [])
            do {
                for statement in script.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !statement.isEmpty {
                    _ = try await connection.query(statement, [])
                }
                current += 1
                _ = try await connection.query("UPDATE schema_version SET version = ?", [.integer(current)])
                _ = try await connection.query("COMMIT", [])
                logger.info("Database migrated to schema version \(current)")
            } catch {
                _ = try? await connection.query("ROLLBACK", [])
                throw error
            }
        }
    }
}
