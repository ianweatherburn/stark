import Foundation
import Hummingbird
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import SQLiteNIO
import StarkCore

// Star ratings, 1 to 10 (five stars with half stars), on Plex and Silo.
//
// A rating belongs to the account that set it. Stark rates as the account it signs in with (the
// Plex server owner, or the Silo API key's owner), so ratings set in Stark are yours. Where the
// ratings come from, without extra load on the servers:
// - Set in Stark: stored at once.
// - Your own ratings set elsewhere: read from each server once a day (Plex lists each library best
//   rated first and Stark stops at the first unrated title; Silo lists the profile's ratings).
// - Other people's: only Plex tells, through its rating webhook (Plex Pass). Silo has no way for
//   an admin to read another account's ratings.

/// A title's rating: the stars and who gave them.
struct RatingResponse: ResponseCodable {
    var serverID: String
    var itemID: String
    /// Your rating, 1 to 10, nil when unrated.
    var rating: Int?
}

struct RatingRequest: Decodable {
    /// 1 to 10, or nil to clear.
    var rating: Int?
    /// What the page knows about a season or show it rates, kept with the rating.
    var context: RatingContext?
}

struct RatingContext: Codable, Sendable {
    /// "season" or "show".
    var kind: String?
    var title: String?
    var showTitle: String?
    var season: Int?
}

struct RatingParentsResponse: ResponseCodable {
    var parents: [RatingParent]
}

/// One rated title for the Insights drill-down.
struct RatedTitle: Codable, Sendable {
    var serverID: String
    var itemID: String
    var mediaType: String?
    var title: String
    var subtitle: String?
    var poster: String?
    var rating: Int
    var ratedAt: Double
    var user: String
    var personID: Int?
}

struct RatingsSummary: ResponseCodable {
    /// Count per rating 1 to 10 (index 0 is 1, half a star), movies and TV apart.
    var buckets: [StatsSplit]
    var total: Int
    /// Average on the 1 to 10 scale, nil with no ratings.
    var average: Double?
    var people: Int
    /// Ratings from Silo are only the owner's; Plex adds other people's through its webhook.
    var othersAvailable: Bool
}

struct RatedTitles: ResponseCodable {
    var rating: Int?
    var titles: [RatedTitle]
}

