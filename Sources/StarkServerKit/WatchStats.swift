import Foundation
import Hummingbird
import SQLiteNIO
import StarkCore

/// Which plays the statistics cover.
struct StatsFilter: Sendable {
    enum Period: String, Sendable { case day, week, month, quarter, year, all }
    /// Whose plays: everyone's, only the owner's (the people behind each server's owner account), or everyone else's.
    enum Who: String, Sendable { case everyone, me, others }
    /// Movies, TV (episodes and anything else that isn't a movie), or both.
    enum Media: String, Sendable { case all, movie, tv }
    /// How the charts over time are cut: hours for a day, days up to 90 days, months beyond.
    enum Granularity: String, Sendable { case hour, day, month }
    enum Servers: Sendable, Equatable {
        case all
        case kind(ServerKind)
        case server(String)
    }

    /// One person or one title, for their own statistics page.
    enum Scope: Sendable, Equatable {
        case none
        case person(Int)
        case movie(title: String, year: Int?)
        case show(String)
    }

    var period: Period
    var servers: Servers
    var scope: Scope = .none
    /// The servers someone who isn't an admin reaches, for figures across everyone on them
    /// (Playback, Ratings); nil for every server.
    var reach: Set<String>?
    /// Leaves one person out: "Others" for someone who isn't an admin.
    var excludePerson: Int?
    var who: Who = .everyone
    var media: Media = .all
    /// The browser's offset from UTC in seconds, so days and hours are the viewer's own.
    var offset: Int
    var now: Date = Date()

    init(period: String?, server: String?, offsetMinutes: Int?, who: String? = nil, media: String? = nil, now: Date = Date()) {
        self.period = period.flatMap(Period.init(rawValue:)) ?? .week
        self.who = who.flatMap(Who.init(rawValue:)) ?? .everyone
        self.media = media.flatMap(Media.init(rawValue:)) ?? .all
        switch server {
        case nil, "", "all": servers = .all
        case "plex": servers = .kind(.plex)
        case "silo": servers = .kind(.silo)
        case let id?: servers = .server(String(id.prefix(100)))
        }
        // Offsets run from UTC-12 to UTC+14.
        offset = max(-14 * 3600, min(14 * 3600, (offsetMinutes ?? 0) * 60))
        self.now = now
    }

    var since: Date? {
        switch period {
        case .day: now.addingTimeInterval(-86400)
        case .week: now.addingTimeInterval(-7 * 86400)
        case .month: now.addingTimeInterval(-30 * 86400)
        case .quarter: now.addingTimeInterval(-90 * 86400)
        case .year: now.addingTimeInterval(-365 * 86400)
        case .all: nil
        }
    }

    /// SQL for the plays table aliased `p`, with its binds.
    var playsClause: (sql: String, binds: [SQLiteData]) {
        var parts: [String] = []
        var binds: [SQLiteData] = []
        if let since {
            parts.append("p.started_at >= ?")
            binds.append(.float(since.timeIntervalSince1970))
        }
        switch servers {
        case .all: break
        case .kind(let kind):
            parts.append("p.server_kind = ?")
            binds.append(.text(kind.rawValue))
        case .server(let id):
            parts.append("p.server_id = ?")
            binds.append(.text(id))
        }
        if let reach { parts.append(Self.reachSQL("p.server_id", reach, &binds)) }
        if let excludePerson {
            parts.append("(p.account_id IS NULL OR p.account_id NOT IN (SELECT id FROM watch_accounts WHERE person_id = ?))")
            binds.append(.integer(excludePerson))
        }
        switch scope {
        case .none: break
        case .person(let id):
            parts.append("p.account_id IN (SELECT id FROM watch_accounts WHERE person_id = ?)")
            binds.append(.integer(id))
        case .movie(let title, let year):
            parts.append("p.media_type = 'movie' AND LOWER(p.title) = LOWER(?) AND COALESCE(p.year, -1) = ?")
            binds.append(.text(title))
            binds.append(.integer(year ?? -1))
        case .show(let title):
            parts.append("p.media_type = 'episode' AND LOWER(p.series_title) = LOWER(?)")
            binds.append(.text(title))
        }
        switch media {
        case .all: break
        case .movie: parts.append("p.media_type = 'movie'")
        case .tv: parts.append("COALESCE(p.media_type, '') != 'movie'")
        }
        switch who {
        case .everyone: break
        case .me: parts.append("p.account_id IN (SELECT id FROM watch_accounts WHERE person_id IN \(Self.ownerPeople))")
        case .others: parts.append("(p.account_id IS NULL OR p.account_id NOT IN (SELECT id FROM watch_accounts WHERE person_id IN \(Self.ownerPeople)))")
        }
        return (parts.isEmpty ? "1 = 1" : parts.joined(separator: " AND "), binds)
    }

    /// `column IN (…)` for the reached servers; matches nothing when there are none.
    static func reachSQL(_ column: String, _ reach: Set<String>, _ binds: inout [SQLiteData]) -> String {
        guard !reach.isEmpty else { return "0 = 1" }
        binds.append(contentsOf: reach.sorted().map { .text($0) })
        return "\(column) IN (\(Array(repeating: "?", count: reach.count).joined(separator: ", ")))"
    }

    /// The people behind each server's owner account: account 1 on Plex, and the account
    /// `WatchHistory` noted as the owner on Silo.
    static let ownerPeople = """
        (SELECT o.person_id FROM watch_accounts o WHERE (o.external_id = '1' AND o.server_id IN (SELECT id FROM servers WHERE kind = 'plex'))
            OR o.external_id = (SELECT value FROM settings WHERE key = 'watch.' || o.server_id || '.owner'))
        """

