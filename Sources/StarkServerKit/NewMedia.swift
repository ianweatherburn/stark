import Foundation
import Logging
import ServiceLifecycle
import PlexKit
import SiloKit
import SQLiteNIO
import StarkCore

// MARK: - Arrivals

/// One new item a server reported: a Plex `library.new` webhook, or an item Silo's catalog
/// lists as newly added.
struct NewMediaArrival: Sendable, Equatable {
    enum Kind: String, Sendable, Equatable {
        /// One episode, with its season and episode numbers.
        case episode
        /// A show (or a season) with no episode details: Plex sends this when one scan finds
        /// several episodes. Stark asks Plex which episodes they were.
        case show
        case movie
        /// Anything else (music, photos): sent on its own, as before.
        case other
    }

    var kind: Kind
    /// The item's id on its server: the episode's, movie's or show's.
    var key: String
    /// The episode's or movie's title, the show's for `.show`, or the full text for `.other`.
    var title: String
    var showKey: String?
    var showTitle: String?
    var showYear: Int?
    var season: Int?
    var episode: Int?
    /// A movie's year.
    var year: Int?
    var library: String?
    /// Plex's library id, so Stark reads only that library when it looks up a show's episodes.
    var librarySectionID: String?
    /// The server's poster path (the show's for an episode).
    var posterImage: String?
}

extension NewMediaArrival {
    /// The arrival a Plex `library.new` webhook describes.
    init?(plex metadata: PlexWebhookPayload.Metadata) {
        let library = metadata.librarySectionTitle
        let section = metadata.librarySectionID?.value
        switch metadata.type {
        case "episode":
            self.init(
                kind: .episode, key: metadata.ratingKey ?? "title:\(metadata.displayTitle)", title: metadata.title ?? "Untitled",
                showKey: metadata.grandparentRatingKey ?? metadata.grandparentTitle.map { "title:\($0)" },
                showTitle: metadata.grandparentTitle, season: metadata.parentIndex, episode: metadata.index,
                library: library, librarySectionID: section, posterImage: metadata.posterImage
            )
        case "show":
            let key = metadata.ratingKey ?? "title:\(metadata.title ?? "Untitled")"
            self.init(
                kind: .show, key: key, title: metadata.title ?? "Untitled", showKey: key, showTitle: metadata.title,
                showYear: metadata.year, library: library, librarySectionID: section, posterImage: metadata.posterImage
            )
        case "season":
            guard let show = metadata.parentRatingKey else { return nil }
            self.init(
                kind: .show, key: metadata.ratingKey ?? show, title: metadata.parentTitle ?? metadata.title ?? "Untitled", showKey: show,
                showTitle: metadata.parentTitle, library: library, librarySectionID: section,
                posterImage: metadata.parentThumb ?? metadata.thumb
            )
        case "movie":
            self.init(kind: .movie, key: metadata.ratingKey ?? "title:\(metadata.displayTitle)", title: metadata.title ?? "Untitled", year: metadata.year, library: library,
                      librarySectionID: section, posterImage: metadata.posterImage)
        default:
            self.init(kind: .other, key: metadata.ratingKey ?? metadata.displayTitle, title: metadata.displayTitle, library: library,
                      posterImage: metadata.posterImage)
        }
    }

    /// The arrival for a movie or episode Silo added.
    init(silo item: SiloAddedItem) {
        if item.kind == "episode" {
            self.init(
                kind: .episode, key: item.id, title: item.title,
                showKey: item.seriesID ?? item.series.map { "title:\($0)" }, showTitle: item.series,
                season: item.season, episode: item.episode, library: item.library, posterImage: item.poster
            )
        } else {
            self.init(kind: .movie, key: item.id, title: item.title, year: item.year, library: item.library, posterImage: item.poster)
        }
    }

    init(plex episode: PlexAddedEpisode, showKey: String) {
        self.init(
            kind: .episode, key: episode.ratingKey, title: episode.title ?? "Untitled", showKey: showKey, showTitle: episode.show,
            season: episode.season, episode: episode.episode, library: episode.library, posterImage: episode.poster
        )
    }
}

// MARK: - Settings

/// How long Stark holds new-media alerts to group them.
struct NewMediaGrouping: Codable, Sendable, Equatable {
    /// Send once nothing new has arrived for this long.
    var quietMinutes: Int = 2
    /// Send anyway once the first item has waited this long.
    var maxMinutes: Int = 15

