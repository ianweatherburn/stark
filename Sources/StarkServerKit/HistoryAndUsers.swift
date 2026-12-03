import Foundation
import Hummingbird
import SQLiteNIO
import StarkCore

// History and Users pages. Both read Stark's own watch history only, never a media server.

struct HistoryPage: ResponseCodable {
    var plays: [StatsPlay]
    /// Pass back as `before` for the next page; nil at the end.
    var next: String?
}

/// One play of a title, with how it was played.
struct HistoryPlayDetail: Codable, Sendable {
    var id: Int
    var serverID: String
    var user: String
    var personID: Int?
    var startedAt: Double
    var endedAt: Double?
    var watchSeconds: Double?
    var percent: Int?
    /// The device's name, the app, and the platform.
    var device: String?
    var product: String?
    var platform: String?
    var decision: String?
    var reasons: [String]
    var sourceResolution: String?
    var outputResolution: String?
    /// "lan" or "wan".
    var location: String?
    var active: Bool
    /// Imported from Plex's own history, which keeps only when and who.
    var imported: Bool
}

/// History Details: the title and every play of it, on any server.
struct HistoryDetail: ResponseCodable {
    var play: StatsPlay
    /// Where Media details opens: the tapped play's server and item.
    var itemID: String?
    var mediaType: String?
    var plays: [HistoryPlayDetail]
}

struct UserCard: Codable, Sendable {
    var id: Int
    /// The alias when one is set, otherwise the person's name.
    var name: String
    var alias: String?
    /// The name from the server, shown next to an alias.
    var accountName: String?
    var accounts: [StatsAccount]
    var plays: Int
    var movieSeconds: Double
    var tvSeconds: Double
    var moviePlays: Int
    var tvPlays: Int
    var lastPlayed: Double?
    var isOwner: Bool
    /// Hidden from the Users page unless the person asks to see hidden people.
    var hidden: Bool
    /// A picture from Plex or Silo is known: `/api/people/{id}/avatar`.
    var hasAvatar: Bool = false
}

struct UsersSummary: ResponseCodable {
    var users: [UserCard]
    var totalPlays: Int
    var totalSeconds: Double
    /// Plays imported from Plex's history, which have no watch time.
    var untimedPlays: Int
}

struct HistoryQueries: Sendable {
    let database: Database

    static let playColumns = """
        p.id, p.server_id, p.server_kind, p.title, p.series_title, p.season, p.episode, p.media_type, p.year, COALESCE(NULLIF(w.alias, ''), w.name) AS person,
        p.user_name, p.player, p.product, p.platform, p.started_at, p.position_seconds, p.duration_seconds, p.completed, p.decision,
        p.poster_image, p.item_id, p.status, a.person_id
        """
    static let joins = "FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id LEFT JOIN watch_people w ON w.id = a.person_id"

