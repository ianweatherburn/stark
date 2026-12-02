import Foundation
import Hummingbird
import Logging
import NIOCore
import SiloKit
import SQLiteNIO
import StarkCore

/// People's pictures from their Plex (plex.tv) or Silo accounts, kept in Stark's database so each
/// picture is fetched at most once a week, and a missing one at most once a day.
actor AvatarStore {
    let database: Database
    let servers: ServerManager
    let statusBoard: StatusBoard
    let logger: Logger

    static let keep: TimeInterval = 7 * 86400
    static let retryMissing: TimeInterval = 86400
    static let maxBytes = 2_000_000

    init(database: Database, servers: ServerManager, statusBoard: StatusBoard, logger: Logger) {
        self.database = database
        self.servers = servers
        self.statusBoard = statusBoard
        self.logger = logger
    }

    /// Only plex.tv's own picture addresses, and Gravatar's (which plex.tv uses for accounts that
    /// never uploaded a picture), are fetched for Plex accounts.
    static func isPlexAvatar(_ url: String) -> Bool {
        guard let parsed = URL(string: url), parsed.scheme == "https", let host = parsed.host()?.lowercased() else { return false }
        return host == "plex.tv" || host.hasSuffix(".plex.tv") || host == "gravatar.com" || host.hasSuffix(".gravatar.com")
    }

    /// People with a picture to show.
    func peopleWithAvatars() async throws -> Set<Int> {
        Set(try await database.query(
            "SELECT DISTINCT person_id FROM watch_accounts WHERE avatar_url IS NOT NULL AND avatar_url != ''"
        ).compactMap { $0.column("person_id")?.integer })
    }

    /// The person's picture: from the first of their accounts that has one, Plex before Silo.
    func image(personID: Int, now: Date = Date()) async throws -> (data: ByteBuffer, type: String)? {
        let accounts = try await database.query(
            """
            SELECT a.id, a.server_id, a.avatar_url, s.kind FROM watch_accounts a JOIN servers s ON s.id = a.server_id
            WHERE a.person_id = ? AND a.avatar_url IS NOT NULL AND a.avatar_url != '' ORDER BY CASE s.kind WHEN 'plex' THEN 0 ELSE 1 END, a.id
            """, [.integer(personID)]
        )
        for account in accounts {
            guard let id = account.column("id")?.integer, let url = account.column("avatar_url")?.string,
                  let server = account.column("server_id")?.string else { continue }
            if let cached = try await database.query(
                "SELECT content_type, data, fetched_at FROM avatars WHERE account_id = ?", [.integer(id)]
            ).first, let fetched = cached.column("fetched_at")?.double {
                let age = now.timeIntervalSince1970 - fetched
                if let data = cached.column("data")?.blob, let type = cached.column("content_type")?.string, age < Self.keep {
                    return (data, type)
                }
                if cached.column("data")?.blob == nil, age < Self.retryMissing { continue }
            }
            if let fetched = await fetch(url: url, serverID: server, kind: account.column("kind")?.string) {
                try await database.query(
                    """
                    INSERT INTO avatars (account_id, source, content_type, data, fetched_at) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (account_id) DO UPDATE SET source = excluded.source, content_type = excluded.content_type,
                        data = excluded.data, fetched_at = excluded.fetched_at
                    """,
                    [.integer(id), .text(String(url.prefix(500))), .text(fetched.type), .blob(fetched.data), .float(now.timeIntervalSince1970)]
                )
                return fetched
            }
            try await database.query(
                """
                INSERT INTO avatars (account_id, source, fetched_at) VALUES (?, ?, ?)
                ON CONFLICT (account_id) DO UPDATE SET data = NULL, content_type = NULL, fetched_at = excluded.fetched_at
                """,
                [.integer(id), .text(String(url.prefix(500))), .float(now.timeIntervalSince1970)]
            )
        }
        return nil
    }

    private func fetch(url: String, serverID: String, kind: String?) async -> (data: ByteBuffer, type: String)? {
        do {
            let response: HTTPResponseData
            if kind == ServerKind.plex.rawValue {
                guard Self.isPlexAvatar(url), let parsed = URL(string: url) else { return nil }
                response = try await servers.transport.send(HTTPRequestData(url: parsed, headers: [("Accept", "image/*")], timeout: .seconds(10)))
            } else {
                guard let connection = await statusBoard.statuses[serverID]?.activeConnection,
                      case .silo(let silo) = try await servers.client(serverID: serverID, connection: connection) else { return nil }
                response = try await silo.avatarImage(path: url)
            }
            guard response.isSuccess, !response.body.isEmpty, response.body.count <= Self.maxBytes else {
                logger.info("Picture for an account on \(serverID) not read: HTTP \(response.status), \(response.body.count) bytes")
                return nil
            }
            let type = response.headers.first { $0.name.lowercased() == "content-type" }?.value.lowercased() ?? "image/jpeg"
            // SVG can carry script; only raster images are kept.
            guard type.hasPrefix("image/"), !type.contains("svg") else {
                logger.info("Picture for an account on \(serverID) not kept: \(type) isn't a raster image")
                return nil
            }
            return (ByteBuffer(bytes: response.body), type)
        } catch {
            logger.info("Picture for an account on \(serverID) not read: \(error)")
            return nil
        }
    }
}

func addAvatarRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    group.get("people/{id}/avatar") { _, context -> Response in
        guard let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.badRequest) }
        guard let image = try await services.avatars.image(personID: id) else {
            return Response(status: .notFound, headers: [.cacheControl: "private, max-age=3600"])
        }
        return Response(
            status: .ok,
            headers: [.contentType: image.type, .cacheControl: "private, max-age=86400", .init("X-Content-Type-Options")!: "nosniff"],
            body: .init(byteBuffer: image.data)
        )
    }
}