actor RatingsCenter {
    let database: Database
    let servers: ServerManager
    let statusBoard: StatusBoard
    let watch: WatchHistory
    let alerts: AlertCenter
    let logger: Logger

    static let syncInterval: TimeInterval = 24 * 3600
    /// How long a rating set in Stark on Plex silences Plex's own rating webhook for that title.
    static let echoWindow: TimeInterval = 120

    /// Acts as other people on Plex, to read their own ratings each day.
    private var userClients: UserClients?
    private var lastSync: [String: Date] = [:]
    private var syncing: Set<String> = []
    private var setInStark: [String: Date] = [:]
    /// An episode's season and show don't change, so each is asked of the server once while Stark runs.
    private var parentsCache: [String: [RatingParent]] = [:]

    init(database: Database, servers: ServerManager, statusBoard: StatusBoard, watch: WatchHistory, alerts: AlertCenter, logger: Logger) {
        self.database = database
        self.servers = servers
        self.statusBoard = statusBoard
        self.watch = watch
        self.alerts = alerts
        self.logger = logger
    }

    func attach(_ userClients: UserClients) {
        self.userClients = userClients
    }

    // MARK: Facts kept with a rating

    struct Facts: Sendable {
        var mediaType: String?
        var title: String?
        var seriesTitle: String?
        var season: Int?
        var episode: Int?
        var year: Int?
        var poster: String?

        /// From Media details: an episode's `title` is its show and `subtitle` reads "S1 · E9 – Name".
        init(_ details: MediaDetails) {
            mediaType = details.mediaType == "series" ? "show" : details.mediaType
            year = details.year
            poster = details.posterPath
            if details.mediaType == "episode" {
                seriesTitle = details.title
                let parsed = Self.episode(details.subtitle)
                season = parsed.season
                episode = parsed.episode
                title = parsed.name ?? details.title
            } else {
                title = details.title
            }
        }

        init(mediaType: String?, title: String?, seriesTitle: String? = nil, season: Int? = nil, episode: Int? = nil, year: Int? = nil, poster: String? = nil) {
            self.mediaType = mediaType
            self.title = title
            self.seriesTitle = seriesTitle
            self.season = season
            self.episode = episode
            self.year = year
            self.poster = poster
        }

        static func episode(_ subtitle: String?) -> (season: Int?, episode: Int?, name: String?) {
            guard let subtitle else { return (nil, nil, nil) }
            let parts = subtitle.components(separatedBy: " – ")
            let code = parts.first ?? ""
            let numbers = code.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            let name = parts.count > 1 ? parts.dropFirst().joined(separator: " – ") : nil
            return (numbers.count >= 2 ? numbers[0] : nil, numbers.count >= 2 ? numbers[1] : nil, name)
        }
    }

    // MARK: Your ratings

    /// The account Stark rates as on a server: Plex's owner (account 1) or the Silo key's owner.
    func ownerAccount(_ status: ServerStatus) async throws -> Int? {
        switch status.kind {
        case .plex:
            return try await watch.accountID(serverID: status.id, externalID: "1", name: nil)
        case .silo:
            guard let owner = try await setting("watch.\(status.id).owner") else { return nil }
            return try await watch.accountID(serverID: status.id, externalID: owner, name: nil)
        default:
            return nil
        }
    }

    /// The account someone rates as on a server: the owner's, or the Stark user's own.
    func account(_ principal: Principal, _ status: ServerStatus) async throws -> Int? {
        guard let person = principal.personID else { return try await ownerAccount(status) }
        return try await database.query(
            "SELECT id FROM watch_accounts WHERE person_id = ? AND server_id = ? ORDER BY id LIMIT 1", [.integer(person), .text(status.id)]
        ).first?.column("id")?.integer
    }

    /// Your rating of a title, from what Stark knows. No server is asked.
    func stored(serverID: String, itemID: String, principal: Principal = .owner("")) async throws -> Int? {
        guard let status = await statusBoard.statuses[serverID], let account = try await account(principal, status) else { return nil }
        return try await database.query(
            "SELECT rating FROM ratings WHERE server_id = ? AND item_id = ? AND account_id = ?", [.text(serverID), .text(itemID), .integer(account)]
        ).first?.column("rating")?.integer
    }

    /// Sets or clears your rating on the server, keeps it, and raises the "Rated in Stark" alert.
    func set(_ status: ServerStatus, client: ServerClient, itemID: String, rating: Int?, context: RatingContext? = nil,
             by principal: Principal = .owner(""), now: Date = Date()) async throws -> RatingResponse {
        if let rating, !(1...10).contains(rating) { throw HTTPError(.badRequest, message: "A rating is 1 to 10 (half a star to five stars).") }
        switch client {
        case .plex(let plex):
            try await plex.rate(ratingKey: itemID, rating: rating)
            setInStark["\(status.id)|\(itemID)"] = now
        case .silo(let silo):
            try await silo.rate(contentID: itemID, rating: rating)
        }
        var details: MediaDetails?
        if let connection = status.activeConnection {
            details = try? await servers.mediaDetails(serverID: status.id, itemID: itemID, connection: connection)
        }
        var facts = details.map(Facts.init) ?? Facts(mediaType: nil, title: nil)
        if let context, context.kind == "season" || context.kind == "show" {
            facts.mediaType = context.kind
            facts.title = context.title.map { String($0.prefix(300)) } ?? facts.title
            if context.kind == "season" {
                facts.seriesTitle = context.showTitle.map { String($0.prefix(300)) } ?? facts.seriesTitle
                facts.season = context.season ?? facts.season
            }
        }
        if let account = try await account(principal, status) {
            try await store(serverID: status.id, kind: status.kind, itemID: itemID, account: account, rating: rating, ratedAt: now, origin: "stark", facts: facts)
        }
        if let rating {
            let shown = Self.displayTitle(facts) ?? "a title"
            var alert = StarkAlert(
                kind: .itemRated, serverID: status.id, serverName: status.name,
                title: principal.name.isEmpty ? "Rated \(shown)" : "\(principal.name) rated \(shown)",
                body: "\(Self.starsText(rating)) on \(status.name).", severity: .info
            )
            alert.media = shown
            alert.account = principal.name.isEmpty ? nil : principal.name
            alert.personID = principal.personID
            if let poster = details?.posterPath, let image = Self.plexImage(poster) { alert.posterImage = image }
            await alerts.raise(alert, now: now)
        }
        return RatingResponse(serverID: status.id, itemID: itemID, rating: rating)
    }

    /// Media details just read the title from the server: keep your rating in step with it.
    func noteFromServer(_ status: ServerStatus, details: MediaDetails, now: Date = Date()) async {
        guard let account = try? await ownerAccount(status) else { return }
        let current = try? await database.query(
            "SELECT rating FROM ratings WHERE server_id = ? AND item_id = ? AND account_id = ?", [.text(status.id), .text(details.id), .integer(account)]
        ).first?.column("rating")?.integer
        guard current != details.userRating else { return }
        try? await store(serverID: status.id, kind: status.kind, itemID: details.id, account: account, rating: details.userRating,
                         ratedAt: now, origin: "server", facts: Facts(details))
    }

    /// The season and show above an episode, asked of the server once per episode while Stark runs.
    func parents(_ status: ServerStatus, itemID: String) async throws -> [RatingParent] {
        let key = "\(status.id)|\(itemID)"
        if let known = parentsCache[key] { return known }
        guard let connection = status.activeConnection else { throw ServerClientError.unreachable("offline") }
        let found = try await servers.ratingParents(serverID: status.id, itemID: itemID, connection: connection)
        if parentsCache.count > 5000 { parentsCache.removeAll() }
        parentsCache[key] = found
        return found
    }

    /// Media details just listed an episode's season and show: remember them.
    func noteParents(serverID: String, itemID: String, parents: [RatingParent]?) {
        guard let parents else { return }
        if parentsCache.count > 5000 { parentsCache.removeAll() }
        parentsCache["\(serverID)|\(itemID)"] = parents.map { var parent = $0; parent.userRating = nil; return parent }
    }

    // MARK: Plex webhooks

    /// Records a rating Plex reported by webhook. Returns true when the rating was set in Stark a
    /// moment ago, so Plex's own "Rated" alert would only repeat Stark's.
    func plexWebhook(serverID: String, payload: PlexWebhookPayload, now: Date = Date()) async -> Bool {
        guard let item = payload.metadata?.ratingKey, let status = await statusBoard.statuses[serverID] else { return false }
        let echo = setInStark["\(serverID)|\(item)"].map { now.timeIntervalSince($0) < Self.echoWindow } ?? false
        setInStark = setInStark.filter { now.timeIntervalSince($0.value) < Self.echoWindow }
        // Stark already kept the rating it set; Plex's echo can carry the title's earlier rating.
        guard !echo else { return true }
        // A webhook without a rating says nothing about it; 0 or -1 means it was cleared.
        guard let reported = payload.rating ?? payload.metadata?.userRating else { return false }
        do {
            // Account is whoever rated (the owner is 1). Plex's `owner` flag only says the webhook is the
            // server owner's, which it is for everyone's events, so it says nothing about who rated.
            guard let external = payload.account?.id.map(String.init) else { return echo }
            let account = try await watch.accountID(serverID: serverID, externalID: external, name: external == "1" ? nil : payload.account?.title)
            let meta = payload.metadata
            let isEpisode = meta?.type == "episode", isSeason = meta?.type == "season"
            let facts = Facts(
                mediaType: meta?.type == "show" ? "show" : meta?.type, title: meta?.title,
                seriesTitle: isEpisode ? meta?.grandparentTitle : isSeason ? meta?.parentTitle : nil,
                season: isEpisode ? meta?.parentIndex : isSeason ? meta?.index : nil,
                episode: isEpisode ? meta?.index : nil, year: meta?.year,
                poster: meta?.posterImage.flatMap { ServerManager.posterPath(serverID: serverID, imagePath: $0) }
            )
            try await store(serverID: serverID, kind: status.kind, itemID: item, account: account, rating: PlexRatings.stars(reported),
                            ratedAt: now, origin: "webhook", facts: facts)
        } catch {
            logger.info("Couldn't keep a Plex rating from \(status.name): \(error)")
        }
        return echo
    }

    // MARK: Daily read of your ratings

    func tick(now: Date = Date()) async {
        for status in await statusBoard.snapshot where status.activeConnection != nil && (status.health == .online || status.health == .degraded) {
            guard status.kind == .plex || status.kind == .silo else { continue }
            let last = try? await setting("ratings.\(status.id).synced").flatMap(Double.init)
            let due = lastSync[status.id].map { now.timeIntervalSince($0) >= Self.syncInterval }
                ?? last.map { now.timeIntervalSince1970 - $0 >= Self.syncInterval } ?? true
            guard due, !syncing.contains(status.id), let connection = status.activeConnection else { continue }
            syncing.insert(status.id)
            lastSync[status.id] = now
            do {
                switch try await servers.client(serverID: status.id, connection: connection) {
                case .plex(let plex): try await syncPlex(status, plex, now: now)
                case .silo(let silo): try await syncSilo(status, silo, now: now)
                }
                try await setSetting("ratings.\(status.id).synced", String(now.timeIntervalSince1970))
            } catch {
                logger.info("Ratings on \(status.name) not read: \(error)")
            }
            syncing.remove(status.id)
        }
    }

    func syncPlex(_ status: ServerStatus, _ plex: PlexMediaServerClient, now: Date) async throws {
        guard let account = try await ownerAccount(status) else { return }
        let rated = try await plex.ratedItems()
        for item in rated {
            let facts = Facts(
                mediaType: item.type, title: item.title, seriesTitle: item.showTitle, season: item.season, episode: item.episode, year: item.year,
                poster: item.poster.flatMap { ServerManager.posterPath(serverID: status.id, imagePath: $0) }
            )
            try await store(serverID: status.id, kind: .plex, itemID: item.ratingKey, account: account, rating: item.rating,
                            ratedAt: item.ratedAt ?? now, origin: "server", facts: facts)
        }
        try await forgetUnrated(serverID: status.id, account: account, keep: Set(rated.map(\.ratingKey)))
        await syncPlexPeople(status)
    }

    /// Everyone else on a Plex server whose Plex sign-in Stark holds, or can get without a PIN
    /// through the owner's Plex Home: their own ratings, read once a day like the owner's, so a
    /// rating whose webhook never arrived still shows. Friends who never signed in to Stark are
    /// skipped; their ratings arrive only by webhook.
    func syncPlexPeople(_ status: ServerStatus) async {
        guard let userClients else { return }
        let rows = (try? await database.query(
            "SELECT id, person_id FROM watch_accounts WHERE server_id = ? AND person_id IS NOT NULL AND external_id != '1' ORDER BY id", [.text(status.id)]
        )) ?? []
        for row in rows {
            guard let account = row.column("id")?.integer, let person = row.column("person_id")?.integer else { continue }
            do {
                guard case .plex(let plex) = try await userClients.client(personID: person, status: status) else { continue }
                let rated = try await plex.ratedItems()
                for item in rated {
                    let facts = Facts(
                        mediaType: item.type, title: item.title, seriesTitle: item.showTitle, season: item.season, episode: item.episode, year: item.year,
                        poster: item.poster.flatMap { ServerManager.posterPath(serverID: status.id, imagePath: $0) }
                    )
                    try await store(serverID: status.id, kind: .plex, itemID: item.ratingKey, account: account, rating: item.rating,
                                    ratedAt: item.ratedAt ?? Date(), origin: "server", facts: facts)
                }
                try await forgetUnrated(serverID: status.id, account: account, keep: Set(rated.map(\.ratingKey)))
            } catch {
                // No Plex sign-in for this person (a friend, or a Home profile with a PIN): webhooks only.
                continue
            }
        }
    }

    func syncSilo(_ status: ServerStatus, _ silo: SiloClient, now: Date) async throws {
        guard let account = try await ownerAccount(status) else { return }
        let rated = try await silo.ratings()
        let known = Set(try await database.query(
            "SELECT item_id FROM ratings WHERE server_id = ? AND title IS NOT NULL", [.text(status.id)]
        ).compactMap { $0.column("item_id")?.string })
        var lookups = 0
        for entry in rated {
            var facts = Facts(mediaType: nil, title: nil)
            // Titles Stark hasn't seen yet are looked up, at most 100 a day.
            if !known.contains(entry.itemID), lookups < 100 {
                lookups += 1
                if let title = try? await silo.ratedTitle(contentID: entry.itemID) {
                    facts = Facts(mediaType: title.type, title: title.title, seriesTitle: title.showTitle, season: title.season,
                                  episode: title.episode, year: title.year)
                }
            }
            facts.poster = WatchStats.poster(serverID: status.id, kind: ServerKind.silo.rawValue, image: nil, item: entry.itemID)
            try await store(serverID: status.id, kind: .silo, itemID: entry.itemID, account: account, rating: entry.rating,
                            ratedAt: entry.ratedAt ?? now, origin: "server", facts: facts)
        }
        try await forgetUnrated(serverID: status.id, account: account, keep: Set(rated.map(\.itemID)))
    }

    /// Your ratings the server no longer has were cleared elsewhere.
    private func forgetUnrated(serverID: String, account: Int, keep: Set<String>) async throws {
        let rows = try await database.query("SELECT id, item_id FROM ratings WHERE server_id = ? AND account_id = ?", [.text(serverID), .integer(account)])
        for row in rows {
            guard let id = row.column("id")?.integer, let item = row.column("item_id")?.string, !keep.contains(item) else { continue }
            try await database.query("DELETE FROM ratings WHERE id = ?", [.integer(id)])
        }
    }

    // MARK: Storage

    func store(serverID: String, kind: ServerKind, itemID: String, account: Int, rating: Int?, ratedAt: Date, origin: String, facts: Facts) async throws {
        guard let rating, (1...10).contains(rating) else {
            try await database.query(
                "DELETE FROM ratings WHERE server_id = ? AND item_id = ? AND account_id = ?", [.text(serverID), .text(itemID), .integer(account)]
            )
            return
        }
        func text(_ value: String?, _ limit: Int = 300) -> SQLiteData { value.map { .text(String($0.prefix(limit))) } ?? .null }
        func int(_ value: Int?) -> SQLiteData { value.map { .integer($0) } ?? .null }
        try await database.query(
            """
            INSERT INTO ratings (server_id, server_kind, item_id, account_id, rating, rated_at, origin, media_type, title, series_title,
                season, episode, year, poster_image)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (server_id, item_id, account_id) DO UPDATE SET
                rated_at = CASE WHEN ratings.rating = excluded.rating THEN ratings.rated_at ELSE excluded.rated_at END,
                rating = excluded.rating, origin = excluded.origin,
                media_type = COALESCE(excluded.media_type, ratings.media_type), title = COALESCE(excluded.title, ratings.title),
                series_title = COALESCE(excluded.series_title, ratings.series_title), season = COALESCE(excluded.season, ratings.season),
                episode = COALESCE(excluded.episode, ratings.episode), year = COALESCE(excluded.year, ratings.year),
                poster_image = COALESCE(excluded.poster_image, ratings.poster_image)
            """,
            [
                .text(serverID), .text(kind.rawValue), .text(itemID), .integer(account), .integer(rating), .float(ratedAt.timeIntervalSince1970),
                .text(origin), text(facts.mediaType, 20), text(facts.title), text(facts.seriesTitle), int(facts.season), int(facts.episode),
                int(facts.year), text(facts.poster, 500),
            ]
        )
    }

    // MARK: Insights

    static func clause(_ filter: StatsFilter) -> (sql: String, binds: [SQLiteData]) {
        var parts: [String] = ["r.copy = 1"]
        var binds: [SQLiteData] = []
        if let since = filter.since {
            parts.append("r.rated_at >= ?")
            binds.append(.float(since.timeIntervalSince1970))
        }
        switch filter.servers {
        case .all: break
        case .kind(let kind):
            parts.append("r.server_kind = ?")
            binds.append(.text(kind.rawValue))
        case .server(let id):
            parts.append("r.server_id = ?")
            binds.append(.text(id))
        }
        switch filter.media {
        case .all: break
        case .movie: parts.append("r.media_type = 'movie'")
        case .tv: parts.append("COALESCE(r.media_type, '') != 'movie'")
        }
        switch filter.who {
        case .everyone: break
        case .me: parts.append("a.person_id IN \(StatsFilter.ownerPeople)")
        case .others: parts.append("a.person_id NOT IN \(StatsFilter.ownerPeople)")
        }
        if let reach = filter.reach { parts.append(StatsFilter.reachSQL("r.server_id", reach, &binds)) }
        // "Others" for someone who isn't an admin: everyone but themselves.
        if let excluded = filter.excludePerson {
            parts.append("COALESCE(a.person_id, -1) != ?")
            binds.append(.integer(excluded))
        }
        if case .person(let id) = filter.scope {
            parts.append("a.person_id = ?")
            binds.append(.integer(id))
        }
        return (parts.joined(separator: " AND "), binds)
    }

    /// One row per title per person per server: a Plex title kept in two libraries (1080p and 4K)
    /// is two items with the same rating, so copies with the same title, year and episode count
    /// once, at the newest. Ratings on different servers stay apart.
    static let from = """
        FROM (SELECT *, ROW_NUMBER() OVER (
                PARTITION BY server_id, account_id, COALESCE(media_type, ''), LOWER(COALESCE(series_title, '')),
                    CASE WHEN title IS NULL THEN item_id ELSE LOWER(title) END, COALESCE(season, -1), COALESCE(episode, -1), COALESCE(year, -1)
                ORDER BY rated_at DESC, id DESC) AS copy FROM ratings) r
        JOIN watch_accounts a ON a.id = r.account_id LEFT JOIN watch_people w ON w.id = a.person_id
        """

    func summary(_ filter: StatsFilter) async throws -> RatingsSummary {
        let (clause, binds) = Self.clause(filter)
        var buckets = Array(repeating: StatsSplit(), count: 10)
        for row in try await database.query(
            "SELECT r.rating, CASE WHEN r.media_type = 'movie' THEN 1 ELSE 0 END AS movie, COUNT(*) AS n \(Self.from) WHERE \(clause) GROUP BY r.rating, movie", binds
        ) {
            guard let rating = row.column("rating")?.integer, (1...10).contains(rating) else { continue }
            buckets[rating - 1].add(movie: row.column("movie")?.integer == 1, plays: row.column("n")?.integer ?? 0, seconds: 0)
        }
        let totals = try await database.query(
            "SELECT COUNT(*) AS n, AVG(r.rating) AS average, COUNT(DISTINCT a.person_id) AS people \(Self.from) WHERE \(clause)", binds
        ).first
        let total = totals?.column("n")?.integer ?? 0
        let others = try await database.query("SELECT COUNT(*) AS n FROM servers WHERE kind = 'plex'").first?.column("n")?.integer ?? 0
        return RatingsSummary(
            buckets: buckets, total: total, average: total > 0 ? totals?.column("average")?.double : nil,
            people: totals?.column("people")?.integer ?? 0, othersAvailable: others > 0
        )
    }

    /// How the rated titles list is sorted: by rating, title, year released or date rated.
    enum TitleSort: String { case rating, title, year, rated }

    /// The ORDER BY for a sort. Ties go to the rating (highest first), then the title A to Z.
    static func order(_ sort: TitleSort, descending: Bool) -> String {
        let direction = descending ? "DESC" : "ASC"
        let title = "LOWER(CASE WHEN r.media_type IN ('episode', 'season') THEN COALESCE(r.series_title, r.title) ELSE r.title END)"
        switch sort {
        case .rating: return "r.rating \(direction), r.year IS NULL, r.year DESC, \(title) ASC"
        case .title: return "\(title) \(direction), r.rating DESC"
        case .year: return "r.year IS NULL, r.year \(direction), r.rating DESC, \(title) ASC"
        case .rated: return "r.rated_at \(direction), r.rating DESC, \(title) ASC"
        }
    }

    /// The titles rated `rating` (or every rating), in the order asked (best rated first by default).
    func titles(_ filter: StatsFilter, rating: Int?, sort: TitleSort = .rating, descending: Bool = true, limit: Int = 300) async throws -> RatedTitles {
        var (clause, binds) = Self.clause(filter)
        if let rating {
            clause += " AND r.rating = ?"
            binds.append(.integer(rating))
        }
        let rows = try await database.query(
            """
            SELECT r.*, COALESCE(NULLIF(w.alias, ''), w.name, a.name) AS person, a.person_id \(Self.from) WHERE \(clause)
            ORDER BY \(Self.order(sort, descending: descending)) LIMIT \(limit)
            """, binds
        )
        let titles: [RatedTitle] = rows.compactMap { row in
            guard let server = row.column("server_id")?.string, let item = row.column("item_id")?.string,
                  let value = row.column("rating")?.integer else { return nil }
            let type = row.column("media_type")?.string
            let series = row.column("series_title")?.string
            let title = row.column("title")?.string
            let code = row.column("season")?.integer.flatMap { season in row.column("episode")?.integer.map { "S\(season) E\($0)" } }
            let isEpisode = type == "episode", isSeason = type == "season"
            let seasonName = row.column("season")?.integer.map { "Season \($0)" } ?? title
            let subtitle: String? = isEpisode
                ? [code, series == nil ? nil : title].compactMap { $0 }.joined(separator: " · ")
                : isSeason ? seasonName
                : type == "show" ? "Show" : row.column("year")?.integer.map(String.init)
            return RatedTitle(
                serverID: server, itemID: item, mediaType: type, title: (isEpisode || isSeason ? series ?? title : title) ?? "Title not read yet",
                subtitle: subtitle?.isEmpty == true ? nil : subtitle, poster: row.column("poster_image")?.string, rating: value,
                ratedAt: (row.column("rated_at")?.double ?? 0) * 1000, user: row.column("person")?.string ?? "Unknown",
                personID: row.column("person_id")?.integer
            )
        }
        return RatedTitles(rating: rating, titles: titles)
    }

    // MARK: Text

    static func displayTitle(_ facts: Facts) -> String? {
        if facts.mediaType == "season", let show = facts.seriesTitle {
            return [show, facts.season.map { "Season \($0)" } ?? facts.title].compactMap { $0 }.joined(separator: " · ")
        }
        if facts.mediaType == "episode", let show = facts.seriesTitle {
            let code = facts.season.flatMap { season in facts.episode.map { "S\(season)E\($0)" } }
            return [show, code, facts.title].compactMap { $0 }.joined(separator: " · ")
        }
        guard let title = facts.title else { return nil }
        return facts.year.map { "\(title) (\($0))" } ?? title
    }

    /// "★★★½" for 7 (3.5 stars); "0 stars" for no rating.
    static func starsText(_ rating: Int) -> String {
        guard rating > 0 else { return "0 stars" }
        let full = rating / 2, half = rating % 2 == 1
        return String(repeating: "★", count: full) + (half ? "½" : "")
    }

    /// The Plex image path inside one of Stark's poster links, for an alert attachment.
    static func plexImage(_ posterPath: String) -> String? {
        guard let components = URLComponents(string: posterPath) else { return nil }
        return components.queryItems?.first { $0.name == "p" }?.value
    }

    private func setting(_ key: String) async throws -> String? {
        try await database.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.column("value")?.string
    }

    private func setSetting(_ key: String, _ value: String) async throws {
        try await database.query(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [.text(key), .text(value)]
        )
    }
}