    /// Plays newest first. `before` is "<started_at>:<id>" from the previous page.
    func history(_ filter: StatsFilter, before: String?, search: String?, limit: Int = 50) async throws -> HistoryPage {
        var (clause, binds) = filter.playsClause
        if let before {
            let parts = before.split(separator: ":")
            guard parts.count == 2, let at = Double(parts[0]), let id = Int(parts[1]) else { throw HTTPError(.badRequest) }
            clause += " AND (p.started_at < ? OR (p.started_at = ? AND p.id < ?))"
            binds += [.float(at), .float(at), .integer(id)]
        }
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            let like = "%" + search.prefix(100).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_") + "%"
            clause += " AND (p.title LIKE ? ESCAPE '\\' OR p.series_title LIKE ? ESCAPE '\\' OR COALESCE(COALESCE(NULLIF(w.alias, ''), w.name), p.user_name) LIKE ? ESCAPE '\\')"
            binds += [.text(like), .text(like), .text(like)]
        }
        let rows = try await database.query(
            "SELECT \(Self.playColumns) \(Self.joins) WHERE \(clause) ORDER BY p.started_at DESC, p.id DESC LIMIT \(limit + 1)", binds
        )
        let plays = rows.prefix(limit).compactMap(WatchStats.play)
        let next = rows.count > limit ? plays.last.map { "\($0.startedAt / 1000):\($0.id)" } : nil
        return HistoryPage(plays: plays, next: next)
    }

    /// The newest play of an item on a server.
    /// The newest play of a title; with a person, only theirs.
    func latestPlay(serverID: String, itemID: String, personID: Int? = nil) async throws -> Int? {
        let mine = personID == nil ? "" : " AND account_id IN (SELECT id FROM watch_accounts WHERE person_id = ?)"
        return try await database.query(
            "SELECT id FROM plays WHERE server_id = ? AND item_id = ?\(mine) ORDER BY started_at DESC, id DESC LIMIT 1",
            [.text(serverID), .text(itemID)] + (personID.map { [.integer($0)] } ?? [])
        ).first?.column("id")?.integer
    }

    /// The tapped play's title and every play of it. Movies match by title and year and episodes by
    /// show, season and episode, so the same title on Plex and Silo shows together.
    /// With a person, only their plays: the tapped one must be theirs, and the list holds only theirs.
    func detail(playID: Int, personID: Int? = nil) async throws -> HistoryDetail {
        guard let row = try await database.query("SELECT \(Self.playColumns) \(Self.joins) WHERE p.id = ?", [.integer(playID)]).first,
              let play = WatchStats.play(row) else { throw HTTPError(.notFound) }
        if let personID, row.column("person_id")?.integer != personID { throw HTTPError(.notFound) }
        let type = row.column("media_type")?.string
        let item = row.column("item_id")?.string
        let match: (String, [SQLiteData])
        if type == "movie", let title = row.column("title")?.string {
            match = ("p.media_type = 'movie' AND LOWER(p.title) = LOWER(?) AND COALESCE(p.year, -1) = ?", [.text(title), .integer(row.column("year")?.integer ?? -1)])
        } else if type == "episode", let series = row.column("series_title")?.string, let season = row.column("season")?.integer,
                  let episode = row.column("episode")?.integer {
            match = ("p.media_type = 'episode' AND LOWER(p.series_title) = LOWER(?) AND p.season = ? AND p.episode = ?",
                     [.text(series), .integer(season), .integer(episode)])
        } else if let item {
            match = ("p.server_id = ? AND p.item_id = ?", [.text(play.serverID), .text(item)])
        } else {
            match = ("p.id = ?", [.integer(playID)])
        }
        var match2 = match
        if let personID {
            match2.0 = "(\(match.0)) AND a.person_id = ?"
            match2.1.append(.integer(personID))
        }
        let plays = try await database.query(
            """
            SELECT p.id, p.server_id, p.started_at, p.ended_at, p.updated_at, p.watched_seconds, p.position_seconds, p.duration_seconds,
                p.completed, p.player, p.product, p.platform, p.decision, p.transcode_reasons, p.source_resolution, p.output_resolution,
                p.location, p.status, p.origin, a.person_id, COALESCE(COALESCE(NULLIF(w.alias, ''), w.name), p.user_name) AS user
            \(Self.joins) WHERE \(match2.0) ORDER BY p.started_at DESC LIMIT 500
            """, match2.1
        ).compactMap(Self.playDetail)
        return HistoryDetail(play: play, itemID: item, mediaType: type, plays: plays)
    }

    static func playDetail(_ row: SQLiteRow) -> HistoryPlayDetail? {
        guard let id = row.column("id")?.integer, let server = row.column("server_id")?.string, let started = row.column("started_at")?.double else { return nil }
        var percent: Int?
        if let position = row.column("position_seconds")?.double, let duration = row.column("duration_seconds")?.double, duration > 0 {
            percent = Int((min(1, position / duration) * 100).rounded())
        } else if row.column("completed")?.integer == 1 {
            percent = 100
        }
        let active = row.column("status")?.string == "active"
        let imported = row.column("origin")?.string == "import"
        let decision = row.column("decision")?.string
        return HistoryPlayDetail(
            id: id, serverID: server, user: row.column("user")?.string ?? "Unknown user", personID: row.column("person_id")?.integer,
            startedAt: started * 1000, endedAt: active || imported ? nil : (row.column("ended_at")?.double ?? row.column("updated_at")?.double).map { $0 * 1000 },
            watchSeconds: row.column("watched_seconds")?.double, percent: percent,
            device: row.column("player")?.string, product: row.column("product")?.string, platform: row.column("platform")?.string,
            decision: decision == "unknown" ? nil : decision,
            reasons: (row.column("transcode_reasons")?.string ?? "").split(separator: "\n").map(String.init),
            sourceResolution: row.column("source_resolution")?.string, outputResolution: row.column("output_resolution")?.string,
            location: row.column("location")?.string, active: active, imported: imported
        )
    }

    /// Every person with an account on a server, with their Movies and TV watch time in the period.
    func users(_ filter: StatsFilter) async throws -> UsersSummary {
        var accounts: [Int: [StatsAccount]] = [:]
        var names: [Int: String] = [:]
        var aliases: [Int: String] = [:]
        var realNames: [Int: String] = [:]
        var hidden: Set<Int> = []
        let serverClause: String
        var serverBinds: [SQLiteData] = []
        switch filter.servers {
        case .all: serverClause = "1 = 1"
        case .kind(let kind):
            serverClause = "a.server_id IN (SELECT id FROM servers WHERE kind = ?)"
            serverBinds = [.text(kind.rawValue)]
        case .server(let id):
            serverClause = "a.server_id = ?"
            serverBinds = [.text(id)]
        }
        // Accounts on servers Stark still has; a removed server's people stay in its history.
        for row in try await database.query(
            """
            SELECT a.id, a.server_id, a.name, a.person_id, COALESCE(NULLIF(w.alias, ''), w.name) AS person, w.alias AS alias, w.name AS realname, w.hidden AS hidden
            FROM watch_accounts a JOIN watch_people w ON w.id = a.person_id
            WHERE a.server_id IN (SELECT id FROM servers) AND a.external_id != 'unknown' AND \(serverClause) ORDER BY a.id
            """, serverBinds
        ) {
            guard let id = row.column("id")?.integer, let person = row.column("person_id")?.integer, let server = row.column("server_id")?.string else { continue }
            accounts[person, default: []].append(StatsAccount(id: id, serverID: server, name: row.column("name")?.string))
            names[person] = row.column("person")?.string
            if let alias = row.column("alias")?.string, !alias.isEmpty { aliases[person] = alias }
            realNames[person] = row.column("realname")?.string
            if row.column("hidden")?.integer == 1 { hidden.insert(person) }
        }
        let owners = Set(try await database.query("SELECT DISTINCT person_id FROM \(StatsFilter.ownerPeople)", []).compactMap { $0.column("person_id")?.integer })
        let pictures = Set(try await database.query(
            "SELECT DISTINCT person_id FROM watch_accounts WHERE avatar_url IS NOT NULL AND avatar_url != ''"
        ).compactMap { $0.column("person_id")?.integer })

        let (clause, binds) = filter.playsClause
        struct Totals { var plays = 0, moviePlays = 0, tvPlays = 0; var movie = 0.0, tv = 0.0; var last: Double? }
        var totals: [Int: Totals] = [:]
        for row in try await database.query(
            """
            SELECT a.person_id AS person, p.media_type AS type, COUNT(*) AS plays, COALESCE(SUM(\(StatsFilter.watched)), 0) AS watch, MAX(p.started_at) AS last
            FROM plays p JOIN watch_accounts a ON a.id = p.account_id WHERE \(clause) AND p.media_type IN ('movie', 'episode')
            GROUP BY a.person_id, p.media_type
            """, binds
        ) {
            guard let person = row.column("person")?.integer else { continue }
            var entry = totals[person] ?? Totals()
            let plays = row.column("plays")?.integer ?? 0
            let watch = row.column("watch")?.double ?? 0
            entry.plays += plays
            if row.column("type")?.string == "movie" {
                entry.moviePlays += plays
                entry.movie += watch
            } else {
                entry.tvPlays += plays
                entry.tv += watch
            }
            if let last = row.column("last")?.double { entry.last = max(entry.last ?? 0, last) }
            totals[person] = entry
        }
        let untimed = try await database.query(
            "SELECT COUNT(*) AS n FROM plays p WHERE \(clause) AND p.media_type IN ('movie', 'episode') AND \(StatsFilter.watched) IS NULL", binds
        ).first?.column("n")?.integer ?? 0

        let cards = accounts.keys.map { id -> UserCard in
            let entry = totals[id] ?? Totals()
            return UserCard(
                id: id, name: names[id] ?? "Unknown user", alias: aliases[id], accountName: realNames[id], accounts: accounts[id] ?? [], plays: entry.plays, movieSeconds: entry.movie,
                tvSeconds: entry.tv, moviePlays: entry.moviePlays, tvPlays: entry.tvPlays, lastPlayed: entry.last.map { $0 * 1000 },
                isOwner: owners.contains(id), hidden: hidden.contains(id), hasAvatar: pictures.contains(id)
            )
        }.sorted { ($0.movieSeconds + $0.tvSeconds, $0.plays, $1.name.lowercased()) > ($1.movieSeconds + $1.tvSeconds, $1.plays, $0.name.lowercased()) }
        return UsersSummary(
            users: cards, totalPlays: cards.reduce(0) { $0 + $1.plays },
            totalSeconds: cards.reduce(0) { $0 + $1.movieSeconds + $1.tvSeconds }, untimedPlays: untimed
        )
    }
}

func addHistoryRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let queries = HistoryQueries(database: services.database)

    /// History: every play, newest first, for everyone, the owner (Me) or everyone else, in a
    /// period (default all time) and for Movies, TV or both. A non-admin sees only their own.
    group.get("history") { request, context -> HistoryPage in
        let query = request.uri.queryParameters
        var filter = StatsFilter(period: query.get("period") ?? "all", server: query.get("server"), offsetMinutes: nil, media: query.get("media"))
        filter.who = query.get("who").flatMap(StatsFilter.Who.init(rawValue:)) ?? .everyone
        if let person = query.get("person").flatMap({ Int($0) }) { filter.scope = .person(person) }
        if let own = services.ownPerson(context) {
            if let reach = await services.everyoneHistoryReach(context) {
                // Everyone's history, on their servers; Me and Others are about them, not the owner.
                filter.reach = reach
                switch filter.who {
                case .me: filter.scope = .person(own)
                case .others: filter.excludePerson = own
                case .everyone: break
                }
                filter.who = .everyone
            } else {
                filter.scope = .person(own)
                filter.who = .everyone
            }
        }
        let limit = query.get("limit").flatMap { Int($0) }.map { max(1, min(100, $0)) } ?? 50
        return try await queries.history(filter, before: query.get("before").map { String($0.prefix(60)) }, search: query.get("q"), limit: limit)
    }

    /// History Details for a title on a server, from its latest recorded play: for "Item history"
    /// on a Now Playing card. 404 when Stark has no play of it yet.
    group.get("history/item") { request, context -> HistoryDetail in
        let query = request.uri.queryParameters
        let server = try ServerManagement.validID(query.get("server"))
        let item = try ServerManagement.validID(query.get("item"), extra: "-_.:")
        let reach = await services.everyoneHistoryReach(context)
        let own = reach == nil ? services.ownPerson(context) : nil
        if let reach, !reach.contains(server) { throw HTTPError(.notFound) }
        guard let id = try await queries.latestPlay(serverID: server, itemID: item, personID: own) else {
            throw HTTPError(.notFound, message: "Stark hasn't recorded a play of this yet.")
        }
        var detail = try await queries.detail(playID: id, personID: own)
        if let reach { detail.plays = detail.plays.filter { reach.contains($0.serverID) } }
        return detail
    }

    group.get("history/{id}") { _, context -> HistoryDetail in
        guard let id = context.parameters.get("id").flatMap({ Int($0) }) else { throw HTTPError(.badRequest) }
        if let reach = await services.everyoneHistoryReach(context) {
            var detail = try await queries.detail(playID: id, personID: nil)
            guard reach.contains(detail.play.serverID) else { throw HTTPError(.notFound) }
            detail.plays = detail.plays.filter { reach.contains($0.serverID) }
            return detail
        }
        return try await queries.detail(playID: id, personID: services.ownPerson(context))
    }

    /// Users: everyone on the servers, with Movies and TV watch time in the period. A non-admin
    /// sees only themselves.
    group.get("users") { request, context -> UsersSummary in
        let query = request.uri.queryParameters
        var filter = StatsFilter(period: query.get("period") ?? "month", server: query.get("server"), offsetMinutes: nil)
        let limit = await services.statsLimit(context)
        filter.reach = limit?.reach
        var summary = try await queries.users(filter)
        if let limit {
            if limit.everyone {
                // Everyone on their servers, with only the accounts on those servers.
                summary.users = summary.users.compactMap { user in
                    var user = user
                    user.accounts = user.accounts.filter { limit.reach.contains($0.serverID) }
                    return user.accounts.isEmpty ? nil : user
                }
            } else {
                summary.users = summary.users.filter { $0.id == limit.own }
            }
            summary.totalPlays = summary.users.reduce(0) { $0 + $1.plays }
            summary.totalSeconds = summary.users.reduce(0) { $0 + $1.movieSeconds + $1.tvSeconds }
            if !limit.everyone { summary.untimedPlays = 0 }
        }
        return summary
    }
}