    var minutesClause: (sql: String, binds: [SQLiteData]) {
        var parts: [String] = []
        var binds: [SQLiteData] = []
        if let since {
            parts.append("minute >= ?")
            binds.append(.integer(Int(since.timeIntervalSince1970 / 60)))
        }
        switch servers {
        case .all: break
        case .kind(let kind):
            parts.append("server_id IN (SELECT DISTINCT server_id FROM plays WHERE server_kind = ?)")
            binds.append(.text(kind.rawValue))
        case .server(let id):
            parts.append("server_id = ?")
            binds.append(.text(id))
        }
        if let reach { parts.append(Self.reachSQL("server_id", reach, &binds)) }
        return (parts.isEmpty ? "1 = 1" : parts.joined(separator: " AND "), binds)
    }

    var granularity: Granularity {
        switch period {
        case .day: .hour
        case .week, .month, .quarter: .day
        case .year, .all: .month
        }
    }

    /// Days for a week or month, months for a year or all time.
    var monthly: Bool { granularity == .month }

    /// Seconds watched in a play. Plex's own history records none, so a play imported from it
    /// counts as the full length of what was watched, once Stark has looked that length up.
    static let watched = "COALESCE(p.watched_seconds, CASE WHEN p.origin = 'import' THEN NULLIF(p.duration_seconds, 0) END)"
}

/// Movies and TV apart, as plays and as seconds watched.
struct StatsSplit: Codable, Sendable {
    var movies = 0
    var tv = 0
    var movieSeconds = 0.0
    var tvSeconds = 0.0

    mutating func add(movie: Bool, plays: Int, seconds: Double) {
        if movie {
            movies += plays
            movieSeconds += seconds
        } else {
            tv += plays
            tvSeconds += seconds
        }
    }
}

struct StatsTotals: Codable, Sendable {
    var plays: Int
    var watchSeconds: Double
    var users: Int
    var titles: Int
    /// Plays imported from Plex's history, which has no watch time, whose length Stark hasn't looked up yet.
    var untimedPlays: Int
    /// Plays imported from Plex's history that count as the full length of what was watched.
    var estimatedPlays: Int
}

struct StatsBucket: Codable, Sendable {
    /// Start of the hour, day or month, milliseconds.
    var start: Double
    var plays: Int
    var watchSeconds: Double
    var split: StatsSplit
    var streams: Int
    var transcodes: Int
    /// Busiest minute, and average to players on the network and outside it, bits per second.
    var peakBps: Double
    var lanBps: Double
    var wanBps: Double
}

struct StatsPeak: Codable, Sendable {
    var at: Double
    var value: Double
    var transcodes: Int?
}

/// The most streams at once in the period, overall and for each way of playing, each with when it
/// first happened (milliseconds). Worked out from each play's start and end.
struct StatsConcurrency: Codable, Sendable {
    var streams: StatsPeak?
    var transcodes: StatsPeak?
    var directStreams: StatsPeak?
    var directPlays: StatsPeak?
}

struct StatsCount: Codable, Sendable {
    var name: String
    var count: Int
    /// For direct play by device: how many of `count` played directly.
    var direct: Int?
}

struct StatsTitle: Codable, Sendable {
    /// "movie" or "show", with `title` and `year` naming the title's own page.
    var type: String
    var title: String
    var year: Int?
    var subtitle: String?
    var plays: Int
    var users: Int
    var poster: String?
    var serverID: String
}

struct StatsUser: Codable, Sendable {
    var personID: Int
    var name: String
    var plays: Int
    var watchSeconds: Double
    var split: StatsSplit
}

struct StatsPlay: Codable, Sendable {
    var id: Int
    var serverID: String
    /// "movie" or "show" when the play links to a title page; `title` and `year` name it.
    var type: String?
    var title: String
    var year: Int?
    var subtitle: String?
    var user: String
    var personID: Int?
    var player: String?
    var startedAt: Double
    var percent: Int?
    var decision: String?
    var poster: String?
    var active: Bool
    /// The title's id on its server, for the heart and Add to Collection.
    var itemID: String? = nil
}

struct StatsOverview: ResponseCodable {
    var period: String
    var monthly: Bool
    /// "hour", "day" or "month": what each bucket covers.
    var granularity: String
    var totals: StatsTotals
    var buckets: [StatsBucket]
    var peakStreams: StatsPeak?
    var peakBandwidth: StatsPeak?
    var concurrency: StatsConcurrency
    /// Monday first.
    var byWeekday: [Int]
    /// Monday first, movies and TV apart.
    var weekdays: [StatsSplit]
    var byHour: [Int]
    /// Monday first, then 24 hours.
    var heatmap: [[Int]]
    var quality: [StatsCount]
    var reasons: [StatsCount]
    var devices: [StatsCount]
    var resolutions: [StatsCount]
    var platforms: [StatsCount]
    var topMovies: [StatsTitle]
    var popularMovies: [StatsTitle]
    var topShows: [StatsTitle]
    var popularShows: [StatsTitle]
    var topUsers: [StatsUser]
    var recent: [StatsPlay]
    /// When Stark started recording each server, milliseconds.
    var recordingSince: [String: Double]
}

struct StatsAccount: Codable, Sendable {
    var id: Int
    var serverID: String
    var name: String?
}

struct StatsPerson: Codable, Sendable {
    var id: Int
    /// The alias when one is set, otherwise the person's name.
    var name: String
    var alias: String?
    /// The name from the server, shown next to an alias.
    var accountName: String?
    var accounts: [StatsAccount]
    var plays: Int
    var watchSeconds: Double
    var lastPlayed: Double?
    var platform: String?
    var topTitle: String?
}

