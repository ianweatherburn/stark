import Foundation
import Logging
import Observation
import SQLiteNIO
import StarkCore

/// Every alert Stark can raise. Most are off until the owner turns on Apprise, the Events page, or
/// both for them; the ones for changes you make in Stark (ratings, hearts, collections) start on.
enum AlertKind: String, Codable, Sendable, CaseIterable {
    // Streams, from Now Playing on Plex and Silo.
    case streamStarted = "stream.started"
    case streamPaused = "stream.paused"
    case streamResumed = "stream.resumed"
    case streamStopped = "stream.stopped"
    // Stark's own health checks.
    case serverOffline = "server.offline"
    case serverOnline = "server.online"
    case serverUpdate = "server.update"
    // Resource thresholds, from the resource readings (Plex Pass on Plex; disk is Silo only).
    case resourceCPU = "resource.cpu"
    case resourceMemory = "resource.memory"
    case resourceDisk = "resource.disk"
    // Plex webhooks (Plex Pass).
    case plexLibraryNew = "plex.library.new"
    case plexOnDeck = "plex.library.on_deck"
    case plexScrobble = "plex.media.scrobble"
    case plexRate = "plex.media.rate"
    case plexDeviceNew = "plex.device.new"
    case plexDatabaseBackup = "plex.database.backup"
    case plexDatabaseCorrupted = "plex.database.corrupted"
    // New in library: Plex from webhooks, Silo from a check every two minutes.
    case siloLibraryNew = "silo.library.new"
    // Server management: scans, refreshes and scheduled tasks.
    case taskFinished = "server.task.finished"
    case taskOtherFinished = "server.task.other_finished"
    case taskFailed = "server.task.failed"

    case itemRated = "rating.set"
    case favoriteAdded = "favorite.added"
    case favoriteRemoved = "favorite.removed"
    case collectionAdded = "collection.added"
    case collectionRemoved = "collection.removed"

    enum Source: String, Codable, Sendable {
        /// Plex and Silo, from Now Playing.
        case streams
        /// Plex and Silo, from Stark's health checks.
        case health
        /// Plex and Silo, from resource readings Stark takes only while one of these is on.
        case resources
        /// Plex only, from webhooks, which need Plex Pass.
        case plexWebhook
        /// Plex (webhooks) and Silo (a check every two minutes): new movies and episodes, grouped.
        case library
        /// Plex and Silo: background work and scheduled tasks.
        case maintenance
        /// Plex and Silo: ratings, hearts and collection changes made in Stark. The raw value stays
        /// "ratings" so saved settings and the web app keep working.
        case ratings
    }

    var source: Source {
        switch self {
        case .streamStarted, .streamPaused, .streamResumed, .streamStopped: .streams
        case .serverOffline, .serverOnline, .serverUpdate: .health
        case .resourceCPU, .resourceMemory, .resourceDisk: .resources
        case .taskFinished, .taskOtherFinished, .taskFailed: .maintenance
        case .itemRated, .favoriteAdded, .favoriteRemoved, .collectionAdded, .collectionRemoved: .ratings
        case .plexLibraryNew, .siloLibraryNew: .library
        default: .plexWebhook
        }
    }

    var label: String {
        switch self {
        case .streamStarted: "Stream started"
        case .streamPaused: "Stream paused"
        case .streamResumed: "Stream resumed"
        case .streamStopped: "Stream stopped"
        case .serverOffline: "Server offline"
        case .serverOnline: "Server back online"
        case .serverUpdate: "Update available"
        case .resourceCPU: "High CPU"
        case .resourceMemory: "High memory"
        case .resourceDisk: "Disk nearly full"
        case .plexLibraryNew: "New on Plex"
        case .siloLibraryNew: "New on Silo"
        case .plexOnDeck: "New On Deck"
        case .plexScrobble: "Watched"
        case .plexRate: "Rated"
        case .plexDeviceNew: "New device"
        case .plexDatabaseBackup: "Database backed up"
        case .plexDatabaseCorrupted: "Database corrupted"
        case .taskFinished: "Library scan finished"
        case .taskOtherFinished: "Other task finished"
        case .taskFailed: "Task failed"
        case .itemRated: "Rated in Stark"
        case .favoriteAdded: "Hearted in Stark"
        case .favoriteRemoved: "Heart removed in Stark"
        case .collectionAdded: "Added to a collection"
        case .collectionRemoved: "Removed from a collection"
        }
    }

