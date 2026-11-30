import Foundation
import PlexKit
import SiloKit
import StarkCore

/// A client for one configured server, through the connection the last health check chose.
enum ServerClient: Sendable {
    case plex(PlexMediaServerClient)
    case silo(SiloClient)
}

/// One resource read from a server.
struct ResourceReading: Sendable {
    var samples: [ResourceSample]
    var disks: [DiskUsage]?
}

extension ServerManager {
    func client(serverID: String, connection: ServerConnection) async throws -> ServerClient {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            return .plex(PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken))
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            return .silo(SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey))
        case .jellyfin:
            throw ServerClientError.notFound
        }
    }

    /// CPU, memory, network, and on Silo also GPU and disk.
    func resources(serverID: String, connection: ServerConnection) async throws -> ResourceReading {
        switch try await client(serverID: serverID, connection: connection) {
        case .plex(let plex):
            return ResourceReading(samples: try await plex.resourceSamples(), disks: nil)
        case .silo(let silo):
            guard let reading = try await silo.resourceReading() else { return ResourceReading(samples: [], disks: nil) }
            return ResourceReading(samples: [reading.sample], disks: reading.disks)
        }
    }

    /// Plex's background transcodes; nil for a server without them (Silo).
    func conversions(serverID: String, connection: ServerConnection) async throws -> [PlexConversion]? {
        guard case .plex(let plex) = try await client(serverID: serverID, connection: connection) else { return nil }
        return try await plex.conversions()
    }

    /// Silo's newest application log lines. Plex's arrive on its websocket instead.
    func siloLog(serverID: String, connection: ServerConnection, from: Date?) async throws -> [LogLine] {
        guard case .silo(let silo) = try await client(serverID: serverID, connection: connection) else { return [] }
        return try await silo.appLog(limit: from == nil ? 200 : 100, from: from)
    }

    /// Pauses or resumes a stream (Silo).
    func setPaused(serverID: String, sessionID: String, paused: Bool, connection: ServerConnection) async throws {
        guard case .silo(let silo) = try await client(serverID: serverID, connection: connection) else {
            throw UserFacingError(status: 400, message: "Plex doesn't let Stark pause or resume a player. Stop is available with Plex Pass.")
        }
        try await silo.setPaused(sessionID: sessionID, paused: paused)
    }

    /// Shows a message on a player (Silo).
    func sendMessage(serverID: String, sessionID: String, text: String, connection: ServerConnection) async throws {
        guard case .silo(let silo) = try await client(serverID: serverID, connection: connection) else {
            throw UserFacingError(status: 400, message: "Plex doesn't let Stark send a message to a player. When you stop a stream, Plex shows your reason.")
        }
        try await silo.sendMessage(sessionID: sessionID, text: text)
    }

    /// Plex's log files as one zip.
    func plexLogArchive(serverID: String, connection: ServerConnection) async throws -> HTTPResponseData {
        guard case .plex(let plex) = try await client(serverID: serverID, connection: connection) else { throw ServerClientError.notFound }
        return try await plex.logArchive()
    }
}

extension ServerManager {
    /// The plex.tv account token stored with a Plex server, for its share list.
    func plexAccountToken(serverID: String) async throws -> String? {
        guard let server = try await server(id: serverID), server.kind == .plex else { return nil }
        return try secrets.open(json: PlexCredential.self, from: server.credentialSealed).accountToken
    }
}

extension ServerManager {
    /// A ticket for Silo's events socket, from the live events key when one is set.
    func siloEventsTicket(serverID: String, connection: ServerConnection) async throws -> String {
        guard let server = try await server(id: serverID), server.kind == .silo else { throw ServerClientError.notFound }
        let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
        return try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.eventsKey ?? credential.apiKey).eventsTicket()
    }

    func hasSiloEventsKey(serverID: String) async throws -> Bool {
        guard let server = try await server(id: serverID), server.kind == .silo else { return false }
        return try secrets.open(json: SiloCredential.self, from: server.credentialSealed).eventsKey != nil
    }

    /// Sets the live events key after checking Silo gives it a socket ticket, or removes it.
    func setSiloEventsKey(serverID: String, key: String?, connection: ServerConnection?) async throws {
        guard let server = try await server(id: serverID), server.kind == .silo else { throw ServerClientError.notFound }
        var credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
        if let key {
            guard let connection else { throw UserFacingError(status: 503, message: "Stark can't reach Silo right now, so it can't check the key.") }
            do {
                _ = try await SiloClient(transport: transport, baseURL: connection.url, apiKey: key).eventsTicket()
            } catch ServerClientError.unauthorized {
                throw UserFacingError(status: 400, message: "Silo rejected this key. Create it again and paste it exactly.")
            } catch ServerClientError.forbidden {
                throw UserFacingError(status: 400, message: "Silo won't open a live connection for this key. Give it the admin:monitor:read scope.")
            }
        }
        credential.eventsKey = key
        try await database.query(
            "UPDATE servers SET credential_sealed = ? WHERE id = ?", [.text(try secrets.seal(json: credential)), .text(serverID)]
        )
    }
}
