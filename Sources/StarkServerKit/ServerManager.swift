import Foundation
import Logging
import PlexKit
import SiloKit
import SQLiteNIO
import StarkCore

struct PlexCredential: Codable, Sendable {
    /// Token for the Plex Media Server (from the account's resources list).
    var serverToken: String
    /// plex.tv account token, used to re-check Plex Pass and refresh the connection list.
    var accountToken: String
}

struct SiloCredential: Codable, Sendable {
    var apiKey: String
    /// An optional second key with the `admin:monitor:read` scope, used only for the events
    /// socket: Silo issues socket tickets to scoped keys, not to a full-access key.
    var eventsKey: String?
}

struct ServerDetails: Codable, Sendable {
    var accountName: String?
    var hasPlexPass: Bool?
    var siloBuild: String?
    /// Addresses the person entered for a Plex server, probed before the ones plex.tv reports.
    var manualConnections: [ServerConnection]?
    /// The name the person chose for this server. When set, Stark shows it everywhere instead of
    /// the name the server reports.
    var friendlyName: String?
}

struct StoredServer: Sendable {
    var id: String
    var kind: ServerKind
    var name: String
    var remoteID: String?
    var connections: [ServerConnection]
    var credentialSealed: String
    var details: ServerDetails

    /// The friendly name when one is set, otherwise the server's own name.
    var displayName: String {
        if let friendly = details.friendlyName?.trimmingCharacters(in: .whitespacesAndNewlines), !friendly.isEmpty { return friendly }
        return name
    }

    /// The server's own name, for display next to a friendly name that differs from it.
    var reportedNameIfDifferent: String? { displayName == name ? nil : name }

    /// Everything to probe: addresses the person entered first, then the reported ones.
    var probeCandidates: [ServerConnection] {
        let manual = details.manualConnections ?? []
        let manualURLs = Set(manual.map(\.url))
        return manual + connections.filter { !manualURLs.contains($0.url) }
    }
}

/// A problem a person can act on, returned to the web app as a 4xx with this message.
struct UserFacingError: Error, CustomStringConvertible {
    var status: Int
    var message: String
    var description: String { message }
}