    var help: String {
        switch self {
        case .streamStarted: "Someone starts playing something."
        case .streamPaused: "A stream is paused."
        case .streamResumed: "A paused stream plays again."
        case .streamStopped: "A stream ends or the player closes."
        case .serverOffline: "Stark can't reach a server on two checks in a row."
        case .serverOnline: "A server that was offline answers again."
        case .serverUpdate: "A newer Plex or Silo version is out. Needs Update monitoring on in Settings."
        case .resourceCPU: "CPU stays at \(Int(ResourceThresholds.busyPercent))% or more for \(Int(ResourceThresholds.busyMinutes)) minutes. Plex needs Plex Pass."
        case .resourceMemory: "Memory stays at \(Int(ResourceThresholds.busyPercent))% or more for \(Int(ResourceThresholds.busyMinutes)) minutes. Plex needs Plex Pass."
        case .resourceDisk: "A Silo disk (library or transcode folder) is \(Int(ResourceThresholds.diskPercent))% full or more. Plex doesn't report disk space."
        case .plexLibraryNew: "Movies and episodes added to a Plex library. Needs Plex Pass and the Plex webhook below."
        case .siloLibraryNew: "Movies and episodes added to a Silo library. While this is on, Stark asks each Silo server for its newest items every two minutes."
        case .plexOnDeck: "An item appears in someone's On Deck."
        case .plexScrobble: "Someone watches past 90% of an item."
        case .plexRate: "Someone rates an item."
        case .plexDeviceNew: "A device Plex hasn't seen connects. Plex's own connection tests can trigger it too."
        case .plexDatabaseBackup: "Plex's scheduled database backup finishes."
        case .plexDatabaseCorrupted: "Plex finds corruption in its database."
        case .taskFinished: "A library scan or refresh finishes. Plex reports these the moment they end; for Silo, Stark checks its task list once a minute while this alert is on."
        case .taskOtherFinished: "Any other background task finishes, such as Plex processing subscriptions or Silo cleaning images. These run often, so this is noisy."
        case .taskFailed: "A Silo task ends with an error or is cancelled. Plex doesn't report failures, so this is Silo only."
        case .itemRated: "You rate a movie, show, season or episode in Stark, on Plex or Silo. Plex's own Rated alert under Plex webhooks covers ratings made anywhere else, by anyone."
        case .favoriteAdded: "You tap the heart in Stark: a title goes on your Plex Watchlist or your Silo Favorites."
        case .favoriteRemoved: "You tap a filled heart in Stark: a title comes off your Plex Watchlist or your Silo Favorites."
        case .collectionAdded: "You add a title to a collection in Stark, including a new collection you make for it."
        case .collectionRemoved: "You take a title out of a collection in Stark."
        }
    }

    /// Where the alert goes until the owner changes it. Changes you make in Stark start on, so
    /// you get a record of them; everything else starts off to avoid noise.
    var defaultRoute: AlertRoute {
        switch self {
        case .itemRated, .favoriteAdded, .favoriteRemoved, .collectionAdded, .collectionRemoved:
            AlertRoute(apprise: true, events: true)
        default:
            AlertRoute()
        }
    }
}

/// Where one alert goes. Both off means the alert is off.
struct AlertRoute: Codable, Sendable, Hashable {
    var apprise: Bool = false
    var events: Bool = false
}

/// One raised alert.
struct StarkAlert: Sendable {
    var kind: AlertKind
    var serverID: String?
    var serverName: String?
    var title: String
    var body: String
    var severity: StarkNotification.Severity = .info
    var account: String?
    var player: String?
    var media: String?
    /// The server's image path for the title's poster, attached to Apprise messages when the
    /// owner switches that on.
    var posterImage: String?
    /// The person the alert is about (whose stream, who rated), so they see it on their Events page.
    var personID: Int?
}

/// Fetches a poster from a server: (server id, image path) to image bytes and type.
typealias PosterLoader = @Sendable (String, String) async -> NotificationAttachment?

