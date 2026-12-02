import Foundation
import Testing
@testable import StarkServerKit
import Crypto
import Logging
import PlexKit
import SiloKit
import StarkCore
import SQLiteNIO

@Suite struct ConcurrencyTests {
    @Test func peaksOverallAndByDecision() {
        let spans: [WatchStats.Span] = [
            .init(start: 0, stop: 100, decision: "directPlay"),
            .init(start: 10, stop: 50, decision: "transcode"),
            .init(start: 20, stop: 60, decision: "transcode"),
            .init(start: 50, stop: 80, decision: "directStream"),
            // Starts the moment the first ends: not overlapping it.
            .init(start: 100, stop: 120, decision: "directPlay"),
        ]
        let peaks = WatchStats.concurrency(spans)
        #expect(peaks.streams?.value == 3)
        #expect(peaks.streams?.at == 20_000)
        #expect(peaks.streams?.transcodes == 2)
        #expect(peaks.transcodes?.value == 2)
        #expect(peaks.directStreams?.value == 1)
        #expect(peaks.directPlays?.value == 1)
        #expect(WatchStats.concurrency([]).streams == nil)
    }
}

@Suite struct WatchHistoryTests {
    struct Setup {
        let database: Database
        let history: WatchHistory
        let stats: WatchStats
    }

    func setup() async throws -> Setup {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        return Setup(database: database, history: WatchHistory(database: database, servers: servers, statusBoard: board, logger: logger), stats: WatchStats(database: database))
    }

    let plex = ServerStatus(id: "p", kind: .plex, name: "Plex")
    let silo = ServerStatus(id: "s", kind: .silo, name: "Silo")
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func session(server: String, id: String = "1", user: String = "Wendy", userID: String = "7", position: Double, state: NowPlayingSession.State = .playing,
                 decision: NowPlayingSession.Decision = .directPlay, reasons: [String]? = nil) -> NowPlayingSession {
        NowPlayingSession(
            id: "\(server):\(id)", serverID: server, mediaID: "42", user: user, title: "Pilot", mediaType: "episode", state: state,
            positionSeconds: position, durationSeconds: 1000, player: .init(name: "iPad", product: "Plex for iOS", platform: "iOS", local: true),
            decision: decision, bitrateKbps: 8000, location: "lan",
            facts: PlayFacts(userID: userID, userName: user, seriesID: "40", seriesTitle: "Every Year After", season: 1, episode: 1,
                             libraryID: "2", libraryName: "TV Shows", sourceResolution: "4K", outputResolution: decision == .transcode ? "1080p" : "4K",
                             transcodeReasons: reasons)
        )
    }