struct StatsPeople: ResponseCodable {
    var people: [StatsPerson]
}

struct StatsLibrary: Codable, Sendable {
    var serverID: String
    var id: String?
    var name: String
    var plays: Int
    var watchSeconds: Double
    var users: Int
    var lastPlayed: Double?
    var topTitle: String?
}

struct StatsLibraries: ResponseCodable {
    var libraries: [StatsLibrary]
}

struct StatsViewer: Codable, Sendable {
    var personID: Int?
    var name: String
    var plays: Int
    var watchSeconds: Double
    var lastPlayed: Double
    /// Episodes finished for a show, or 1 when a movie was finished.
    var finished: Int
    /// The last episode played, "S1 E5".
    var lastEpisode: String?
}

/// One title's own page: the overview's charts for its plays, who watched, and its episodes.
struct StatsTitleDetail: ResponseCodable {
    var type: String
    var title: String
    var year: Int?
    var poster: String?
    var stats: StatsOverview
    var viewers: [StatsViewer]
    /// Times someone finished something they had already finished.
    var rewatches: Int
    var episodes: [StatsCount]
}

struct StatsDevice: Codable, Sendable {
    var name: String
    var platform: String?
    var serverKind: String
    var plays: Int
    var lastPlayed: Double
}

struct StatsAddress: Codable, Sendable {
    var address: String
    var location: String?
    var plays: Int
    var lastPlayed: Double
}

/// One person's own page.
struct StatsPersonDetail: ResponseCodable {
    var person: StatsPerson
    var stats: StatsOverview
    var deviceList: [StatsDevice]
    var addresses: [StatsAddress]
}

/// Watch statistics, worked out from Stark's own history. Reads no media server.
struct WatchStats: Sendable {
    let database: Database

