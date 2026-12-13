import Foundation
import Logging
import PlexKit
import SQLiteNIO
import StarkCore

/// Receives Plex webhooks: checks the secret and the server, notes when each server last sent
/// one, turns events into alerts, and asks Now Playing to re-check on playback events.
actor PlexWebhookService {
    let database: Database
    let secrets: SecretBox
    let servers: ServerManager
    let alerts: AlertCenter
    let logger: Logger

    /// Groups `library.new` alerts; without it (tests of the old path) each is sent at once.
    private var newMedia: NewMediaCollector?

    func setNewMedia(_ collector: NewMediaCollector) {
        newMedia = collector
    }

    private var cachedSecret: String?
    private var playbackHandler: (@Sendable (String) async -> Void)?
    /// Keeps a rating; answers true when Stark itself just set it, so the alert would repeat Stark's.
    private var ratingHandler: (@Sendable (String, PlexWebhookPayload) async -> Bool)?

    func onRating(_ handler: @escaping @Sendable (String, PlexWebhookPayload) async -> Bool) {
        ratingHandler = handler
    }

    static let secretSettingsKey = "plex_webhook_secret"

    init(database: Database, secrets: SecretBox, servers: ServerManager, alerts: AlertCenter, logger: Logger) {
        self.database = database
        self.secrets = secrets
        self.servers = servers
        self.alerts = alerts
        self.logger = logger
    }

    /// Called with Stark's server id when a playback webhook arrives.
    func onPlayback(_ handler: @escaping @Sendable (String) async -> Void) {
        playbackHandler = handler
    }

    // MARK: Secret

    /// The secret in the webhook URL. Created on first use and stored encrypted.
    func secret() async throws -> String {
        if let cachedSecret { return cachedSecret }
        if let sealed = try await database.query("SELECT value FROM settings WHERE key = ?", [.text(Self.secretSettingsKey)]).first?.column("value")?.string,
           let data = try? secrets.open(sealed) {
            let value = String(decoding: data, as: UTF8.self)
            cachedSecret = value
            return value
        }
        return try await regenerateSecret()
    }

    /// Replaces the secret. The old webhook URL stops working at once.
    @discardableResult
    func regenerateSecret() async throws -> String {
        let value = RandomToken.make(bytes: 32)
        let sealed = try secrets.seal(Data(value.utf8))
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [.text(Self.secretSettingsKey), .text(sealed)]
        )
        cachedSecret = value
        return value
    }

    func matches(secret candidate: String) async -> Bool {
        guard let secret = try? await secret() else { return false }
        return RandomToken.constantTimeEquals(candidate, secret)
    }

    static func path(for secret: String) -> String { "/api/webhooks/plex/\(secret)" }

    // MARK: Receipts

    /// When each Plex server last sent a webhook, and which event, keyed by Stark's server id.
    func lastReceived() async throws -> [String: (at: Date, event: String)] {
        var result: [String: (at: Date, event: String)] = [:]
        for row in try await database.query("SELECT server_id, at, event FROM webhook_receipts") {
            if let id = row.column("server_id")?.string, let at = row.column("at")?.double, let event = row.column("event")?.string {
                result[id] = (Date(timeIntervalSince1970: at), event)
            }
        }
        return result
    }

    // MARK: Receiving

    enum Outcome: Equatable {
        case unknownServer
        case accepted(AlertKind?)
    }

    /// Handles one webhook whose secret already matched.
    @discardableResult
    func receive(_ payload: PlexWebhookPayload, now: Date = Date()) async throws -> Outcome {
        let plexServers = try await servers.all().filter { $0.kind == .plex }
        guard let uuid = payload.server?.uuid, let server = plexServers.first(where: { $0.remoteID == uuid }) else {
            logger.warning("Ignored a Plex webhook from \(payload.server?.title ?? "an unknown server"): that server isn't added to Stark.")
            return .unknownServer
        }
        try await database.query(
            "INSERT INTO webhook_receipts (server_id, at, event) VALUES (?, ?, ?) ON CONFLICT(server_id) DO UPDATE SET at = excluded.at, event = excluded.event",
            [.text(server.id), .float(now.timeIntervalSince1970), .text(String(payload.event.prefix(64)))]
        )
        guard let event = payload.knownEvent else {
            logger.debug("Plex webhook \(payload.event) from \(server.displayName) has no alert.")
            return .accepted(nil)
        }
        if event.isPlayback {
            if let playbackHandler { await playbackHandler(server.id) }
            return .accepted(nil)
        }
        if event == .mediaRate, let ratingHandler, await ratingHandler(server.id, payload) {
            return .accepted(nil)
        }
        if event == .libraryNew, let newMedia, let metadata = payload.metadata, let arrival = NewMediaArrival(plex: metadata) {
            await newMedia.add(arrival, kind: .plexLibraryNew, serverID: server.id, serverName: server.displayName, now: now)
            return .accepted(.plexLibraryNew)
        }
        guard let alert = Self.alert(for: payload, event: event, serverID: server.id, serverName: server.displayName) else {
            return .accepted(nil)
        }
        await alerts.raise(alert, now: now)
        return .accepted(alert.kind)
    }

    /// The alert for a non-playback event.
    static func alert(for payload: PlexWebhookPayload, event: PlexWebhookEvent, serverID: String, serverName: String) -> StarkAlert? {
        let who = payload.account?.title ?? "Someone"
        let what = payload.metadata?.displayTitle ?? "an item"
        var alert = StarkAlert(
            kind: .plexLibraryNew, serverID: serverID, serverName: serverName, title: "", body: "",
            account: payload.account?.title, player: payload.player?.title, media: payload.metadata?.displayTitle
        )
        switch event {
        case .libraryNew, .libraryOnDeck, .mediaScrobble, .mediaRate: alert.posterImage = payload.metadata?.posterImage
        default: break
        }
        switch event {
        case .databaseCorrupted:
            alert.kind = .plexDatabaseCorrupted
            alert.title = "Plex database corrupted on \(serverName)"
            alert.body = "Plex found corruption in its database. Repair it or restore a backup soon."
            alert.severity = .failure
        case .databaseBackup:
            alert.kind = .plexDatabaseBackup
            alert.title = "Plex database backed up"
            alert.body = "\(serverName) finished its scheduled database backup."
            alert.severity = .success
        case .deviceNew:
            alert.kind = .plexDeviceNew
            alert.title = "New device on \(serverName)"
            var body = "\(who) connected"
            if let player = payload.player?.title { body += " from \(player)" }
            if let local = payload.player?.local {
                body += local ? " on your network" : (payload.player?.publicAddress.map { " at \($0)" } ?? " from outside your network")
            }
            alert.body = body + "."
            alert.severity = .warning
        case .libraryNew:
            alert.kind = .plexLibraryNew
            alert.title = "New on \(serverName)"
            alert.body = what + (payload.metadata?.librarySectionTitle.map { " added to \($0)." } ?? " added.")
        case .libraryOnDeck:
            alert.kind = .plexOnDeck
            alert.title = "On Deck for \(who)"
            alert.body = "\(what) is now On Deck on \(serverName)."
        case .mediaScrobble:
            alert.kind = .plexScrobble
            alert.title = "\(who) watched \(what)"
            alert.body = "Marked as watched on \(serverName)."
        case .mediaRate:
            alert.kind = .plexRate
            let rating = payload.rating ?? payload.metadata?.userRating
            alert.title = "\(who) rated \(what)"
            // Stars like Stark's own rating alert: "Rated ★★★½ on RIVENDELL."
            let stars = rating.map { " \(RatingsCenter.starsText(Int($0.rounded())))" }
            alert.body = "Rated" + (stars ?? "") + " on \(serverName)."
        case .mediaPlay, .mediaPause, .mediaResume, .mediaStop, .playbackStarted:
            return nil
        }
        return alert
    }
}
