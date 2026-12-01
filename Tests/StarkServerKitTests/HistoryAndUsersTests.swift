import Foundation
import Testing
@testable import StarkServerKit
import Crypto
import Logging
import PlexKit
import SQLiteNIO
import StarkCore

@Suite struct HistoryAndUsersTests {
    func setup() async throws -> (Database, WatchHistory, HistoryQueries) {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        for (id, kind) in [("p", "plex"), ("s", "silo")] {
            try await database.query(
                "INSERT INTO servers (id, kind, name, connections_json, credential_sealed, details_json, created_at) VALUES (?, ?, ?, '[]', '', '{}', 0)",
                [.text(id), .text(kind), .text(id)]
            )
        }
        return (database, WatchHistory(database: database, servers: servers, statusBoard: board, logger: logger), HistoryQueries(database: database))
    }

    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func play(_ database: Database, server: String, kind: String, key: String, account: Int, type: String, title: String, series: String? = nil,
              season: Int? = nil, episode: Int? = nil, year: Int? = nil, at: Date, watched: Double?, item: String = "i") async throws {
        try await database.query(
            """
            INSERT INTO plays (server_id, server_kind, session_key, origin, status, account_id, started_at, ended_at, updated_at, watched_seconds,
                media_type, item_id, title, series_title, season, episode, year, decision, player, transcode_reasons)
            VALUES (?, ?, ?, 'live', 'stopped', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'transcode', 'iPad', 'Bitrate limit')
            """,
            [.text(server), .text(kind), .text(key), .integer(account), .float(at.timeIntervalSince1970), .float(at.timeIntervalSince1970 + 600),
             .float(at.timeIntervalSince1970 + 600), watched.map { .float($0) } ?? .null, .text(type), .text(item), .text(title),
             series.map { .text($0) } ?? .null, season.map { .integer($0) } ?? .null, episode.map { .integer($0) } ?? .null, year.map { .integer($0) } ?? .null]
        )
    }

    @Test func historyPagesAndFiltersByOwner() async throws {
        let (database, history, queries) = try await setup()
        // Plex account 1 is the owner; Silo's owner is recorded by account sync. Same email links them.
        let plexOwner = try await history.accountID(serverID: "p", externalID: "1", name: "ian", email: "ian@example.com")
        let siloOwner = try await history.accountID(serverID: "s", externalID: "u-own", name: "ian", email: "ian@example.com")
        let friend = try await history.accountID(serverID: "p", externalID: "7", name: "wendy")
        try await database.query("INSERT INTO settings (key, value) VALUES ('watch.s.owner', 'u-own')", [])
        for index in 0..<5 {
            try await play(database, server: "p", kind: "plex", key: "f\(index)", account: friend, type: "movie", title: "Dune", year: 2021,
                           at: now.addingTimeInterval(Double(-index) * 3600), watched: 3000)
        }
        try await play(database, server: "p", kind: "plex", key: "o1", account: plexOwner, type: "movie", title: "Alien", at: now.addingTimeInterval(-100), watched: 100)
        try await play(database, server: "s", kind: "silo", key: "o2", account: siloOwner, type: "movie", title: "Heat", at: now.addingTimeInterval(-200), watched: 100)

        var filter = StatsFilter(period: "all", server: nil, offsetMinutes: nil, now: now)
        let first = try await queries.history(filter, before: nil, search: nil, limit: 4)
        #expect(first.plays.count == 4 && first.next != nil)
        let second = try await queries.history(filter, before: first.next, search: nil, limit: 4)
        #expect(second.plays.count == 3 && second.next == nil)
        #expect(Set((first.plays + second.plays).map(\.id)).count == 7)

        filter.who = .me
        #expect(try await queries.history(filter, before: nil, search: nil).plays.map(\.title).sorted() == ["Alien", "Heat"])
        filter.who = .others
        #expect(try await queries.history(filter, before: nil, search: nil).plays.allSatisfy { $0.title == "Dune" })
        filter.who = .everyone
        #expect(try await queries.history(filter, before: nil, search: "hea", limit: 50).plays.map(\.title) == ["Heat"])
        #expect(try await queries.history(filter, before: nil, search: "wen", limit: 50).plays.count == 5)
        // A search for "%" matches literally, not everything.
        #expect(try await queries.history(filter, before: nil, search: "%", limit: 50).plays.isEmpty)
        try await database.close()
    }