/// An alert as stored for the Events page.
struct EventRecord: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var at: Date
    var kind: String
    var serverID: String?
    var serverName: String?
    var title: String
    var body: String
    var severity: String
    /// `sent`, `off`, `no_apprise`, `throttled` or `failed: <why>`.
    var apprise: String
    /// The person it's about, if any.
    var personID: Int?
}

/// The newest events, observed by the browser's live event stream.
@MainActor
@Observable
final class EventFeed {
    private(set) var recent: [EventRecord] = []
    nonisolated static let limit = 100

    func load(_ records: [EventRecord]) {
        recent = Array(records.prefix(Self.limit))
    }

    func add(_ record: EventRecord) {
        recent.insert(record, at: 0)
        if recent.count > Self.limit { recent.removeLast(recent.count - Self.limit) }
    }

    func clear() {
        recent = []
    }

    func clear(serverID: String) {
        recent.removeAll { $0.serverID == serverID }
    }

    func updates() -> Observations<[EventRecord], Never> {
        Observations { self.recent }
    }
}

/// Routes each alert to Apprise and the Events page, as the owner chose.
actor AlertCenter {
    let database: Database
    let notifier: Notifier
    let feed: EventFeed
    let logger: Logger

    /// Events kept in the database. Older ones are deleted.
    static let retainedEvents = 2000
    /// At most this many Apprise messages per alert kind in `throttleWindow`, so a large library
    /// scan or a flapping server doesn't flood your phone. The Events page still gets every one.
    static let throttleLimit = 10
    static let throttleWindow: TimeInterval = 10 * 60
    static let settingsKey = "alert_routes"

    private var recentSends: [AlertKind: [Date]] = [:]
    private var cachedRoutes: [AlertKind: AlertRoute]?
    private var posterLoader: PosterLoader?

    func setPosterLoader(_ loader: @escaping PosterLoader) {
        posterLoader = loader
    }

    init(database: Database, notifier: Notifier, feed: EventFeed, logger: Logger) {
        self.database = database
        self.notifier = notifier
        self.feed = feed
        self.logger = logger
    }

    // MARK: Settings

    /// Every alert's route: what the owner saved, else the alert's default.
    func routes() async -> [AlertKind: AlertRoute] {
        if let cachedRoutes { return cachedRoutes }
        var result = Dictionary(uniqueKeysWithValues: AlertKind.allCases.map { ($0, $0.defaultRoute) })
        if let raw = try? await database.query("SELECT value FROM settings WHERE key = ?", [.text(Self.settingsKey)]).first?.column("value")?.string,
           let decoded = try? JSONDecoder().decode([String: AlertRoute].self, from: Data(raw.utf8)) {
            for (key, route) in decoded {
                if let kind = AlertKind(rawValue: key) { result[kind] = route }
            }
        }
        cachedRoutes = result
        return result
    }

    func route(for kind: AlertKind) async -> AlertRoute {
        await routes()[kind] ?? kind.defaultRoute
    }

    func update(_ changes: [String: AlertRoute]) async throws -> [AlertKind: AlertRoute] {
        var current = await routes()
        for (key, route) in changes {
            guard let kind = AlertKind(rawValue: key) else {
                throw UserFacingError(status: 400, message: "Stark has no alert called \(key).")
            }
            current[kind] = route
        }
        let stored = Dictionary(uniqueKeysWithValues: current.map { ($0.key.rawValue, $0.value) })
        let json = String(decoding: try JSONEncoder().encode(stored), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [.text(Self.settingsKey), .text(json)]
        )
        cachedRoutes = current
        return current
    }

    // MARK: Raising

    /// Sends and records one alert as its route says. Returns the stored event, if any.
    @discardableResult
    func raise(_ alert: StarkAlert, now: Date = Date()) async -> EventRecord? {
        let route = await route(for: alert.kind)
        guard route.apprise || route.events else { return nil }
        var apprise = "off"
        if route.apprise {
            if !notifier.isConfigured {
                apprise = "no_apprise"
            } else if !allowSend(alert.kind, now: now) {
                apprise = "throttled"
            } else {
                var attachment: NotificationAttachment?
                if let image = alert.posterImage, let serverID = alert.serverID, let posterLoader,
                   await notifier.settings().attachPosters == true {
                    attachment = await posterLoader(serverID, image)
                }
                apprise = await notifier.send(
                    StarkNotification(title: alert.title, body: alert.body, severity: alert.severity), attachment: attachment
                ).recordValue
            }
        }
        guard route.events else { return nil }
        do {
            let rows = try await database.query(
                """
                INSERT INTO events (at, kind, server_id, server_name, title, body, severity, account, player, media, apprise, person_id)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id
                """,
                [
                    .float(now.timeIntervalSince1970), .text(alert.kind.rawValue),
                    Self.text(alert.serverID), Self.text(alert.serverName, limit: 200),
                    .text(String(alert.title.prefix(300))), .text(String(alert.body.prefix(4000))),
                    .text(alert.severity.rawValue),
                    Self.text(alert.account, limit: 200), Self.text(alert.player, limit: 200), Self.text(alert.media, limit: 300),
                    .text(String(apprise.prefix(300))),
                    alert.personID.map { .integer($0) } ?? .null,
                ]
            )
            try await database.query(
                "DELETE FROM events WHERE id <= (SELECT MAX(id) FROM events) - ?", [.integer(Self.retainedEvents)]
            )
            let record = EventRecord(
                id: rows.first?.column("id")?.integer ?? 0, at: now, kind: alert.kind.rawValue,
                serverID: alert.serverID, serverName: alert.serverName, title: alert.title, body: alert.body,
                severity: alert.severity.rawValue, apprise: apprise, personID: alert.personID
            )
            await feed.add(record)
            return record
        } catch {
            logger.error("Couldn't store the \(alert.kind.rawValue) event: \(error)")
            return nil
        }
    }

    private static func text(_ value: String?, limit: Int = 100) -> SQLiteData {
        value.map { .text(String($0.prefix(limit))) } ?? .null
    }

    private func allowSend(_ kind: AlertKind, now: Date) -> Bool {
        var times = (recentSends[kind] ?? []).filter { now.timeIntervalSince($0) < Self.throttleWindow }
        defer { recentSends[kind] = times }
        guard times.count < Self.throttleLimit else { return false }
        times.append(now)
        return true
    }

    // MARK: Reading

    /// The newest events; with a server, only that server's and Stark's own (no server); with a
    /// person, only theirs. `since` keeps events at or after a time, and `before` (an event id from
    /// the previous page) pages back through older ones.
    func recentEvents(
        limit: Int = EventFeed.limit, serverID: String? = nil, personID: Int? = nil, since: Date? = nil, before: Int? = nil
    ) async throws -> [EventRecord] {
        var clauses: [String] = []
        var binds: [SQLiteData] = []
        if let since {
            clauses.append("at >= ?")
            binds.append(.float(since.timeIntervalSince1970))
        }
        if let before {
            clauses.append("id < ?")
            binds.append(.integer(before))
        }
        if let serverID {
            clauses.append("(server_id = ? OR server_id IS NULL)")
            binds.append(.text(serverID))
        }
        if let personID {
            clauses.append("person_id = ?")
            binds.append(.integer(personID))
        }
        let rows = try await database.query(
            """
            SELECT id, at, kind, server_id, server_name, title, body, severity, apprise, person_id FROM events
            \(clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")) ORDER BY id DESC LIMIT ?
            """,
            binds + [.integer(limit)]
        )
        return rows.compactMap { row in
            guard let id = row.column("id")?.integer, let at = row.column("at")?.double,
                  let kind = row.column("kind")?.string, let title = row.column("title")?.string,
                  let body = row.column("body")?.string, let severity = row.column("severity")?.string,
                  let apprise = row.column("apprise")?.string
            else { return nil }
            return EventRecord(
                id: id, at: Date(timeIntervalSince1970: at), kind: kind,
                serverID: row.column("server_id")?.string, serverName: row.column("server_name")?.string,
                title: title, body: body, severity: severity, apprise: apprise, personID: row.column("person_id")?.integer
            )
        }
    }

    /// Deletes every event, or only one server's.
    func clearEvents(serverID: String? = nil) async throws {
        if let serverID {
            try await database.query("DELETE FROM events WHERE server_id = ?", [.text(serverID)])
            await feed.clear(serverID: serverID)
        } else {
            try await database.query("DELETE FROM events")
            await feed.clear()
        }
    }
}