/// Owns the configured servers: storage, encrypted credentials, probing and live status.
actor ServerManager {
    let database: Database
    let secrets: SecretBox
    let transport: any HTTPTransport
    let plexIdentity: PlexClientIdentity
    let board: StatusBoard
    let logger: Logger
    /// Per Plex server: transcoded files' library details, read once per stream.
    private var plexSourceCaches: [String: PlexSourceCache] = [:]

    init(database: Database, secrets: SecretBox, transport: any HTTPTransport, plexIdentity: PlexClientIdentity, board: StatusBoard, logger: Logger) {
        self.database = database
        self.secrets = secrets
        self.transport = transport
        self.plexIdentity = plexIdentity
        self.board = board
        self.logger = logger
    }

    // MARK: Storage

    func all() async throws -> [StoredServer] {
        try await database.query(
            "SELECT id, kind, name, remote_id, connections_json, credential_sealed, details_json FROM servers ORDER BY name"
        ).compactMap(Self.decode)
    }

    func server(id: String) async throws -> StoredServer? {
        try await database.query(
            "SELECT id, kind, name, remote_id, connections_json, credential_sealed, details_json FROM servers WHERE id = ?",
            [.text(id)]
        ).first.flatMap(Self.decode)
    }

    private static func decode(_ row: SQLiteRow) -> StoredServer? {
        guard let id = row.column("id")?.string,
              let kind = row.column("kind")?.string.flatMap(ServerKind.init(rawValue:)),
              let name = row.column("name")?.string,
              let connectionsJSON = row.column("connections_json")?.string,
              let sealed = row.column("credential_sealed")?.string,
              let detailsJSON = row.column("details_json")?.string,
              let connections = try? JSONDecoder().decode([ServerConnection].self, from: Data(connectionsJSON.utf8)),
              let details = try? JSONDecoder().decode(ServerDetails.self, from: Data(detailsJSON.utf8))
        else { return nil }
        return StoredServer(
            id: id, kind: kind, name: name, remoteID: row.column("remote_id")?.string,
            connections: connections, credentialSealed: sealed, details: details
        )
    }

    private func insert(_ server: StoredServer) async throws {
        let connections = String(decoding: try JSONEncoder().encode(server.connections), as: UTF8.self)
        let details = String(decoding: try JSONEncoder().encode(server.details), as: UTF8.self)
        try await database.query(
            "INSERT INTO servers (id, kind, name, remote_id, connections_json, credential_sealed, details_json, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [
                .text(server.id), .text(server.kind.rawValue), .text(server.name),
                server.remoteID.map { .text($0) } ?? .null,
                .text(connections), .text(server.credentialSealed), .text(details),
                .float(Date().timeIntervalSince1970),
            ]
        )
    }

    private func existingID(kind: ServerKind, remoteID: String) async throws -> String? {
        try await database.query(
            "SELECT id FROM servers WHERE kind = ? AND remote_id = ?", [.text(kind.rawValue), .text(remoteID)]
        ).first?.column("id")?.string
    }

    func remove(id: String) async throws -> Bool {
        let rows = try await database.query("DELETE FROM servers WHERE id = ? RETURNING id", [.text(id)])
        await board.remove(id: id)
        return !rows.isEmpty
    }

    // MARK: Adding servers

    func addPlex(resource: PlexResource, accountToken: String, account: PlexAccount, manualAddress: String? = nil, friendlyName: String? = nil) async throws -> ServerStatus {
        guard resource.owned == true else {
            throw UserFacingError(status: 400, message: "\(resource.name) is shared with this Plex account, not owned by it. Stark needs the server owner's account to read activity, logs and statistics.")
        }
        if let existing = try await existingID(kind: .plex, remoteID: resource.clientIdentifier) {
            throw UserFacingError(status: 409, message: "\(resource.name) is already added to Stark (id \(existing)).")
        }
        let credential = PlexCredential(serverToken: resource.accessToken ?? accountToken, accountToken: accountToken)
        let reported = PlexConnectionPlanner.candidates(for: resource)
        var manual: [ServerConnection]?
        if let manualAddress, !manualAddress.trimmingCharacters(in: .whitespaces).isEmpty {
            manual = try await verifiedManualConnections(
                manualAddress, known: reported, token: credential.serverToken,
                machineIdentifier: resource.clientIdentifier, serverName: resource.name
            )
        }
        let server = StoredServer(
            id: UUID().uuidString.lowercased(),
            kind: .plex,
            name: resource.name,
            remoteID: resource.clientIdentifier,
            connections: reported,
            credentialSealed: try secrets.seal(json: credential),
            details: ServerDetails(
                accountName: account.displayName, hasPlexPass: account.hasPlexPass, manualConnections: manual,
                friendlyName: try Self.validFriendlyName(friendlyName)
            )
        )
        try await insert(server)
        return await refresh(server)
    }

    /// Sets or clears the address the person entered for a Plex server. Checks that the right
    /// server answers there before saving.
    func setPlexAddress(id: String, address: String?) async throws -> ServerStatus? {
        guard var server = try await server(id: id) else { return nil }
        guard server.kind == .plex else {
            throw UserFacingError(status: 400, message: "Only Plex servers take an extra address. To change a Silo address, remove the server and add it again.")
        }
        guard let credential = try? secrets.open(json: PlexCredential.self, from: server.credentialSealed) else {
            throw UserFacingError(status: 400, message: "Stored credentials could not be decrypted. Was STARK_SECRET_KEY changed?")
        }
        if let address, !address.trimmingCharacters(in: .whitespaces).isEmpty {
            server.details.manualConnections = try await verifiedManualConnections(
                address, known: server.connections, token: credential.serverToken,
                machineIdentifier: server.remoteID, serverName: server.displayName
            )
        } else {
            server.details.manualConnections = nil
        }
        let details = String(decoding: try JSONEncoder().encode(server.details), as: UTF8.self)
        try await database.query("UPDATE servers SET details_json = ? WHERE id = ?", [.text(details), .text(id)])
        return await refresh(server)
    }

    /// Parses a typed Plex address and confirms this Plex server answers there with the token.
    private func verifiedManualConnections(
        _ address: String, known: [ServerConnection], token: String, machineIdentifier: String?, serverName: String
    ) async throws -> [ServerConnection] {
        let url: URL
        do {
            url = try PlexManualAddress.url(from: address)
        } catch {
            throw UserFacingError(status: 400, message: String(describing: error))
        }
        let candidates = PlexManualAddress.connections(for: url, scope: Self.scope(for: url), knownConnections: known)
        let transport = self.transport, identity = self.plexIdentity
        let result = await ConnectionProber.probe(candidates) { connection in
            let client = PlexMediaServerClient(transport: transport, identity: identity, baseURL: connection.url, token: token)
            let found = try await client.identityCheck()
            if let machineIdentifier, found.machineIdentifier != machineIdentifier {
                throw ServerClientError.invalidResponse("a different Plex server answered at this address")
            }
            try await client.verifyToken()
        }
        guard result.best != nil else {
            let details = result.probes.map { "\($0.connection.url.absoluteString): \($0.failure ?? "no answer")" }.joined(separator: "; ")
            throw UserFacingError(status: 400, message: """
            Stark couldn't reach \(serverName) at \(url.absoluteString). Check the address and port (Plex uses 32400 unless you changed it), \
            and that the Stark container can reach it. If Plex is set to require secure connections, set it to "Preferred". Detail: \(details)
            """)
        }
        // Keep every candidate; the prober picks whichever answers best on each check.
        return candidates
    }

    /// Sets or clears a server's friendly name.
    func setFriendlyName(id: String, name: String?) async throws -> ServerStatus? {
        guard var server = try await server(id: id) else { return nil }
        server.details.friendlyName = try Self.validFriendlyName(name)
        let details = String(decoding: try JSONEncoder().encode(server.details), as: UTF8.self)
        try await database.query("UPDATE servers SET details_json = ? WHERE id = ?", [.text(details), .text(id)])
        return await refresh(server)
    }

    /// Trims a friendly name; empty means none. Refuses names that are too long.
    static func validFriendlyName(_ value: String?) throws -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        guard trimmed.count <= 60, !trimmed.contains(where: \.isNewline) else {
            throw UserFacingError(status: 400, message: "Use a friendly name of up to 60 characters.")
        }
        return trimmed
    }

    /// Verifies a Silo address and admin API key, then stores them.
    func addSilo(url: URL, apiKey: String, friendlyName: String?) async throws -> ServerStatus {
        let client = SiloClient(transport: transport, baseURL: url, apiKey: apiKey)
        let info: SiloClient.SystemInfo
        do {
            info = try await client.systemInfo()
        } catch {
            throw UserFacingError(status: 400, message: "Stark could not reach Silo at \(url.absoluteString). Check the address and that Silo is running. Detail: \(error)")
        }
        guard info.apiMajor == nil || info.apiMajor == 2 else {
            throw UserFacingError(status: 400, message: "This Silo server serves API version \(info.apiMajor ?? 0); Stark needs version 2.")
        }
        let identity = try await client.identity()
        let build: SiloClient.BuildInfo
        do {
            build = try await client.buildInfo()
        } catch ServerClientError.unauthorized {
            throw UserFacingError(status: 400, message: "Silo rejected the API key. Create a new key in Silo and paste it exactly.")
        } catch ServerClientError.forbidden {
            throw UserFacingError(status: 400, message: "This API key is not an admin key. Stark needs a key with no scope restrictions, created by a Silo admin account, to read activity, logs and CPU statistics.")
        }
        do {
            try await client.checkLogAccess()
        } catch {
            throw UserFacingError(status: 400, message: "The API key cannot read Silo's logs. Create a key with no scope restrictions from a Silo admin account. Detail: \(error)")
        }
        if let existing = try await existingID(kind: .silo, remoteID: identity.serverID) {
            throw UserFacingError(status: 409, message: "This Silo server is already added to Stark (id \(existing)).")
        }
        let server = StoredServer(
            id: UUID().uuidString.lowercased(),
            kind: .silo,
            name: url.host() ?? "Silo",
            remoteID: identity.serverID,
            connections: [ServerConnection(url: url, scope: Self.scope(for: url))],
            credentialSealed: try secrets.seal(json: SiloCredential(apiKey: apiKey)),
            details: ServerDetails(siloBuild: build.display ?? info.serverVersion, friendlyName: try Self.validFriendlyName(friendlyName))
        )
        try await insert(server)
        return await refresh(server)
    }

    /// Classifies a user-entered address as local, overlay or remote.
    static func scope(for url: URL) -> ConnectionScope {
        guard let host = url.host()?.lowercased() else { return .remote }
        if host.hasSuffix(".ts.net") { return .overlay }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") || !host.contains(".") {
            return .local
        }
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        if octets.count == 4 {
            switch (octets[0], octets[1]) {
            case (10, _), (127, _), (192, 168), (169, 254): return .local
            case (172, 16...31): return .local
            case (100, 64...127): return .overlay
            default: return .remote
            }
        }
        return .remote
    }

    // MARK: Probing

    func refreshAll() async {
        guard let servers = try? await all() else { return }
        await withTaskGroup(of: Void.self) { group in
            for server in servers {
                group.addTask { _ = await self.refresh(server) }
            }
        }
    }

    func refresh(id: String) async throws -> ServerStatus? {
        guard let server = try await server(id: id) else { return nil }
        return await refresh(server)
    }

    @discardableResult
    func refresh(_ server: StoredServer) async -> ServerStatus {
        let status: ServerStatus
        switch server.kind {
        case .plex: status = await refreshPlex(server)
        case .silo: status = await refreshSilo(server)
        case .jellyfin:
            status = ServerStatus(id: server.id, kind: .jellyfin, name: server.displayName, reportedName: server.reportedNameIfDifferent, health: .unknown, message: "Jellyfin is not supported yet.")
        }
        await board.update(status)
        return status
    }

    private func refreshPlex(_ server: StoredServer) async -> ServerStatus {
        var status = ServerStatus(
            id: server.id, kind: .plex, name: server.displayName, reportedName: server.reportedNameIfDifferent,
            capabilities: PlexCapabilities.states(hasPlexPass: server.details.hasPlexPass ?? false),
            checkedAt: Date()
        )
        guard let credential = try? secrets.open(json: PlexCredential.self, from: server.credentialSealed) else {
            status.health = .unauthorized
            status.message = "Stored credentials could not be decrypted. Was STARK_SECRET_KEY changed?"
            return status
        }
        let transport = self.transport, identity = self.plexIdentity, expected = server.remoteID
        let candidates = server.probeCandidates
        let result = await ConnectionProber.probe(candidates) { connection in
            let client = PlexMediaServerClient(transport: transport, identity: identity, baseURL: connection.url, token: credential.serverToken)
            let found = try await client.identityCheck()
            if let expected, found.machineIdentifier != expected {
                throw ServerClientError.invalidResponse("a different Plex server answered at this address")
            }
        }
        status.probes = result.probes
        guard let best = result.best else {
            status.health = .offline
            status.message = "No connection answered. Stark tried \(candidates.count) addresses. You can enter the server's address on your network with Set address."
            return status
        }
        status.activeConnection = best.connection
        status.latencyMilliseconds = best.latencyMilliseconds
        let client = PlexMediaServerClient(transport: transport, identity: identity, baseURL: best.connection.url, token: credential.serverToken)
        if let found = try? await client.identityCheck() { status.version = found.version }
        do {
            try await client.verifyToken()
            status.health = best.connection.scope == .relay ? .degraded : .online
            if best.connection.scope == .relay {
                status.message = "Connected through Plex relay, which limits bandwidth. Stark could not reach the server directly. Use Set address to enter the server's IP address and port on your network."
            }
        } catch ServerClientError.unauthorized {
            status.health = .unauthorized
            status.message = "Plex rejected the stored token. Remove this server and sign in to Plex again."
        } catch {
            status.health = .degraded
            status.message = "The server answered but the token check failed: \(error)"
        }
        if server.details.hasPlexPass != true {
            status.message = [status.message, "This Plex account has no active Plex Pass. Stopping streams and CPU, memory and bandwidth statistics need Plex Pass."]
                .compactMap { $0 }.joined(separator: " ")
        }
        return status
    }

    private func refreshSilo(_ server: StoredServer) async -> ServerStatus {
        var status = ServerStatus(id: server.id, kind: .silo, name: server.displayName, reportedName: server.reportedNameIfDifferent, checkedAt: Date())
        guard let credential = try? secrets.open(json: SiloCredential.self, from: server.credentialSealed) else {
            status.health = .unauthorized
            status.message = "Stored credentials could not be decrypted. Was STARK_SECRET_KEY changed?"
            status.capabilities = SiloClient.capabilities(adminVerified: false, logsReadable: false, resourcesAvailable: false)
            return status
        }
        let transport = self.transport
        let result = await ConnectionProber.probe(server.connections) { connection in
            _ = try await SiloClient(transport: transport, baseURL: connection.url, apiKey: nil).systemInfo()
        }
        status.probes = result.probes
        guard let best = result.best else {
            status.health = .offline
            status.message = "Silo did not answer at \(server.connections.first?.url.absoluteString ?? "its address")."
            status.capabilities = SiloClient.capabilities(adminVerified: false, logsReadable: false, resourcesAvailable: false)
            return status
        }
        status.activeConnection = best.connection
        status.latencyMilliseconds = best.latencyMilliseconds
        let client = SiloClient(transport: transport, baseURL: best.connection.url, apiKey: credential.apiKey)
        var adminVerified = false, logsReadable = false, resourcesAvailable = false
        do {
            let build = try await client.buildInfo()
            adminVerified = true
            status.version = build.display ?? build.buildNumber.map { "build \($0)" }
        } catch ServerClientError.unauthorized {
            status.health = .unauthorized
            status.message = "Silo rejected the API key. It may have been deleted. Remove this server and add it again with a new admin key."
        } catch ServerClientError.forbidden {
            status.health = .unauthorized
            status.message = "The API key is no longer an admin key. Stark needs an admin key for activity, logs and CPU statistics."
        } catch {
            status.health = .degraded
            status.message = "Silo answered but the admin check failed: \(error)"
        }
        if adminVerified {
            logsReadable = (try? await client.checkLogAccess()) != nil
            resourcesAvailable = (try? await client.systemResources())?.available ?? false
            status.health = .online
            if !logsReadable {
                status.message = "The API key cannot read Silo's logs. Use a key with no scope restrictions."
            }
        }
        status.capabilities = SiloClient.capabilities(adminVerified: adminVerified, logsReadable: logsReadable, resourcesAvailable: resourcesAvailable)
        return status
    }

    // MARK: Now Playing

    /// Stark's address for a server's poster image.
    static func posterPath(serverID: String, imagePath: String) -> String? {
        var components = URLComponents()
        components.path = "/api/servers/\(serverID)/poster"
        components.queryItems = [URLQueryItem(name: "p", value: imagePath)]
        return components.string
    }

    /// What is playing on a server, through the connection the last health check chose.
    func nowPlaying(serverID: String, connection: ServerConnection) async throws -> [NowPlayingSession] {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        let poster: (String) -> String? = { Self.posterPath(serverID: serverID, imagePath: $0) }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            let cache = plexSourceCaches[serverID] ?? PlexSourceCache()
            plexSourceCaches[serverID] = cache
            return try await PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken)
                .sessions(serverID: serverID, posterPath: poster, sourceCache: cache)
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            return try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey)
                .sessions(serverID: serverID, posterPath: poster)
        case .jellyfin:
            return []
        }
    }

    /// The title in Plex Web (app.plex.tv), which opens it on the right server.
    static func plexWebURL(machineIdentifier: String, ratingKey: String) -> String? {
        guard ratingKey.allSatisfy(\.isNumber), machineIdentifier.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        return "https://app.plex.tv/desktop/#!/server/\(machineIdentifier)/details?key=%2Flibrary%2Fmetadata%2F\(ratingKey)"
    }

    /// The title in Silo's web app (`/item/<content id>`), at the address Stark uses for Silo.
    static func siloWebURL(base: URL, contentID: String) -> String? {
        guard let encoded = contentID.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) else { return nil }
        return base.appending(path: "item").absoluteString + "/" + encoded
    }

    /// Media Details for an item on a server.
    func mediaDetails(serverID: String, itemID: String, connection: ServerConnection) async throws -> MediaDetails {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        let poster: (String) -> String? = { Self.posterPath(serverID: serverID, imagePath: $0) }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            var details = try await PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken)
                .mediaDetails(ratingKey: itemID, posterPath: poster)
            details.openURL = server.remoteID.flatMap { Self.plexWebURL(machineIdentifier: $0, ratingKey: itemID) }
            return details
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            var details = try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey)
                .mediaDetails(contentID: itemID, posterPath: poster)
            details.openURL = Self.siloWebURL(base: connection.url, contentID: itemID)
            return details
        case .jellyfin:
            throw ServerClientError.notFound
        }
    }

    /// The season and show above an episode, for rating them.
    func ratingParents(serverID: String, itemID: String, connection: ServerConnection) async throws -> [RatingParent] {
        switch try await client(serverID: serverID, connection: connection) {
        case .plex(let plex): try await plex.ratingParents(ratingKey: itemID)
        case .silo(let silo): try await silo.ratingParents(contentID: itemID)
        }
    }

    /// The image path of a Silo title's poster, for watch statistics and History. Asks the admin
    /// catalog first; Silo's viewer catalog (Media Details) wants a household profile, which Stark's
    /// admin key may not be allowed to skip.
    func siloPosterImage(serverID: String, itemID: String, connection: ServerConnection) async throws -> String? {
        guard let server = try await server(id: serverID), server.kind == .silo else { throw ServerClientError.notFound }
        let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
        let client = SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey)
        if let image = try? await client.posterImage(contentID: itemID) { return image }
        let details = try await client.mediaDetails(contentID: itemID, posterPath: { $0 })
        return details.posterPath
    }

    /// What a person appears in on a server. Plex can't look a person up by id, so the page
    /// passes the name and photo it already shows.
    func credits(serverID: String, personID: String, name: String, photoPath: String?, connection: ServerConnection) async throws -> PersonCredits {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        let poster: (String) -> String? = { Self.posterPath(serverID: serverID, imagePath: $0) }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            return try await PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken)
                .credits(personID: personID, name: name, photoPath: photoPath, posterPath: poster)
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            return try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey)
                .credits(personID: personID, posterPath: poster)
        case .jellyfin:
            throw ServerClientError.notFound
        }
    }

    /// Stops a stream. `sessionID` is the server's own id, without Stark's server prefix.
    func stopSession(serverID: String, sessionID: String, reason: String, connection: ServerConnection) async throws {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            try await PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken)
                .stopSession(id: sessionID, reason: reason)
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey)
                .stopSession(id: sessionID, reason: reason)
        case .jellyfin:
            throw ServerClientError.notFound
        }
    }

    /// A poster from a server, for the browser. Only image paths on that server are fetched.
    func poster(serverID: String, path: String, connection: ServerConnection) async throws -> HTTPResponseData {
        guard let server = try await server(id: serverID) else { throw ServerClientError.notFound }
        switch server.kind {
        case .plex:
            let credential = try secrets.open(json: PlexCredential.self, from: server.credentialSealed)
            return try await PlexMediaServerClient(transport: transport, identity: plexIdentity, baseURL: connection.url, token: credential.serverToken)
                .image(path: path)
        case .silo:
            let credential = try secrets.open(json: SiloCredential.self, from: server.credentialSealed)
            return try await SiloClient(transport: transport, baseURL: connection.url, apiKey: credential.apiKey).image(path: path)
        case .jellyfin:
            throw ServerClientError.notFound
        }
    }
}