    func overview(_ filter: StatsFilter) async throws -> StatsOverview {
        let (clause, binds) = filter.playsClause
        let off = Double(filter.offset)
        let from = "FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id WHERE \(clause)"
        let watched = StatsFilter.watched
        let isMovie = "CASE WHEN p.media_type = 'movie' THEN 1 ELSE 0 END"

        let totalsRow = try await database.query(
            """
            SELECT COUNT(*) AS plays, COALESCE(SUM(\(watched)), 0) AS watch, COUNT(DISTINCT a.person_id) AS users,
                COUNT(DISTINCT LOWER(COALESCE(p.series_title, p.title))) AS titles,
                SUM(CASE WHEN \(watched) IS NULL THEN 1 ELSE 0 END) AS untimed,
                SUM(CASE WHEN p.watched_seconds IS NULL AND \(watched) IS NOT NULL THEN 1 ELSE 0 END) AS estimated \(from)
            """, binds
        ).first
        let totals = StatsTotals(
            plays: totalsRow?.column("plays")?.integer ?? 0, watchSeconds: totalsRow?.column("watch")?.double ?? 0,
            users: totalsRow?.column("users")?.integer ?? 0, titles: totalsRow?.column("titles")?.integer ?? 0,
            untimedPlays: totalsRow?.column("untimed")?.integer ?? 0, estimatedPlays: totalsRow?.column("estimated")?.integer ?? 0
        )

        // Plays and watch time per hour, day or month, in the viewer's time, movies and TV apart.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: filter.offset) ?? .gmt
        let bucketSQL = switch filter.granularity {
        case .month: "strftime('%Y-%m', p.started_at + \(off), 'unixepoch')"
        case .day: "CAST((p.started_at + \(off)) / 86400 AS INTEGER)"
        case .hour: "CAST((p.started_at + \(off)) / 3600 AS INTEGER)"
        }
        var playsByBucket: [String: StatsSplit] = [:]
        for row in try await database.query(
            "SELECT \(bucketSQL) AS bucket, \(isMovie) AS movie, COUNT(*) AS plays, COALESCE(SUM(\(watched)), 0) AS watch \(from) GROUP BY bucket, movie", binds
        ) {
            let key = row.column("bucket")?.string ?? row.column("bucket")?.integer.map(String.init) ?? ""
            playsByBucket[key, default: StatsSplit()].add(
                movie: row.column("movie")?.integer == 1, plays: row.column("plays")?.integer ?? 0, seconds: row.column("watch")?.double ?? 0
            )
        }

        let firstPlay = try await database.query("SELECT MIN(p.started_at) AS first \(from)", binds).first?.column("first")?.double
        let start = filter.since ?? firstPlay.map { Date(timeIntervalSince1970: $0) } ?? filter.now
        var buckets: [(key: String, start: Date, end: Date)] = []
        if filter.granularity == .hour {
            var hour = Int((start.timeIntervalSince1970 + off) / 3600)
            let last = Int((filter.now.timeIntervalSince1970 + off) / 3600)
            while hour <= last {
                let begin = Date(timeIntervalSince1970: Double(hour) * 3600 - off)
                buckets.append((String(hour), begin, begin.addingTimeInterval(3600)))
                hour += 1
            }
        } else if filter.monthly {
            var month = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) ?? start
            while month <= filter.now, buckets.count < 600 {
                let next = calendar.date(byAdding: .month, value: 1, to: month) ?? filter.now
                let parts = calendar.dateComponents([.year, .month], from: month)
                buckets.append((String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0), month, next))
                month = next
            }
        } else {
            var day = Int((start.timeIntervalSince1970 + off) / 86400)
            let last = Int((filter.now.timeIntervalSince1970 + off) / 86400)
            while day <= last {
                let begin = Date(timeIntervalSince1970: Double(day) * 86400 - off)
                buckets.append((String(day), begin, begin.addingTimeInterval(86400)))
                day += 1
            }
        }

        // Streams and bandwidth per minute, summed over the servers shown.
        let (minuteClause, minuteBinds) = filter.minutesClause
        let minutes = filter.scope != .none ? [] : try await database.query(
            """
            SELECT minute, SUM(streams) AS streams, SUM(transcodes) AS transcodes, SUM(bandwidth_kbps) AS kbps, SUM(lan_kbps) AS lan,
                SUM(wan_kbps) AS wan FROM stream_minutes WHERE \(minuteClause) GROUP BY minute ORDER BY minute
            """, minuteBinds
        )
        struct Minute { var at: Date; var streams: Int; var transcodes: Int; var kbps: Double; var lan: Double; var wan: Double }
        let minuteRows = minutes.compactMap { row -> Minute? in
            guard let minute = row.column("minute")?.integer else { return nil }
            return Minute(
                at: Date(timeIntervalSince1970: Double(minute) * 60), streams: row.column("streams")?.integer ?? 0,
                transcodes: row.column("transcodes")?.integer ?? 0, kbps: Double(row.column("kbps")?.integer ?? 0),
                lan: Double(row.column("lan")?.integer ?? 0), wan: Double(row.column("wan")?.integer ?? 0)
            )
        }
        var peakStreams: StatsPeak?
        var peakBandwidth: StatsPeak?
        for minute in minuteRows {
            if minute.streams > Int(peakStreams?.value ?? 0) {
                peakStreams = StatsPeak(at: minute.at.timeIntervalSince1970 * 1000, value: Double(minute.streams), transcodes: minute.transcodes)
            }
            if minute.kbps * 1000 > (peakBandwidth?.value ?? 0) {
                peakBandwidth = StatsPeak(at: minute.at.timeIntervalSince1970 * 1000, value: minute.kbps * 1000)
            }
        }
        var index = 0
        let series = buckets.map { bucket -> StatsBucket in
            var streams = 0, transcodes = 0, peak = 0.0, lan = 0.0, wan = 0.0, count = 0
            while index < minuteRows.count, minuteRows[index].at < bucket.end {
                let minute = minuteRows[index]
                if minute.at >= bucket.start {
                    streams = max(streams, minute.streams)
                    transcodes = max(transcodes, minute.transcodes)
                    peak = max(peak, minute.kbps * 1000)
                    lan += minute.lan * 1000
                    wan += minute.wan * 1000
                    count += 1
                }
                index += 1
            }
            let split = playsByBucket[bucket.key] ?? StatsSplit()
            return StatsBucket(
                start: bucket.start.timeIntervalSince1970 * 1000, plays: split.movies + split.tv, watchSeconds: split.movieSeconds + split.tvSeconds,
                split: split, streams: streams, transcodes: transcodes, peakBps: peak,
                lanBps: count > 0 ? lan / Double(count) : 0, wanBps: count > 0 ? wan / Double(count) : 0
            )
        }

        // Weekday and hour, in the viewer's time. SQLite's %w has Sunday as 0.
        var heatmap = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var weekdays = Array(repeating: StatsSplit(), count: 7)
        for row in try await database.query(
            """
            SELECT CAST(strftime('%w', p.started_at + \(off), 'unixepoch') AS INTEGER) AS weekday,
                CAST(strftime('%H', p.started_at + \(off), 'unixepoch') AS INTEGER) AS hour, \(isMovie) AS movie, COUNT(*) AS plays,
                COALESCE(SUM(\(watched)), 0) AS watch \(from) GROUP BY weekday, hour, movie
            """, binds
        ) {
            guard let weekday = row.column("weekday")?.integer, let hour = row.column("hour")?.integer,
                  (0..<7).contains(weekday), (0..<24).contains(hour) else { continue }
            let plays = row.column("plays")?.integer ?? 0
            heatmap[(weekday + 6) % 7][hour] += plays
            weekdays[(weekday + 6) % 7].add(movie: row.column("movie")?.integer == 1, plays: plays, seconds: row.column("watch")?.double ?? 0)
        }
        let byWeekday = heatmap.map { $0.reduce(0, +) }
        let byHour = (0..<24).map { hour in heatmap.reduce(0) { $0 + $1[hour] } }

        // Plays imported from Plex's history have no length, so they can't overlap anything.
        let spans = try await database.query(
            "SELECT p.started_at AS start, COALESCE(p.ended_at, p.updated_at) AS stop, p.decision AS decision \(from) AND COALESCE(p.ended_at, p.updated_at) > p.started_at",
            binds
        ).compactMap { row -> WatchStats.Span? in
            guard let start = row.column("start")?.double, let stop = row.column("stop")?.double else { return nil }
            return WatchStats.Span(start: start, stop: stop, decision: row.column("decision")?.string)
        }
        let concurrency = Self.concurrency(spans)

        let quality = try await counts(
            "SELECT p.decision AS name, COUNT(*) AS count \(from) AND p.decision IS NOT NULL AND p.decision != 'unknown' GROUP BY p.decision", binds
        )
        var reasonCounts: [String: Int] = [:]
        for row in try await database.query("SELECT p.transcode_reasons AS reasons \(from) AND p.transcode_reasons IS NOT NULL", binds) {
            for reason in (row.column("reasons")?.string ?? "").split(separator: "\n") { reasonCounts[String(reason), default: 0] += 1 }
        }
        let reasons = reasonCounts.map { StatsCount(name: $0.key, count: $0.value) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }.prefix(8)
        let devices = try await database.query(
            """
            SELECT COALESCE(p.player, p.product, p.platform) AS name, COUNT(*) AS count,
                SUM(CASE WHEN p.decision = 'directPlay' THEN 1 ELSE 0 END) AS direct
            \(from) AND COALESCE(p.player, p.product, p.platform) IS NOT NULL AND p.decision IS NOT NULL AND p.decision != 'unknown'
            GROUP BY 1 ORDER BY count DESC LIMIT 8
            """, binds
        ).compactMap { row -> StatsCount? in
            guard let name = row.column("name")?.string else { return nil }
            return StatsCount(name: name, count: row.column("count")?.integer ?? 0, direct: row.column("direct")?.integer ?? 0)
        }
        let resolutions = try await counts(
            """
            SELECT p.source_resolution || ' → ' || p.output_resolution AS name, COUNT(*) AS count \(from)
            AND p.decision = 'transcode' AND p.source_resolution IS NOT NULL AND p.output_resolution IS NOT NULL
            AND p.source_resolution != p.output_resolution GROUP BY 1 ORDER BY count DESC LIMIT 8
            """, binds
        )
        let platforms = try await counts(
            "SELECT COALESCE(p.platform, p.product) AS name, COUNT(*) AS count \(from) AND COALESCE(p.platform, p.product) IS NOT NULL GROUP BY 1 ORDER BY count DESC LIMIT 8",
            binds
        )

        let movieGroup = "p.media_type = 'movie' GROUP BY LOWER(p.title), p.year"
        let showGroup = "p.media_type = 'episode' AND p.series_title IS NOT NULL GROUP BY LOWER(p.series_title)"
        func titles(_ group: String, type: String, title: String, order: String) async throws -> [StatsTitle] {
            try await database.query(
                """
                SELECT \(title) AS title, MAX(p.year) AS year, COUNT(*) AS plays, COUNT(DISTINCT a.person_id) AS users,
                    MAX(p.server_id) AS server_id, MAX(p.server_kind) AS kind, MAX(p.poster_image) AS poster, MAX(p.item_id) AS item
                \(from) AND \(group) ORDER BY \(order) LIMIT 10
                """, binds
            ).compactMap { row in
                guard let name = row.column("title")?.string, let server = row.column("server_id")?.string else { return nil }
                let year = row.column("year")?.integer
                return StatsTitle(
                    type: type, title: name, year: year, subtitle: type == "movie" ? year.map(String.init) : nil, plays: row.column("plays")?.integer ?? 0,
                    users: row.column("users")?.integer ?? 0,
                    poster: Self.poster(serverID: server, kind: row.column("kind")?.string, image: row.column("poster")?.string, item: row.column("item")?.string),
                    serverID: server
                )
            }
        }
        let topMovies = try await titles(movieGroup, type: "movie", title: "MAX(p.title)", order: "plays DESC, users DESC, MAX(p.started_at) DESC")
        let popularMovies = try await titles(movieGroup, type: "movie", title: "MAX(p.title)", order: "users DESC, plays DESC, MAX(p.started_at) DESC")
        let topShows = try await titles(showGroup, type: "show", title: "MAX(p.series_title)", order: "plays DESC, users DESC, MAX(p.started_at) DESC")
        let popularShows = try await titles(showGroup, type: "show", title: "MAX(p.series_title)", order: "users DESC, plays DESC, MAX(p.started_at) DESC")

        let topUsers = try await database.query(
            """
            SELECT a.person_id AS person, MAX(COALESCE(NULLIF(w.alias, ''), w.name)) AS name, COUNT(*) AS plays, COALESCE(SUM(\(watched)), 0) AS watch,
                SUM(\(isMovie)) AS movies, COALESCE(SUM(CASE WHEN p.media_type = 'movie' THEN \(watched) END), 0) AS movie_watch
            FROM plays p JOIN watch_accounts a ON a.id = p.account_id JOIN watch_people w ON w.id = a.person_id
            WHERE \(clause) GROUP BY a.person_id ORDER BY plays DESC, watch DESC LIMIT 10
            """, binds
        ).compactMap { row -> StatsUser? in
            guard let id = row.column("person")?.integer else { return nil }
            let plays = row.column("plays")?.integer ?? 0, watch = row.column("watch")?.double ?? 0
            let movies = row.column("movies")?.integer ?? 0, movieWatch = row.column("movie_watch")?.double ?? 0
            return StatsUser(personID: id, name: row.column("name")?.string ?? "Unknown user", plays: plays, watchSeconds: watch,
                             split: StatsSplit(movies: movies, tv: plays - movies, movieSeconds: movieWatch, tvSeconds: watch - movieWatch))
        }

        let recent = try await database.query(
            """
            SELECT p.id, p.server_id, p.server_kind, p.title, p.series_title, p.season, p.episode, p.media_type, p.year, COALESCE(NULLIF(w.alias, ''), w.name) AS person,
                p.user_name, p.player, p.product, p.platform, p.started_at, p.position_seconds, p.duration_seconds, p.completed, p.decision,
                p.poster_image, p.item_id, p.status, a.person_id
            FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id LEFT JOIN watch_people w ON w.id = a.person_id
            WHERE \(clause) ORDER BY p.started_at DESC LIMIT \(filter.scope == .none ? 12 : 50)
            """, binds
        ).compactMap(Self.play)

        var since: [String: Double] = [:]
        for row in try await database.query("SELECT key, value FROM settings WHERE key LIKE 'watch.%.since'", []) {
            guard let key = row.column("key")?.string, let value = row.column("value")?.string.flatMap(Double.init) else { continue }
            since[String(key.dropFirst("watch.".count).dropLast(".since".count))] = value * 1000
        }

        return StatsOverview(
            period: filter.period.rawValue, monthly: filter.monthly, granularity: filter.granularity.rawValue, totals: totals, buckets: series,
            peakStreams: peakStreams, peakBandwidth: peakBandwidth, concurrency: concurrency, byWeekday: byWeekday, weekdays: weekdays, byHour: byHour, heatmap: heatmap,
            quality: quality, reasons: Array(reasons), devices: devices, resolutions: resolutions, platforms: platforms,
            topMovies: topMovies, popularMovies: popularMovies, topShows: topShows, popularShows: popularShows,
            topUsers: topUsers, recent: recent, recordingSince: since
        )
    }

    struct Span {
        var start: Double
        var stop: Double
        var decision: String?
    }

    /// The most plays overlapping at any moment, for all plays and for each decision. A play that
    /// ends exactly when another starts doesn't count as overlapping it.
    static func concurrency(_ spans: [Span]) -> StatsConcurrency {
        func peak(_ spans: [Span]) -> StatsPeak? {
            var events: [(time: Double, change: Int)] = []
            for span in spans {
                events.append((span.start, 1))
                events.append((span.stop, -1))
            }
            events.sort { (a: (time: Double, change: Int), b: (time: Double, change: Int)) -> Bool in
                a.time != b.time ? a.time < b.time : a.change < b.change
            }
            var current = 0
            var best: StatsPeak?
            for (time, change) in events {
                current += change
                if current > Int(best?.value ?? 0) { best = StatsPeak(at: time * 1000, value: Double(current)) }
            }
            return best
        }
        var all = peak(spans)
        if let found = all {
            // Transcodes running at that moment.
            let at = found.at / 1000
            all?.transcodes = spans.filter { $0.decision == "transcode" && $0.start <= at && $0.stop > at }.count
        }
        return StatsConcurrency(
            streams: all,
            transcodes: peak(spans.filter { $0.decision == "transcode" }),
            directStreams: peak(spans.filter { $0.decision == "directStream" }),
            directPlays: peak(spans.filter { $0.decision == "directPlay" })
        )
    }

    func people(_ filter: StatsFilter) async throws -> StatsPeople {
        let (clause, binds) = filter.playsClause
        var accounts: [Int: [StatsAccount]] = [:]
        var names: [Int: String] = [:]
        var aliases: [Int: String] = [:]
        var realNames: [Int: String] = [:]
        for row in try await database.query(
            "SELECT a.id, a.server_id, a.name, a.person_id, COALESCE(NULLIF(w.alias, ''), w.name) AS person, w.alias AS alias, w.name AS realname FROM watch_accounts a JOIN watch_people w ON w.id = a.person_id ORDER BY a.id", []
        ) {
            guard let id = row.column("id")?.integer, let person = row.column("person_id")?.integer, let server = row.column("server_id")?.string else { continue }
            accounts[person, default: []].append(StatsAccount(id: id, serverID: server, name: row.column("name")?.string))
            names[person] = row.column("person")?.string
            if let alias = row.column("alias")?.string, !alias.isEmpty { aliases[person] = alias }
            realNames[person] = row.column("realname")?.string
        }
        var stats: [Int: (plays: Int, watch: Double, last: Double?)] = [:]
        for row in try await database.query(
            """
            SELECT a.person_id AS person, COUNT(*) AS plays, COALESCE(SUM(\(StatsFilter.watched)), 0) AS watch, MAX(p.started_at) AS last
            FROM plays p JOIN watch_accounts a ON a.id = p.account_id WHERE \(clause) GROUP BY a.person_id
            """, binds
        ) {
            guard let person = row.column("person")?.integer else { continue }
            stats[person] = (row.column("plays")?.integer ?? 0, row.column("watch")?.double ?? 0, row.column("last")?.double)
        }
        var platform: [Int: String] = [:]
        var topTitle: [Int: String] = [:]
        for (sql, target) in [
            ("COALESCE(p.platform, p.product)", 0),
            ("COALESCE(p.series_title, p.title)", 1),
        ] {
            for row in try await database.query(
                """
                SELECT person, name FROM (SELECT a.person_id AS person, \(sql) AS name, COUNT(*) AS count,
                    ROW_NUMBER() OVER (PARTITION BY a.person_id ORDER BY COUNT(*) DESC) AS rank
                FROM plays p JOIN watch_accounts a ON a.id = p.account_id WHERE \(clause) AND \(sql) IS NOT NULL
                GROUP BY a.person_id, \(sql)) WHERE rank = 1
                """, binds
            ) {
                guard let person = row.column("person")?.integer, let name = row.column("name")?.string else { continue }
                if target == 0 { platform[person] = name } else { topTitle[person] = name }
            }
        }
        let people = accounts.keys.map { id in
            StatsPerson(
                id: id, name: names[id] ?? "Unknown user", alias: aliases[id], accountName: realNames[id], accounts: accounts[id] ?? [], plays: stats[id]?.plays ?? 0,
                watchSeconds: stats[id]?.watch ?? 0, lastPlayed: stats[id]?.last.map { $0 * 1000 }, platform: platform[id], topTitle: topTitle[id]
            )
        }
        return StatsPeople(people: people.sorted { ($0.plays, $1.name.lowercased()) > ($1.plays, $0.name.lowercased()) })
    }

    func libraries(_ filter: StatsFilter) async throws -> StatsLibraries {
        let (clause, binds) = filter.playsClause
        let rows = try await database.query(
            """
            SELECT p.server_id, p.library_id, MAX(p.library_name) AS name, COUNT(*) AS plays, COALESCE(SUM(\(StatsFilter.watched)), 0) AS watch,
                COUNT(DISTINCT a.person_id) AS users, MAX(p.started_at) AS last
            FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id WHERE \(clause) AND p.library_name IS NOT NULL
            GROUP BY p.server_id, LOWER(p.library_name) ORDER BY plays DESC
            """, binds
        )
        var top: [String: String] = [:]
        for row in try await database.query(
            """
            SELECT server_id, library, name FROM (SELECT p.server_id, LOWER(p.library_name) AS library, COALESCE(p.series_title, p.title) AS name,
                ROW_NUMBER() OVER (PARTITION BY p.server_id, LOWER(p.library_name) ORDER BY COUNT(*) DESC) AS rank
            FROM plays p WHERE \(clause) AND p.library_name IS NOT NULL GROUP BY p.server_id, LOWER(p.library_name), LOWER(COALESCE(p.series_title, p.title)))
            WHERE rank = 1
            """, binds
        ) {
            guard let server = row.column("server_id")?.string, let library = row.column("library")?.string else { continue }
            top["\(server)|\(library)"] = row.column("name")?.string
        }
        return StatsLibraries(libraries: rows.compactMap { row in
            guard let server = row.column("server_id")?.string, let name = row.column("name")?.string else { return nil }
            return StatsLibrary(
                serverID: server, id: row.column("library_id")?.string, name: name, plays: row.column("plays")?.integer ?? 0,
                watchSeconds: row.column("watch")?.double ?? 0, users: row.column("users")?.integer ?? 0,
                lastPlayed: row.column("last")?.double.map { $0 * 1000 }, topTitle: top["\(server)|\(name.lowercased())"]
            )
        })
    }

    func title(_ filter: StatsFilter) async throws -> StatsTitleDetail {
        let (type, name, year): (String, String, Int?)
        switch filter.scope {
        case .movie(let title, let movieYear): (type, name, year) = ("movie", title, movieYear)
        case .show(let title): (type, name, year) = ("show", title, nil)
        default: throw HTTPError(.badRequest)
        }
        let stats = try await overview(filter)
        let (clause, binds) = filter.playsClause
        let from = "FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id LEFT JOIN watch_people w ON w.id = a.person_id WHERE \(clause)"
        // The title as the server names it, and its newest poster.
        let named = try await database.query(
            "SELECT \(type == "show" ? "p.series_title" : "p.title") AS name, p.server_id, p.server_kind, p.poster_image, p.item_id \(from) ORDER BY p.started_at DESC LIMIT 1",
            binds
        ).first
        let item = named?.column("item_id")?.string
        let poster = named.flatMap { row in
            row.column("server_id")?.string.flatMap { server in
                Self.poster(serverID: server, kind: row.column("server_kind")?.string, image: row.column("poster_image")?.string,
                            item: type == "show" ? nil : item)
            }
        }
        // A show's Silo poster is the series' own, which Stark doesn't keep; use the newest episode's.
        let showPoster = type == "show" && poster == nil ? stats.recent.first(where: { $0.poster != nil })?.poster : nil

        let episodeKey = "COALESCE(p.item_id, p.season || 'x' || p.episode, LOWER(p.title))"
        let viewers = try await database.query(
            """
            SELECT a.person_id AS person, COALESCE(MAX(COALESCE(NULLIF(w.alias, ''), w.name)), MAX(p.user_name)) AS name, COUNT(*) AS plays,
                COALESCE(SUM(\(StatsFilter.watched)), 0) AS watch, MAX(p.started_at) AS last,
                COUNT(DISTINCT CASE WHEN p.completed = 1 THEN \(episodeKey) END) AS finished
            \(from) GROUP BY COALESCE(a.person_id, -p.id) ORDER BY plays DESC, last DESC LIMIT 50
            """, binds
        ).map { row in
            StatsViewer(
                personID: row.column("person")?.integer, name: row.column("name")?.string ?? "Unknown user",
                plays: row.column("plays")?.integer ?? 0, watchSeconds: row.column("watch")?.double ?? 0,
                lastPlayed: (row.column("last")?.double ?? 0) * 1000, finished: row.column("finished")?.integer ?? 0
            )
        }
        var lastEpisode: [Int: String] = [:]
        if type == "show" {
            for row in try await database.query(
                """
                SELECT person, season, episode FROM (SELECT a.person_id AS person, p.season, p.episode,
                    ROW_NUMBER() OVER (PARTITION BY a.person_id ORDER BY p.started_at DESC) AS rank
                \(from) AND a.person_id IS NOT NULL AND p.season IS NOT NULL AND p.episode IS NOT NULL) WHERE rank = 1
                """, binds
            ) {
                guard let person = row.column("person")?.integer, let season = row.column("season")?.integer,
                      let episode = row.column("episode")?.integer else { continue }
                lastEpisode[person] = "S\(season) E\(episode)"
            }
        }
        let rewatches = try await database.query(
            """
            SELECT COALESCE(SUM(times - 1), 0) AS rewatches FROM (SELECT COUNT(*) AS times \(from) AND p.completed = 1
                GROUP BY COALESCE(a.person_id, -p.id), \(episodeKey))
            """, binds
        ).first?.column("rewatches")?.integer ?? 0
        let episodes = type != "show" ? [] : try await database.query(
            """
            SELECT 'S' || p.season || ' E' || p.episode || COALESCE(' · ' || MAX(p.title), '') AS name, COUNT(*) AS count
            \(from) AND p.season IS NOT NULL AND p.episode IS NOT NULL GROUP BY p.season, p.episode
            ORDER BY count DESC, p.season, p.episode LIMIT 10
            """, binds
        ).compactMap { row -> StatsCount? in
            guard let name = row.column("name")?.string else { return nil }
            return StatsCount(name: name, count: row.column("count")?.integer ?? 0)
        }
        return StatsTitleDetail(
            type: type, title: named?.column("name")?.string ?? name, year: year, poster: poster ?? showPoster, stats: stats,
            viewers: viewers.map { viewer in
                var viewer = viewer
                viewer.lastEpisode = viewer.personID.flatMap { lastEpisode[$0] }
                return viewer
            },
            rewatches: rewatches, episodes: episodes
        )
    }

    func person(_ filter: StatsFilter) async throws -> StatsPersonDetail {
        guard case .person(let id) = filter.scope else { throw HTTPError(.badRequest) }
        var everyone = filter
        everyone.scope = .none
        guard var person = try await people(everyone).people.first(where: { $0.id == id }) else { throw HTTPError(.notFound) }
        let stats = try await overview(filter)
        person.plays = stats.totals.plays
        person.watchSeconds = stats.totals.watchSeconds
        let (clause, binds) = filter.playsClause
        let deviceList = try await database.query(
            """
            SELECT COALESCE(p.player, p.product) AS name, MAX(COALESCE(p.platform, p.product)) AS platform, MAX(p.server_kind) AS kind,
                COUNT(*) AS plays, MAX(p.started_at) AS last
            FROM plays p WHERE \(clause) AND COALESCE(p.player, p.product) IS NOT NULL GROUP BY 1 ORDER BY last DESC LIMIT 20
            """, binds
        ).compactMap { row -> StatsDevice? in
            guard let name = row.column("name")?.string else { return nil }
            return StatsDevice(name: name, platform: row.column("platform")?.string, serverKind: row.column("kind")?.string ?? "",
                               plays: row.column("plays")?.integer ?? 0, lastPlayed: (row.column("last")?.double ?? 0) * 1000)
        }
        let addresses = try await database.query(
            """
            SELECT p.address AS address, MAX(p.location) AS location, COUNT(*) AS plays, MAX(p.started_at) AS last
            FROM plays p WHERE \(clause) AND p.address IS NOT NULL AND p.address != '' GROUP BY 1 ORDER BY last DESC LIMIT 20
            """, binds
        ).compactMap { row -> StatsAddress? in
            guard let address = row.column("address")?.string else { return nil }
            return StatsAddress(address: address, location: row.column("location")?.string, plays: row.column("plays")?.integer ?? 0,
                                lastPlayed: (row.column("last")?.double ?? 0) * 1000)
        }
        return StatsPersonDetail(person: person, stats: stats, deviceList: deviceList, addresses: addresses)
    }

    /// The person behind a server's user, by the user's id on that server, else by name.
    func personID(serverID: String, userID: String?, name: String?) async throws -> Int? {
        for (column, value) in [("external_id", userID), ("name", name)] {
            guard let value, !value.isEmpty else { continue }
            if let id = try await database.query(
                "SELECT person_id FROM watch_accounts WHERE server_id = ? AND \(column) = ? COLLATE NOCASE ORDER BY id LIMIT 1",
                [.text(serverID), .text(value)]
            ).first?.column("person_id")?.integer {
                return id
            }
        }
        return nil
    }

    private func counts(_ sql: String, _ binds: [SQLiteData]) async throws -> [StatsCount] {
        try await database.query(sql, binds).compactMap { row in
            guard let name = row.column("name")?.string else { return nil }
            return StatsCount(name: name, count: row.column("count")?.integer ?? 0)
        }
    }

    /// Stark's address for a poster: Plex image paths stay valid; Silo's links expire, so Stark
    /// asks Silo for a fresh one when the browser wants it.
    static func poster(serverID: String, kind: String?, image: String?, item: String?) -> String? {
        if kind == ServerKind.plex.rawValue, let image { return ServerManager.posterPath(serverID: serverID, imagePath: image) }
        if kind == ServerKind.silo.rawValue, let item, item.count <= 100,
           let encoded = item.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) {
            return "/api/stats/poster/\(serverID)/\(encoded)"
        }
        return nil
    }

    static func play(_ row: SQLiteRow) -> StatsPlay? {
        guard let id = row.column("id")?.integer, let server = row.column("server_id")?.string, let started = row.column("started_at")?.double else { return nil }
        let title = row.column("title")?.string ?? "Untitled"
        let isEpisode = row.column("media_type")?.string == "episode"
        let series = row.column("series_title")?.string
        let code = row.column("season")?.integer.flatMap { season in row.column("episode")?.integer.map { "S\(season) E\($0)" } }
        // An episode shows as its show, with the episode below.
        let shown = isEpisode ? (series ?? title) : title
        let subtitle: String? = isEpisode
            ? [code, series == nil ? nil : title].compactMap { $0 }.joined(separator: " · ")
            : row.column("year")?.integer.map(String.init)
        var percent: Int?
        if let position = row.column("position_seconds")?.double, let duration = row.column("duration_seconds")?.double, duration > 0 {
            percent = Int((min(1, position / duration) * 100).rounded())
        } else if row.column("completed")?.integer == 1 {
            percent = 100
        }
        let mediaType = row.column("media_type")?.string
        let type: String? = isEpisode ? (series == nil ? nil : "show") : mediaType == "movie" ? "movie" : nil
        return StatsPlay(
            id: id, serverID: server, type: type, title: shown, year: isEpisode ? nil : row.column("year")?.integer,
            subtitle: subtitle?.isEmpty == true ? nil : subtitle,
            user: row.column("person")?.string ?? row.column("user_name")?.string ?? "Unknown user", personID: row.column("person_id")?.integer,
            player: row.column("platform")?.string ?? row.column("product")?.string ?? row.column("player")?.string,
            startedAt: started * 1000, percent: percent, decision: row.column("decision")?.string,
            poster: poster(serverID: server, kind: row.column("server_kind")?.string, image: row.column("poster_image")?.string, item: row.column("item_id")?.string),
            active: row.column("status")?.string == "active",
            itemID: row.column("item_id")?.string
        )
    }
}