    @Test func detailsGatherTheSameTitleAcrossServers() async throws {
        let (database, history, queries) = try await setup()
        let a = try await history.accountID(serverID: "p", externalID: "7", name: "wendy")
        let b = try await history.accountID(serverID: "s", externalID: "u2", name: "michelle")
        try await play(database, server: "p", kind: "plex", key: "1", account: a, type: "episode", title: "Pilot", series: "Severance", season: 1, episode: 1, at: now, watched: 1800)
        try await play(database, server: "s", kind: "silo", key: "2", account: b, type: "episode", title: "Pilot", series: "severance", season: 1, episode: 1,
                       at: now.addingTimeInterval(-86400), watched: 900, item: "silo-ep")
        try await play(database, server: "p", kind: "plex", key: "3", account: a, type: "episode", title: "Half Loop", series: "Severance", season: 1, episode: 2, at: now, watched: 1800)
        let id = try #require(try await database.query("SELECT id FROM plays WHERE session_key = '1'").first?.column("id")?.integer)
        let detail = try await queries.detail(playID: id)
        #expect(detail.plays.count == 2)
        #expect(detail.plays.map(\.serverID) == ["p", "s"])
        #expect(detail.itemID == "i" && detail.play.title == "Severance")
        #expect(detail.plays[0].reasons == ["Bitrate limit"] && detail.plays[0].decision == "transcode" && detail.plays[0].watchSeconds == 1800)
        await #expect(throws: (any Error).self) { _ = try await queries.detail(playID: 9999) }
        try await database.close()
    }

    @Test func usersSplitMoviesAndTVAndListEveryone() async throws {
        let (database, history, queries) = try await setup()
        let wendy = try await history.accountID(serverID: "p", externalID: "7", name: "wendy", email: "w@example.com")
        _ = try await history.accountID(serverID: "s", externalID: "u7", name: "Wendy", email: "w@example.com")
        _ = try await history.accountID(serverID: "p", externalID: "8", name: "idle")
        try await play(database, server: "p", kind: "plex", key: "1", account: wendy, type: "movie", title: "Dune", at: now.addingTimeInterval(-3600), watched: 6000)
        try await play(database, server: "p", kind: "plex", key: "2", account: wendy, type: "episode", title: "Pilot", series: "Severance", at: now.addingTimeInterval(-7200), watched: 3000)
        try await play(database, server: "p", kind: "plex", key: "3", account: wendy, type: "track", title: "Song", at: now.addingTimeInterval(-60), watched: 200)
        try await play(database, server: "p", kind: "plex", key: "4", account: wendy, type: "movie", title: "Old", at: now.addingTimeInterval(-40 * 86400), watched: 5000)
        try await play(database, server: "p", kind: "plex", key: "5", account: wendy, type: "movie", title: "Imported", at: now.addingTimeInterval(-60), watched: nil)

        let month = try await queries.users(StatsFilter(period: "month", server: nil, offsetMinutes: nil, now: now))
        #expect(month.users.count == 2)
        let card = try #require(month.users.first)
        #expect(card.name.lowercased() == "wendy" && card.accounts.count == 2)
        // Music isn't counted; the untimed Plex import counts as a play without time.
        #expect(card.movieSeconds == 6000 && card.tvSeconds == 3000 && card.moviePlays == 2 && card.tvPlays == 1)
        #expect(month.totalPlays == 3 && month.totalSeconds == 9000 && month.untimedPlays == 1)
        #expect(month.users[1].plays == 0)
        let all = try await queries.users(StatsFilter(period: "all", server: nil, offsetMinutes: nil, now: now))
        #expect(all.users[0].movieSeconds == 11000)
        let day = try await queries.users(StatsFilter(period: "day", server: nil, offsetMinutes: nil, now: now))
        #expect(day.totalPlays == 3)
        let siloOnly = try await queries.users(StatsFilter(period: "month", server: "s", offsetMinutes: nil, now: now))
        #expect(siloOnly.users.count == 1 && siloOnly.totalPlays == 0)
        try await database.close()
    }

    @Test func plexLibraryKeysBecomePlexTVSectionIDs() throws {
        let sections = [
            PlexShareSection(id: 9001, key: "1", title: "Films", type: "movie", shared: true),
            PlexShareSection(id: 9002, key: "2", title: "TV", type: "show", shared: false),
        ]
        #expect(try ManageUsers.sectionIDs(nil, sections: sections) == [9001, 9002])
        #expect(try ManageUsers.sectionIDs(["2"], sections: sections) == [9002])
        #expect(throws: (any Error).self) { try ManageUsers.sectionIDs(["3"], sections: sections) }
        #expect(throws: (any Error).self) { try ManageUsers.validID("../x") }
        #expect(try ManageUsers.validID("u-1_a.b") == "u-1_a.b")
    }
}