/// Reads your ratings from each server once a day.
struct RatingsService: Service {
    let center: RatingsCenter

    func run() async throws {
        try? await Task.sleep(for: .seconds(120))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await center.tick()
            try await Task.sleep(for: .seconds(900))
        }
    }
}

func addRatingRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let manage = ServerManagement(services: services)

    @Sendable func ids(_ context: StarkRequestContext) throws -> (String, String) {
        let id = try context.parameters.require("id")
        let item = try context.parameters.require("itemId")
        guard item.count <= 200 else { throw HTTPError(.badRequest) }
        return (id, item)
    }

    /// A non-admin sees only their own ratings.
    @Sendable func filter(_ request: Request, _ context: StarkRequestContext) -> StatsFilter {
        let query = request.uri.queryParameters
        var filter = StatsFilter(
            period: query.get("period"), server: query.get("server"),
            offsetMinutes: query.get("tz").flatMap { Int($0) }, who: query.get("who"), media: query.get("media")
        )
        if let person = query.get("person").flatMap({ Int($0) }) { filter.scope = .person(person) }
        return filter
    }

    /// Insights > Ratings shows everyone's ratings on the servers the viewer reaches; a person's
    /// page is only ever their own unless Everyone's statistics is open.
    @Sendable func wide(_ request: Request, _ context: StarkRequestContext) async -> StatsFilter {
        var filter = filter(request, context)
        guard let limit = await services.statsLimit(context) else { return filter }
        filter.reach = limit.reach
        if case .person = filter.scope, !limit.everyone { filter.scope = .person(limit.own) }
        if filter.scope == .none, limit.everyone {
            switch filter.who {
            case .me: filter.scope = .person(limit.own)
            case .others: filter.excludePerson = limit.own
            case .everyone: break
            }
        }
        filter.who = .everyone
        return filter
    }

    /// Your rating of a title, from what Stark keeps. No server is asked.
    group.get("servers/{id}/items/{itemId}/rating") { _, context -> RatingResponse in
        let (id, item) = try ids(context)
        let principal = context.principal ?? .owner("")
        return RatingResponse(serverID: id, itemID: item, rating: try await services.ratings.stored(serverID: id, itemID: item, principal: principal))
    }

    /// Sets your rating (1 to 10), or clears it with `null`.
    group.put("servers/{id}/items/{itemId}/rating") { request, context -> RatingResponse in
        let (id, item) = try ids(context)
        let body = try await request.decode(as: RatingRequest.self, context: context)
        let status = try await manage.status(id)
        do {
            let principal = context.principal ?? .owner("")
            let client = if let person = principal.personID {
                try await services.userClients.client(personID: person, status: status)
            } else {
                try await manage.client(status)
            }
            let result = try await services.ratings.set(status, client: client, itemID: item, rating: body.rating, context: body.context, by: principal)
            await services.audit.record("rating.set", detail: "\(id) \(item) \(body.rating.map(String.init) ?? "cleared")", ip: context.clientIP)
            return result
        } catch {
            services.logger.info("Rating \(item) on \(status.name) not saved: \(error)")
            throw ServerManagement.readable(error)
        }
    }

    /// An episode's season and show, so they can be rated too. Asked of the server once per episode.
    group.get("servers/{id}/items/{itemId}/parents") { _, context -> RatingParentsResponse in
        let (id, item) = try ids(context)
        let status = try await manage.status(id)
        do {
            return RatingParentsResponse(parents: try await services.ratings.parents(status, itemID: item))
        } catch {
            throw ServerManagement.readable(error)
        }
    }

    group.get("stats/ratings") { request, context -> RatingsSummary in
        try await services.ratings.summary(await wide(request, context))
    }

    group.get("stats/ratings/titles") { request, context -> RatedTitles in
        let rating = request.uri.queryParameters.get("rating").flatMap { Int($0) }.flatMap { (1...10).contains($0) ? $0 : nil }
        let sort = request.uri.queryParameters.get("sort").flatMap(RatingsCenter.TitleSort.init(rawValue:)) ?? .rating
        let descending = request.uri.queryParameters.get("order") != "asc"
        return try await services.ratings.titles(await wide(request, context), rating: rating, sort: sort, descending: descending)
    }
}