    static let quietChoices = [1, 2, 5, 10]
    static let maxChoices = [5, 10, 15, 30, 60]
    static let settingsKey = "new_media_grouping"

    var isValid: Bool {
        Self.quietChoices.contains(quietMinutes) && Self.maxChoices.contains(maxMinutes) && maxMinutes >= quietMinutes
    }
}

// MARK: - Collector

/// Holds new-media alerts for a short while so that a batch becomes one message: every episode
/// of one show in one message, and every movie in another. Remembers what it announced, so a
/// repeated webhook for the same episodes sends nothing.
actor NewMediaCollector {
    /// Finds a Plex show's episodes added since a time. Nil when Stark couldn't ask.
    typealias EpisodeLookup = @Sendable (_ serverID: String, _ section: String?, _ showKey: String, _ since: Date) async -> [PlexAddedEpisode]?

    struct Pending: Sendable {
        var kind: AlertKind
        var serverID: String
        var serverName: String
        var firstAt: Date
        var lastAt: Date
        var arrivals: [NewMediaArrival]
    }

    /// How long Stark remembers an announced item.
    static let rememberFor: TimeInterval = 7 * 86400
    /// When Plex names only the show, Stark counts episodes added this long before the first
    /// webhook, because Plex sends the webhook some time after the scan adds the files. Episodes
    /// already announced are left out.
    static let lookBack: TimeInterval = 60 * 60

    let database: Database
    let alerts: AlertCenter
    let logger: Logger
    private var episodeLookup: EpisodeLookup?
    private var pending: [String: Pending] = [:]
    private var cachedGrouping: NewMediaGrouping?

    init(database: Database, alerts: AlertCenter, logger: Logger) {
        self.database = database
        self.alerts = alerts
        self.logger = logger
    }

    func setEpisodeLookup(_ lookup: @escaping EpisodeLookup) {
        episodeLookup = lookup
    }

    // MARK: Settings

    func grouping() async -> NewMediaGrouping {
        if let cachedGrouping { return cachedGrouping }
        var value = NewMediaGrouping()
        if let raw = try? await database.query("SELECT value FROM settings WHERE key = ?", [.text(NewMediaGrouping.settingsKey)]).first?.column("value")?.string,
           let decoded = try? JSONDecoder().decode(NewMediaGrouping.self, from: Data(raw.utf8)), decoded.isValid {
            value = decoded
        }
        cachedGrouping = value
        return value
    }

    func setGrouping(_ value: NewMediaGrouping) async throws {
        guard value.isValid else {
            throw UserFacingError(status: 400, message: "Choose a quiet period of 1, 2, 5 or 10 minutes and a longest wait of 5, 10, 15, 30 or 60 minutes, no shorter than the quiet period.")
        }
        let json = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [.text(NewMediaGrouping.settingsKey), .text(json)]
        )
        cachedGrouping = value
    }

    // MARK: Collecting

    /// The group an arrival joins: one per show, one for all movies, and one per other item.
    static func groupKey(_ arrival: NewMediaArrival, serverID: String) -> String {
        switch arrival.kind {
        case .episode, .show: "\(serverID)|show|\(arrival.showKey ?? arrival.key)"
        case .movie: "\(serverID)|movies"
        case .other: "\(serverID)|item|\(arrival.key)"
        }
    }

    /// Holds an arrival until its group goes quiet. Does nothing while the alert is off.
    func add(_ arrival: NewMediaArrival, kind: AlertKind, serverID: String, serverName: String, now: Date = Date()) async {
        let route = await alerts.route(for: kind)
        guard route.apprise || route.events else { return }
        let key = Self.groupKey(arrival, serverID: serverID)
        if var group = pending[key] {
            group.lastAt = now
            group.serverName = serverName
            group.arrivals.append(arrival)
            pending[key] = group
        } else {
            pending[key] = Pending(kind: kind, serverID: serverID, serverName: serverName, firstAt: now, lastAt: now, arrivals: [arrival])
        }
    }

    var pendingCount: Int { pending.count }

    /// Sends every group that has gone quiet or waited long enough.
    func flushDue(now: Date = Date()) async {
        let grouping = await grouping()
        let quiet = TimeInterval(grouping.quietMinutes * 60)
        let longest = TimeInterval(grouping.maxMinutes * 60)
        let due = pending.filter { now.timeIntervalSince($0.value.lastAt) >= quiet || now.timeIntervalSince($0.value.firstAt) >= longest }
        guard !due.isEmpty else { return }
        for key in due.keys { pending[key] = nil }
        try? await database.query("DELETE FROM announced_media WHERE at < ?", [.float(now.addingTimeInterval(-Self.rememberFor).timeIntervalSince1970)])
        for group in due.values.sorted(by: { $0.firstAt < $1.firstAt }) {
            await send(group, now: now)
        }
    }

    /// Sends every held group now. For tests and shutdown.
    func flushAll(now: Date = Date()) async {
        let groups = pending.values.sorted { $0.firstAt < $1.firstAt }
        pending = [:]
        for group in groups { await send(group, now: now) }
    }

    private func send(_ group: Pending, now: Date) async {
        guard let first = group.arrivals.first else { return }
        var alert: StarkAlert?
        var announce: [String] = []
        switch first.kind {
        case .episode, .show:
            var episodes = group.arrivals.filter { $0.kind == .episode }
            let showArrivals = group.arrivals.filter { $0.kind == .show }
            let showKey = first.showKey ?? first.key
            var lookupFailed = false
            if !showArrivals.isEmpty {
                let section = group.arrivals.compactMap(\.librarySectionID).first
                if let episodeLookup,
                   let found = await episodeLookup(group.serverID, section, showKey, group.firstAt.addingTimeInterval(-Self.lookBack)) {
                    episodes += found.map { NewMediaArrival(plex: $0, showKey: showKey) }
                } else {
                    lookupFailed = true
                }
            }
            episodes = Self.unique(episodes)
            let announced = await announcedKeys(serverID: group.serverID, keys: episodes.map(\.key) + ["show:\(showKey)"])
            let fresh = episodes.filter { !announced.contains($0.key) }
            let showTitle = group.arrivals.compactMap(\.showTitle).first ?? first.title
            let showYear = group.arrivals.compactMap(\.showYear).first
            let library = group.arrivals.compactMap(\.library).first
            let poster = showArrivals.compactMap(\.posterImage).first ?? group.arrivals.compactMap(\.posterImage).first
                ?? episodes.compactMap(\.posterImage).first
            if !fresh.isEmpty {
                alert = StarkAlert(
                    kind: group.kind, serverID: group.serverID, serverName: group.serverName, title: "New on \(group.serverName)",
                    body: Self.showBody(show: showTitle, year: showYear, episodes: fresh, library: library),
                    media: Self.showName(showTitle, showYear), posterImage: poster
                )
                announce = fresh.map(\.key) + ["show:\(showKey)"]
            } else if !showArrivals.isEmpty, episodes.isEmpty, !announced.contains("show:\(showKey)") {
                // Plex named the show and Stark couldn't find which episodes: say what Plex said.
                if lookupFailed { logger.info("Couldn't look up the new episodes of \(showTitle) on \(group.serverName); sent the show alone.") }
                alert = StarkAlert(
                    kind: group.kind, serverID: group.serverID, serverName: group.serverName, title: "New on \(group.serverName)",
                    body: Self.showName(showTitle, showYear) + Self.addedTo(library) + ".",
                    media: Self.showName(showTitle, showYear), posterImage: poster
                )
                announce = ["show:\(showKey)"]
            } else {
                logger.debug("New-media alert for \(showTitle) on \(group.serverName) skipped: nothing that wasn't announced already.")
            }
        case .movie:
            let announced = await announcedKeys(serverID: group.serverID, keys: group.arrivals.map(\.key))
            let fresh = group.arrivals.filter { !announced.contains($0.key) }
            guard !fresh.isEmpty else { return }
            alert = StarkAlert(
                kind: group.kind, serverID: group.serverID, serverName: group.serverName, title: "New on \(group.serverName)",
                body: Self.moviesBody(fresh), media: Self.uniqueMovies(fresh).map(\.name).joined(separator: ", "),
                posterImage: fresh.compactMap(\.posterImage).first
            )
            announce = fresh.map(\.key)
        case .other:
            let announced = await announcedKeys(serverID: group.serverID, keys: [first.key])
            guard announced.isEmpty else { return }
            alert = StarkAlert(
                kind: group.kind, serverID: group.serverID, serverName: group.serverName, title: "New on \(group.serverName)",
                body: first.title + Self.addedTo(first.library) + ".", media: first.title, posterImage: first.posterImage
            )
            announce = [first.key]
        }
        guard let alert else { return }
        await remember(serverID: group.serverID, keys: announce, now: now)
        await alerts.raise(alert, now: now)
    }

    // MARK: Remembering

    private func announcedKeys(serverID: String, keys: [String]) async -> Set<String> {
        guard !keys.isEmpty else { return [] }
        var found: Set<String> = []
        // SQLite allows 999 bound values; batches stay well under that.
        for chunk in stride(from: 0, to: keys.count, by: 400).map({ Array(keys[$0..<min($0 + 400, keys.count)]) }) {
            let marks = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let rows = (try? await database.query(
                "SELECT item_key FROM announced_media WHERE server_id = ? AND item_key IN (\(marks))",
                [.text(serverID)] + chunk.map { .text($0) }
            )) ?? []
            for row in rows { if let key = row.column("item_key")?.string { found.insert(key) } }
        }
        return found
    }

    private func remember(serverID: String, keys: [String], now: Date) async {
        for key in keys {
            try? await database.query(
                "INSERT INTO announced_media (server_id, item_key, at) VALUES (?, ?, ?) ON CONFLICT(server_id, item_key) DO UPDATE SET at = excluded.at",
                [.text(serverID), .text(String(key.prefix(200))), .float(now.timeIntervalSince1970)]
            )
        }
    }

    // MARK: Wording

    static func unique(_ episodes: [NewMediaArrival]) -> [NewMediaArrival] {
        var seen: Set<String> = []
        return episodes.filter { seen.insert($0.key).inserted }
    }

    static func showName(_ title: String, _ year: Int?) -> String {
        guard let year, !title.hasSuffix("(\(year))") else { return title }
        return "\(title) (\(year))"
    }

    static func addedTo(_ library: String?) -> String {
        library.map { " added to \($0)" } ?? " added"
    }

    static func pad(_ number: Int) -> String {
        number < 10 ? "0\(number)" : String(number)
    }

    /// "S01E01–E04, S01E06, S02E01": runs of episodes in each season, numbers padded to two digits.
    static func episodeRanges(_ episodes: [(season: Int, episode: Int)]) -> String {
        let seasons = Dictionary(grouping: Set(episodes.map { "\($0.season)|\($0.episode)" }).compactMap { text -> (Int, Int)? in
            let parts = text.split(separator: "|").compactMap { Int($0) }
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, by: \.0)
        var parts: [String] = []
        for season in seasons.keys.sorted() {
            let numbers = (seasons[season] ?? []).map(\.1).sorted()
            var start = numbers[0], previous = numbers[0]
            func close() {
                parts.append(start == previous ? "S\(pad(season))E\(pad(start))" : "S\(pad(season))E\(pad(start))–E\(pad(previous))")
            }
            for number in numbers.dropFirst() {
                if number == previous + 1 {
                    previous = number
                } else {
                    close()
                    start = number
                    previous = number
                }
            }
            close()
        }
        return parts.joined(separator: ", ")
    }

    /// "The Summit (2023) · S01E01–E04, S01E06 added to Shows (5 episodes)."
    static func showBody(show: String, year: Int?, episodes: [NewMediaArrival], library: String?) -> String {
        let numbered = episodes.compactMap { episode -> (season: Int, episode: Int)? in
            guard let season = episode.season, let number = episode.episode else { return nil }
            return (season, number)
        }
        let count = episodes.count
        var parts = [showName(show, year)]
        if !numbered.isEmpty { parts.append(episodeRanges(numbered)) }
        if count == 1, let only = episodes.first, !only.title.isEmpty, only.title != show { parts.append(only.title) }
        return parts.joined(separator: " · ") + addedTo(library) + " (\(count) episode\(count == 1 ? "" : "s"))."
    }

    struct MovieLine: Equatable {
        var name: String
        var libraries: [String]
    }

    /// One line per title: a copy in two libraries (HD and 4K) is listed once.
    static func uniqueMovies(_ movies: [NewMediaArrival]) -> [MovieLine] {
        var order: [String] = []
        var lines: [String: MovieLine] = [:]
        for movie in movies {
            let name = showName(movie.title, movie.year)
            let key = name.lowercased()
            if lines[key] == nil {
                order.append(key)
                lines[key] = MovieLine(name: name, libraries: [])
            }
            if let library = movie.library, lines[key]?.libraries.contains(library) == false { lines[key]?.libraries.append(library) }
        }
        return order.compactMap { lines[$0] }
    }

    static func joinedList(_ items: [String]) -> String {
        switch items.count {
        case 0: ""
        case 1: items[0]
        default: items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }

    /// "Heat (1995) added to Movies." or "3 movies added to Movies: Heat (1995), Dune (2021), Alien (1979)."
    static func moviesBody(_ movies: [NewMediaArrival]) -> String {
        let lines = uniqueMovies(movies)
        var libraries: [String] = []
        for line in lines { for library in line.libraries where !libraries.contains(library) { libraries.append(library) } }
        let to = libraries.isEmpty ? " added" : " added to \(joinedList(libraries))"
        if lines.count == 1 { return lines[0].name + to + "." }
        return "\(lines.count) movies\(to): " + lines.map(\.name).joined(separator: ", ") + "."
    }
}

// MARK: - Silo checks

/// Checks each Silo server's newest movies and episodes every two minutes, only while the
/// "New on Silo" alert is on, and hands new ones to the collector. The first check after Stark
/// starts (or the alert is turned on) only notes where the library stands.
actor SiloNewMediaWatcher {
    static let interval: TimeInterval = 120
    static let librariesRefresh: TimeInterval = 3600

    let servers: ServerManager
    let board: StatusBoard
    let alerts: AlertCenter
    let collector: NewMediaCollector
    let logger: Logger

    /// The newest added time seen in each library, keyed by server id then library id.
    private var newest: [String: [String: Date]] = [:]
    private var lastCheck: [String: Date] = [:]
    private var libraries: [String: (at: Date, list: [LibraryInfo])] = [:]

    init(servers: ServerManager, board: StatusBoard, alerts: AlertCenter, collector: NewMediaCollector, logger: Logger) {
        self.servers = servers
        self.board = board
        self.alerts = alerts
        self.collector = collector
        self.logger = logger
    }

    func tick(now: Date = Date()) async {
        let route = await alerts.route(for: .siloLibraryNew)
        guard route.apprise || route.events else {
            newest = [:]
            lastCheck = [:]
            return
        }
        for status in await board.snapshot where status.kind == .silo && status.health == .online {
            guard let connection = status.activeConnection,
                  lastCheck[status.id].map({ now.timeIntervalSince($0) >= Self.interval - 1 }) ?? true else { continue }
            lastCheck[status.id] = now
            guard case .silo(let silo)? = try? await servers.client(serverID: status.id, connection: connection) else { continue }
            await check(silo, serverID: status.id, serverName: status.name, now: now)
        }
    }

    func check(_ silo: SiloClient, serverID: String, serverName: String, now: Date = Date()) async {
        var list = libraries[serverID]?.list
        if list == nil || now.timeIntervalSince(libraries[serverID]?.at ?? .distantPast) >= Self.librariesRefresh {
            if let fresh = try? await silo.libraries() {
                libraries[serverID] = (now, fresh)
                list = fresh
            }
        }
        for library in list ?? [] {
            let items: [SiloAddedItem]
            do {
                items = try await silo.newestItems(in: library)
            } catch {
                logger.debug("Couldn't read the newest items in \(library.name) on \(serverName): \(error)")
                continue
            }
            await note(items, serverID: serverID, serverName: serverName, library: library.id, now: now)
        }
    }

    /// Hands on the items newer than the last check. The first check only notes the newest.
    func note(_ items: [SiloAddedItem], serverID: String, serverName: String, library: String, now: Date = Date()) async {
        let latest = items.map(\.addedAt).max()
        guard let previous = newest[serverID]?[library] else {
            newest[serverID, default: [:]][library] = latest ?? .distantPast
            return
        }
        if let latest, latest > previous { newest[serverID, default: [:]][library] = latest }
        for item in items.filter({ $0.addedAt > previous }).sorted(by: { $0.addedAt < $1.addedAt }) {
            await collector.add(NewMediaArrival(silo: item), kind: .siloLibraryNew, serverID: serverID, serverName: serverName, now: now)
        }
    }
}

/// Sends grouped new-media alerts as they come due, and runs the Silo checks.
struct NewMediaService: Service {
    let collector: NewMediaCollector
    let silo: SiloNewMediaWatcher

    func run() async throws {
        try? await Task.sleep(for: .seconds(20))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await silo.tick()
            await collector.flushDue()
            try await Task.sleep(for: .seconds(10))
        }
    }
}
