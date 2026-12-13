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
        // 0.3.0: watch history for watch statistics. People own accounts on each server, so a
        // person's Plex and Silo accounts count as one user.
        """
        CREATE TABLE watch_people (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE watch_accounts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            server_id TEXT NOT NULL,
            external_id TEXT NOT NULL,
            name TEXT,
            email TEXT,
            person_id INTEGER NOT NULL REFERENCES watch_people (id),
            linked_by TEXT NOT NULL DEFAULT 'auto',
            UNIQUE (server_id, external_id)
        );
        CREATE TABLE plays (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            server_id TEXT NOT NULL,
            server_kind TEXT NOT NULL,
            session_key TEXT NOT NULL,
            origin TEXT NOT NULL,
            status TEXT NOT NULL,
            account_id INTEGER REFERENCES watch_accounts (id),
            user_name TEXT,
            profile_name TEXT,
            started_at REAL NOT NULL,
            ended_at REAL,
            updated_at REAL NOT NULL,
            watched_seconds REAL,
            paused_seconds REAL,
            duration_seconds REAL,
            position_seconds REAL,
            completed INTEGER,
            media_type TEXT,
            item_id TEXT,
            title TEXT,
            series_id TEXT,
            series_title TEXT,
            season INTEGER,
            episode INTEGER,
            year INTEGER,
            library_id TEXT,
            library_name TEXT,
            poster_image TEXT,
            decision TEXT,
            transcode_reasons TEXT,
            source_resolution TEXT,
            output_resolution TEXT,
            bitrate_kbps INTEGER,
            player TEXT,
            product TEXT,
            platform TEXT,
            address TEXT,
            location TEXT,
            UNIQUE (server_id, session_key)
        );
        CREATE INDEX plays_started ON plays (started_at);
        CREATE INDEX plays_account ON plays (account_id);
        CREATE TABLE stream_minutes (
            minute INTEGER NOT NULL,
            server_id TEXT NOT NULL,
            streams INTEGER NOT NULL,
            transcodes INTEGER NOT NULL,
            bandwidth_kbps INTEGER NOT NULL,
            lan_kbps INTEGER NOT NULL,
            wan_kbps INTEGER NOT NULL,
            PRIMARY KEY (minute, server_id)
        )
        """,
        // 4: each server's resource use, one averaged reading a minute, kept 7 days for Monitor.
        """
        CREATE TABLE resource_minutes (
            server_id TEXT NOT NULL,
            minute INTEGER NOT NULL,
            sample TEXT NOT NULL,
            PRIMARY KEY (server_id, minute)
        )
        """,
        // 5 (0.5.0): an alias per person, shown everywhere instead of the server's username.
        """
        ALTER TABLE watch_people ADD COLUMN alias TEXT
        """,
        // 6 (0.5.0): people hidden from the Users page. Their plays still count everywhere else.
        """
        ALTER TABLE watch_people ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0
        """,
        // 7 (0.7.0): each account's picture on its server (a plex.tv URL or a path on the Silo server).
        """
        ALTER TABLE watch_accounts ADD COLUMN avatar_url TEXT
        """,
        // 8 (0.7.0): pictures Stark fetched, so the servers are asked at most once a day.
        """
        CREATE TABLE avatars (
            account_id INTEGER PRIMARY KEY REFERENCES watch_accounts (id) ON DELETE CASCADE,
            source TEXT,
            content_type TEXT,
            data BLOB,
            fetched_at REAL NOT NULL
        )
        """,
        // 9 (0.7.0): star ratings, 1 to 10 (half stars), by account. Set in Stark, read from the
        // servers (the owner's own) and from Plex rating webhooks (anyone's).
        """
        CREATE TABLE ratings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            server_id TEXT NOT NULL,
            server_kind TEXT NOT NULL,
            item_id TEXT NOT NULL,
            account_id INTEGER NOT NULL REFERENCES watch_accounts (id),
            rating INTEGER NOT NULL,
            rated_at REAL NOT NULL,
            origin TEXT NOT NULL,
            media_type TEXT,
            title TEXT,
            series_title TEXT,
            season INTEGER,
            episode INTEGER,
            year INTEGER,
            poster_image TEXT,
            UNIQUE (server_id, item_id, account_id)
        );
        CREATE INDEX ratings_rating ON ratings (rating)
        """,
        // 10 (0.10.0): other people signing in to Stark. A Stark user is a person from the Users
        // page; the owner stays the `owner` row. Sessions and events record whose they are
        // (NULL is the owner, or Stark itself for events).
        """
        CREATE TABLE stark_users (
            person_id INTEGER PRIMARY KEY REFERENCES watch_people (id) ON DELETE CASCADE,
            allowed INTEGER NOT NULL DEFAULT 0,
            admin INTEGER NOT NULL DEFAULT 0,
            pin_hash TEXT,
            updated_at REAL NOT NULL
        );
        CREATE TABLE user_credentials (
            person_id INTEGER NOT NULL REFERENCES watch_people (id) ON DELETE CASCADE,
            scope TEXT NOT NULL,
            sealed TEXT NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (person_id, scope)
        );
        CREATE TABLE user_servers (
            person_id INTEGER NOT NULL REFERENCES watch_people (id) ON DELETE CASCADE,
            server_id TEXT NOT NULL,
            PRIMARY KEY (person_id, server_id)
        );
        ALTER TABLE sessions ADD COLUMN person_id INTEGER;
        ALTER TABLE events ADD COLUMN person_id INTEGER
        """,
        // 11 (0.13.0): new movies and episodes Stark already announced, so a repeated Plex
        // webhook or Silo check doesn't send them again. Kept seven days.
        """
        CREATE TABLE announced_media (
            server_id TEXT NOT NULL,
            item_key TEXT NOT NULL,
            at REAL NOT NULL,
            PRIMARY KEY (server_id, item_key)
        );
        CREATE INDEX announced_media_at ON announced_media (at)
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
