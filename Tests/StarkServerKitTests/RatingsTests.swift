import Foundation
import Testing
@testable import StarkServerKit
import Crypto
import Logging
import PlexKit
import SQLiteNIO
import StarkCore

@Suite struct RatingsTests {
    struct Setup {
        let database: Database
        let history: WatchHistory
        let ratings: RatingsCenter
    }

    func setup() async throws -> Setup {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        await board.update(ServerStatus(id: "p", kind: .plex, name: "Plex"))
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        let history = WatchHistory(database: database, servers: servers, statusBoard: board, logger: logger)
        let alerts = AlertCenter(database: database, notifier: Notifier(appriseURL: nil, database: database, transport: NoNetwork(), logger: logger),
                                 feed: await EventFeed(), logger: logger)
        try await database.query("INSERT INTO servers (id, kind, name, connections_json, credential_sealed, details_json, created_at) VALUES ('p', 'plex', 'Plex', '[]', '', '{}', 0)")
        return Setup(database: database, history: history,
                     ratings: RatingsCenter(database: database, servers: servers, statusBoard: board, watch: history, alerts: alerts, logger: logger))
    }

    @Test func episodeFactsFromMediaDetails() {
        let parsed = RatingsCenter.Facts.episode("S2 · E6 – Barricades")
        #expect(parsed.season == 2 && parsed.episode == 6 && parsed.name == "Barricades")
        #expect(RatingsCenter.starsText(7) == "★★★½")
        #expect(RatingsCenter.starsText(10) == "★★★★★")
        #expect(RatingsCenter.starsText(1) == "½")
        #expect(RatingsCenter.starsText(0) == "0 stars")
        #expect(RatingsCenter.plexImage("/api/servers/p/poster?p=/library/metadata/1/thumb/2") == "/library/metadata/1/thumb/2")
    }