    @Test func recordsWatchedAndPausedTimeAndClosesPlays() async throws {
        let s = try await setup()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100)], now: start)
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 130)], now: start.addingTimeInterval(30))
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 130, state: .paused)], now: start.addingTimeInterval(60))
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 130, state: .paused)], now: start.addingTimeInterval(90))
        // A seek far ahead isn't watching.
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 950)], now: start.addingTimeInterval(120))
        await s.history.observe(server: plex, sessions: [], now: start.addingTimeInterval(150))
        let row = try #require(try await s.database.query("SELECT * FROM plays").first)
        #expect(row.column("watched_seconds")?.double == 30)
        #expect(row.column("paused_seconds")?.double == 60)
        #expect(row.column("status")?.string == "stopped")
        #expect(row.column("completed")?.integer == 1)
        #expect(row.column("series_title")?.string == "Every Year After")
        let minutes = try await s.database.query("SELECT COUNT(*) AS n FROM stream_minutes").first?.column("n")?.integer
        #expect(minutes == 3)
        try await s.database.close()
    }

    @Test func reusedSessionIDStartsANewPlay() async throws {
        let s = try await setup()
        // Yesterday's play under session id 1.
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100)], now: start)
        await s.history.observe(server: plex, sessions: [], now: start.addingTimeInterval(30))
        // A day later the same app plays another title under the same id.
        var later = session(server: "p", position: 10)
        later.mediaID = "99"
        later.title = "Barricades"
        await s.history.observe(server: plex, sessions: [later], now: start.addingTimeInterval(86400))
        let rows = try await s.database.query("SELECT title, status, started_at FROM plays ORDER BY id")
        #expect(rows.count == 2)
        #expect(rows.first?.column("title")?.string == "Pilot")
        #expect(rows.first?.column("status")?.string == "stopped")
        #expect(rows.last?.column("title")?.string == "Barricades")
        #expect(rows.last?.column("status")?.string == "active")
        try await s.database.close()
    }

    @Test func sameTitleAfterLongBreakIsANewPlayButADropOutIsNot() async throws {
        let s = try await setup()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100)], now: start)
        await s.history.observe(server: plex, sessions: [], now: start.addingTimeInterval(30))
        // Back two minutes later: the same play continues.
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 110)], now: start.addingTimeInterval(150))
        await s.history.observe(server: plex, sessions: [], now: start.addingTimeInterval(180))
        var count = try await s.database.query("SELECT COUNT(*) AS n FROM plays").first?.column("n")?.integer
        #expect(count == 1)
        // The next evening: a new play of the same title.
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 0)], now: start.addingTimeInterval(86400))
        count = try await s.database.query("SELECT COUNT(*) AS n FROM plays").first?.column("n")?.integer
        #expect(count == 2)
        try await s.database.close()
    }

    @Test func autoplayNextEpisodeOnTheSameSessionIsANewPlay() async throws {
        let s = try await setup()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 990)], now: start)
        var next = session(server: "p", position: 5)
        next.mediaID = "43"
        next.title = "Second"
        await s.history.observe(server: plex, sessions: [next], now: start.addingTimeInterval(30))
        let rows = try await s.database.query("SELECT title, status FROM plays ORDER BY id")
        #expect(rows.map { $0.column("title")?.string } == ["Pilot", "Second"])
        #expect(rows.first?.column("status")?.string == "stopped")
        try await s.database.close()
    }

    @Test func linksAccountsAcrossServersByEmailThenName() async throws {
        let s = try await setup()
        let a = try await s.history.accountID(serverID: "p", externalID: "7", name: "wendyp", email: "Wendy@example.com")
        let b = try await s.history.accountID(serverID: "s", externalID: "u1", name: "Wendy", email: "wendy@example.com")
        let c = try await s.history.accountID(serverID: "s", externalID: "u2", name: "Michelle")
        let d = try await s.history.accountID(serverID: "p", externalID: "8", name: "michelle")
        // Same name on one server stays two people.
        let e = try await s.history.accountID(serverID: "p", externalID: "9", name: "Michelle")
        func person(_ id: Int) async throws -> Int? {
            try await s.database.query("SELECT person_id FROM watch_accounts WHERE id = ?", [.integer(id)]).first?.column("person_id")?.integer
        }
        #expect(try await person(a) == person(b))
        #expect(try await person(c) == person(d))
        #expect(try await person(e) != person(c))
        // Unlinking by hand sticks.
        try await s.history.link(accountID: b, personID: nil)
        try await s.history.autoLink()
        #expect(try await person(a) != person(b))
        try await s.database.close()
    }

    @Test func siloHistoryReplacesTheLivePlay() async throws {
        let s = try await setup()
        await s.history.observe(server: silo, sessions: [session(server: "s", id: "abc", position: 10)], now: start)
        await s.history.observe(server: silo, sessions: [], now: start.addingTimeInterval(30))
        let json = """
        {"session_id":"abc","user_id":"7","username":"Wendy","media_item_id":"42","media_title":"Pilot","media_type":"episode",
         "series_title":"Every Year After","library_name":"TV","started_at":"2027-01-15T08:00:00Z","ended_at":"2027-01-15T08:40:00Z",
         "completed":true,"played_seconds":2300,"paused_seconds":60,"play_method":"transcode","adaptation_reasons":["video_codec_unsupported"],
         "source_resolution":"2160p","target_resolution":"1080p","device_platform":"iOS","stream_location":"local"}
        """
        let entry = try JSONDecoder().decode(SiloHistoryEntry.self, from: Data(json.utf8))
        try await s.history.storeSilo(entry, server: silo)
        let rows = try await s.database.query("SELECT * FROM plays")
        #expect(rows.count == 1)
        #expect(rows.first?.column("watched_seconds")?.double == 2300)
        #expect(rows.first?.column("origin")?.string == "history")
        #expect(rows.first?.column("transcode_reasons")?.string == "Video codec unsupported")
        #expect(rows.first?.column("source_resolution")?.string == "4K")
        try await s.database.close()
    }

    @Test func overviewCountsPlaysQualityAndPeople() async throws {
        let s = try await setup()
        let now = Date()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100, decision: .transcode, reasons: ["Video codec HEVC not supported"])], now: now.addingTimeInterval(-120))
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 160, decision: .transcode)], now: now.addingTimeInterval(-60))
        await s.history.observe(server: silo, sessions: [session(server: "s", id: "x", user: "Wendy", userID: "u1", position: 0)], now: now.addingTimeInterval(-60))
        let overview = try await s.stats.overview(StatsFilter(period: "week", server: "all", offsetMinutes: 120, now: now))
        #expect(overview.totals.plays == 2)
        #expect(overview.totals.users == 1)
        #expect(overview.buckets.count == 8)
        #expect(overview.quality.map(\.name).sorted() == ["directPlay", "transcode"])
        #expect(overview.reasons.first?.name == "Video codec HEVC not supported")
        #expect(overview.resolutions.first?.name == "4K → 1080p")
        #expect(overview.peakStreams?.value == 2)
        #expect(overview.heatmap.flatMap { $0 }.reduce(0, +) == 2)
        #expect(overview.topShows.first?.plays == 2)
        let plexOnly = try await s.stats.overview(StatsFilter(period: "all", server: "plex", offsetMinutes: 0, now: now))
        #expect(plexOnly.totals.plays == 1)
        let people = try await s.stats.people(StatsFilter(period: "all", server: nil, offsetMinutes: 0, now: now))
        #expect(people.people.count == 1 && people.people.first?.accounts.count == 2)
        try await s.database.close()
    }

    @Test func moviesAndTVApartWithPlexImportsTimedByLength() async throws {
        let s = try await setup()
        let now = Date()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100)], now: now.addingTimeInterval(-3 * 3600))
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 160)], now: now.addingTimeInterval(-3 * 3600 + 60))
        // Two finished views imported from Plex's history: one whose length Stark knows, one not yet.
        for (key, duration) in [("a", SQLiteData.float(7200)), ("b", .null)] {
            try await s.database.query(
                """
                INSERT INTO plays (server_id, server_kind, session_key, origin, status, started_at, ended_at, updated_at, completed, media_type, item_id, title, duration_seconds)
                VALUES ('p', 'plex', ?, 'import', 'stopped', ?, ?, ?, 1, 'movie', ?, 'Dune', ?)
                """,
                [.text("history:\(key)"), .float(now.timeIntervalSince1970 - 3600), .float(now.timeIntervalSince1970 - 3600),
                 .float(now.timeIntervalSince1970 - 3600), .text(key), duration]
            )
        }
        let day = try await s.stats.overview(StatsFilter(period: "day", server: "all", offsetMinutes: 0, now: now))
        #expect(day.granularity == "hour")
        #expect(day.buckets.count == 25)
        #expect(day.totals.plays == 3)
        #expect(day.totals.estimatedPlays == 1 && day.totals.untimedPlays == 1)
        #expect(day.totals.watchSeconds == 7200 + 60)
        #expect(day.buckets.reduce(0) { $0 + $1.split.movies } == 2 && day.buckets.reduce(0) { $0 + $1.split.tv } == 1)
        #expect(day.weekdays.reduce(0) { $0 + $1.movies + $1.tv } == 3)
        #expect(day.weekdays.reduce(0) { $0 + $1.movieSeconds } == 7200)

        let movies = try await s.stats.overview(StatsFilter(period: "week", server: "all", offsetMinutes: 0, media: "movie", now: now))
        #expect(movies.totals.plays == 2 && movies.topShows.isEmpty && movies.topMovies.first?.plays == 2)
        let tv = try await s.stats.overview(StatsFilter(period: "week", server: "all", offsetMinutes: 0, media: "tv", now: now))
        #expect(tv.totals.plays == 1 && tv.topMovies.isEmpty)
        #expect(tv.topUsers.first?.split.tv == 1 && tv.topUsers.first?.split.movies == 0)
        try await s.database.close()
    }

    @Test func titleAndPersonPages() async throws {
        let s = try await setup()
        let now = Date()
        await s.history.observe(server: plex, sessions: [session(server: "p", position: 100)], now: now.addingTimeInterval(-120))
        await s.history.observe(server: silo, sessions: [session(server: "s", id: "x", user: "Wendy", userID: "u1", position: 0)], now: now.addingTimeInterval(-60))
        let overview = try await s.stats.overview(StatsFilter(period: "week", server: "all", offsetMinutes: 0, now: now))
        let show = try #require(overview.topShows.first)
        #expect(show.type == "show")
        #expect(overview.recent.first?.personID != nil && overview.recent.first?.type == "show")

        var filter = StatsFilter(period: "week", server: "all", offsetMinutes: 0, now: now)
        filter.scope = .show(show.title.uppercased())
        let title = try await s.stats.title(filter)
        #expect(title.stats.totals.plays == 2)
        #expect(title.viewers.count == 1 && title.viewers.first?.plays == 2)
        #expect(title.episodes.first?.count == 2)
        filter.scope = .show("Not a show")
        #expect(try await s.stats.title(filter).stats.totals.plays == 0)

        let personID = try #require(overview.topUsers.first?.personID)
        filter.scope = .person(personID)
        let person = try await s.stats.person(filter)
        #expect(person.stats.totals.plays == 2)
        #expect(person.person.accounts.count == 2)
        #expect(person.stats.recent.count == 2)
        try await s.database.close()
    }

    @Test func labels() {
        #expect(SiloClient.reasonLabel("audio_codec_unsupported") == "Audio codec unsupported")
        #expect(SiloClient.reasonLabel("hdr_tone_mapping") == "HDR tone mapping")
        #expect(PlayFacts.decodedName("Plezy%20tvOS") == "Plezy tvOS")
        #expect(PlayFacts.decodedName("Plex Web") == "Plex Web")
        #expect(PlayFacts.normalizedResolution("2160") == "4K")
        #expect(PlayFacts.normalizedResolution("1920x1080") == "1080p")
        #expect(PlayFacts.normalizedResolution("720p") == "720p")
        #expect(PlayFacts.normalizedResolution("sd") == "SD")
    }
}