    @Test func storesSummarisesAndDrillsDown() async throws {
        let s = try await setup()
        let me = try await s.history.accountID(serverID: "p", externalID: "1", name: "Ian")
        let gavin = try await s.history.accountID(serverID: "p", externalID: "55", name: "Gavin")
        let now = Date()
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "10", account: me, rating: 9, ratedAt: now, origin: "stark",
                                  facts: .init(mediaType: "movie", title: "Heat", year: 1995))
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "20", account: gavin, rating: 7, ratedAt: now, origin: "webhook",
                                  facts: .init(mediaType: "episode", title: "Barricades", seriesTitle: "Silo", season: 2, episode: 6))
        // Rating again replaces; clearing removes.
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "10", account: me, rating: 10, ratedAt: now, origin: "stark", facts: .init(mediaType: nil, title: nil))
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "30", account: me, rating: 4, ratedAt: now, origin: "stark", facts: .init(mediaType: "movie", title: "Gone"))
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "30", account: me, rating: nil, ratedAt: now, origin: "stark", facts: .init(mediaType: nil, title: nil))

        let all = try await s.ratings.summary(StatsFilter(period: "all", server: nil, offsetMinutes: 0))
        #expect(all.total == 2 && all.people == 2)
        #expect(all.buckets[9].movies == 1 && all.buckets[6].tv == 1)
        #expect(all.average == 8.5)
        let mine = try await s.ratings.summary(StatsFilter(period: "all", server: nil, offsetMinutes: 0, who: "me"))
        #expect(mine.total == 1)
        let seven = try await s.ratings.titles(StatsFilter(period: "all", server: "p", offsetMinutes: 0), rating: 7)
        #expect(seven.titles.count == 1)
        #expect(seven.titles[0].title == "Silo" && seven.titles[0].subtitle == "S2 E6 · Barricades" && seven.titles[0].user == "Gavin")
        let best = try await s.ratings.titles(StatsFilter(period: "all", server: nil, offsetMinutes: 0), rating: nil)
        #expect(best.titles.map(\.title) == ["Heat", "Silo"])
        #expect(try await s.ratings.stored(serverID: "p", itemID: "10") == 10)
        try await s.database.close()
    }

    @Test func copiesInTwoLibrariesCountOnceButServersStayApart() async throws {
        let s = try await setup()
        let me = try await s.history.accountID(serverID: "p", externalID: "1", name: "Ian")
        let now = Date()
        // The same film in Movies and Movies 4K: two items, one rating.
        for item in ["50", "51"] {
            try await s.ratings.store(serverID: "p", kind: .plex, itemID: item, account: me, rating: 8, ratedAt: now, origin: "server",
                                      facts: .init(mediaType: "movie", title: "Dune", year: 2021))
        }
        let all = StatsFilter(period: "all", server: nil, offsetMinutes: 0)
        #expect(try await s.ratings.summary(all).total == 1)
        #expect(try await s.ratings.titles(all, rating: 8).titles.map(\.title) == ["Dune"])
        // Another server's rating of the same film is its own.
        let silo = try await s.history.accountID(serverID: "s", externalID: "owner", name: "Ian")
        try await s.ratings.store(serverID: "s", kind: .silo, itemID: "x", account: silo, rating: 8, ratedAt: now, origin: "server",
                                  facts: .init(mediaType: "movie", title: "Dune", year: 2021))
        #expect(try await s.ratings.summary(all).total == 2)
        try await s.database.close()
    }

    @Test func seasonsAndShowsCountAsTVAndReadClearly() async throws {
        let s = try await setup()
        let me = try await s.history.accountID(serverID: "p", externalID: "1", name: "Ian")
        let now = Date()
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "30", account: me, rating: 8, ratedAt: now, origin: "stark",
                                  facts: .init(mediaType: "season", title: "Season 2", seriesTitle: "Silo", season: 2))
        try await s.ratings.store(serverID: "p", kind: .plex, itemID: "40", account: me, rating: 8, ratedAt: now.addingTimeInterval(-1), origin: "stark",
                                  facts: .init(mediaType: "show", title: "Silo", year: 2023))
        let summary = try await s.ratings.summary(StatsFilter(period: "all", server: nil, offsetMinutes: 0))
        #expect(summary.buckets[7].tv == 2 && summary.buckets[7].movies == 0)
        let titles = try await s.ratings.titles(StatsFilter(period: "all", server: nil, offsetMinutes: 0), rating: 8, sort: .rated).titles
        #expect(titles.map(\.title) == ["Silo", "Silo"])
        #expect(titles.map(\.subtitle) == ["Season 2", "Show"])
        #expect(RatingsCenter.displayTitle(.init(mediaType: "season", title: "Season 2", seriesTitle: "Silo", season: 2)) == "Silo · Season 2")
        try await s.database.close()
    }

    @Test func plexWebhookRecordsAnyonesRatingAndSpotsStarksEcho() async throws {
        let s = try await setup()
        let payload = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.rate","rating":6,"owner":false,"Account":{"id":55,"title":"Gavin"},"Metadata":{"ratingKey":"10","type":"movie","title":"Heat","year":1995}}"#.utf8))
        let echo = await s.ratings.plexWebhook(serverID: "p", payload: payload)
        #expect(echo == false)
        let rows = try await s.database.query("SELECT r.rating, a.external_id FROM ratings r JOIN watch_accounts a ON a.id = r.account_id")
        #expect(rows.count == 1)
        #expect(rows.first?.column("rating")?.integer == 6 && rows.first?.column("external_id")?.string == "55")
        // A webhook without a rating leaves the kept one alone.
        let bare = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.rate","owner":false,"Account":{"id":55,"title":"Gavin"},"Metadata":{"ratingKey":"10","type":"movie","title":"Heat"}}"#.utf8))
        _ = await s.ratings.plexWebhook(serverID: "p", payload: bare)
        #expect(try await s.database.query("SELECT rating FROM ratings").first?.column("rating")?.integer == 6)
        try await s.database.close()
    }

    @Test func plexWebhookRatingBelongsToWhoeverRatedEvenOnTheOwnersWebhook() async throws {
        let s = try await setup()
        // The owner's webhook carries everyone's events with "owner": true; Account says who rated.
        let michelle = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.rate","rating":8,"user":false,"owner":true,"Account":{"id":7,"title":"Michelle"},"Metadata":{"ratingKey":"20","type":"movie","title":"All for Christmas","year":2026}}"#.utf8))
        _ = await s.ratings.plexWebhook(serverID: "p", payload: michelle)
        let owner = try JSONDecoder().decode(PlexWebhookPayload.self, from: Data(#"{"event":"media.rate","rating":6,"user":true,"owner":true,"Account":{"id":1,"title":"Ian"},"Metadata":{"ratingKey":"21","type":"movie","title":"Heat"}}"#.utf8))
        _ = await s.ratings.plexWebhook(serverID: "p", payload: owner)
        let rows = try await s.database.query("SELECT r.item_id, a.external_id FROM ratings r JOIN watch_accounts a ON a.id = r.account_id ORDER BY r.item_id")
        #expect(rows.map { $0.column("external_id")?.string } == ["7", "1"])
        try await s.database.close()
    }

    @Test func titlesSortByYearThenRatingThenTitle() async throws {
        let s = try await setup()
        let me = try await s.history.accountID(serverID: "p", externalID: "1", name: "Ian")
        let now = Date()
        for (key, title, year, rating) in [("1", "Heat", 1995, 9), ("2", "Alien", 1979, 9), ("3", "Dune", 2021, 8), ("4", "Arrival", 2021, 8), ("5", "Ran", 1985, 10)] {
            try await s.ratings.store(serverID: "p", kind: .plex, itemID: key, account: me, rating: rating, ratedAt: now, origin: "stark",
                                      facts: .init(mediaType: "movie", title: title, year: year))
        }
        let all = StatsFilter(period: "all", server: nil, offsetMinutes: 0)
        #expect(try await s.ratings.titles(all, rating: nil, sort: .year).titles.map(\.title) == ["Arrival", "Dune", "Heat", "Ran", "Alien"])
        #expect(try await s.ratings.titles(all, rating: nil, sort: .year, descending: false).titles.map(\.title) == ["Alien", "Ran", "Heat", "Arrival", "Dune"])
        #expect(try await s.ratings.titles(all, rating: nil, sort: .title).titles.map(\.title) == ["Ran", "Heat", "Dune", "Arrival", "Alien"])
        #expect(try await s.ratings.titles(all, rating: 9, sort: .title, descending: false).titles.map(\.title) == ["Alien", "Heat"])
        #expect(try await s.ratings.titles(all, rating: nil).titles.map(\.title) == ["Ran", "Heat", "Alien", "Arrival", "Dune"])
        try await s.database.close()
    }
}
