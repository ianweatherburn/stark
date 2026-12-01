import Foundation
import Testing
@testable import StarkServerKit
import Crypto
import Logging
import PlexKit
import SQLiteNIO
import StarkCore

@Suite struct ServerManagementTests {
    struct Fixture {
        var database: Database
        var board: StatusBoard
        var servers: ServerManager
        var alerts: AlertCenter
        var history: WatchHistory
        var center: MaintenanceCenter
    }

    func setup() async throws -> Fixture {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        let alerts = AlertCenter(database: database, notifier: Notifier(appriseURL: nil, database: database, transport: NoNetwork(), logger: logger), feed: await EventFeed(), logger: logger)
        for (id, kind) in [("p", "plex"), ("s", "silo")] {
            try await database.query(
                "INSERT INTO servers (id, kind, name, connections_json, credential_sealed, details_json, created_at) VALUES (?, ?, ?, '[]', '', '{}', 0)",
                [.text(id), .text(kind), .text(id)]
            )
        }
        await board.update(ServerStatus(id: "p", kind: .plex, name: "RIVENDELL"))
        await board.update(ServerStatus(id: "s", kind: .silo, name: "HOBBITON"))
        return Fixture(
            database: database, board: board, servers: servers, alerts: alerts,
            history: WatchHistory(database: database, servers: servers, statusBoard: board, logger: logger),
            center: MaintenanceCenter(servers: servers, board: board, alerts: alerts, logger: logger)
        )
    }

    func events(_ database: Database) async throws -> [(kind: String, body: String)] {
        try await database.query("SELECT kind, body FROM events ORDER BY id").map { ($0.column("kind")!.string!, $0.column("body")!.string!) }
    }

    @Test func plexActivityIsTrackedAndAFinishRaisesAnAlertOnlyWhenOn() async throws {
        let f = try await setup()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let scan = BackgroundActivity(id: "a1", kind: "library.update.section", title: "Scanning Movies", progress: 10)
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a1", ended: false, activity: scan)], now: start)
        #expect(await f.center.plexList("p").map(\.id) == ["a1"])
        #expect(await f.center.plexList("p").first?.startedAt == start.timeIntervalSince1970 * 1000)
        // Off: no event.
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a1", ended: true, activity: nil)], now: start.addingTimeInterval(30))
        #expect(await f.center.plexList("p").isEmpty)
        #expect(try await events(f.database).isEmpty)

        _ = try await f.alerts.update(["server.task.finished": AlertRoute(apprise: false, events: true)])
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a2", ended: false, activity: scan)], now: start)
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a2", ended: true, activity: nil)], now: start.addingTimeInterval(125))
        // Too short to be worth an alert.
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a3", ended: false, activity: scan)], now: start)
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a3", ended: true, activity: nil)], now: start.addingTimeInterval(1))
        let raised = try await events(f.database)
        #expect(raised.count == 1)
        #expect(raised.first?.kind == "server.task.finished")
        #expect(raised.first?.body == "Scanning Movies finished on RIVENDELL after 2 min.")

        // Routine housekeeping goes to its own alert, which is off here.
        let chores = BackgroundActivity(id: "a4", kind: "provider.subscriptions.process", title: "Processing subscriptions")
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a4", ended: false, activity: chores)], now: start)
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a4", ended: true, activity: nil)], now: start.addingTimeInterval(60))
        #expect(try await events(f.database).count == 1)
        _ = try await f.alerts.update(["server.task.other_finished": AlertRoute(apprise: false, events: true)])
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a5", ended: false, activity: chores)], now: start)
        await f.center.plexEvents("p", [PlexActivityEvent(id: "a5", ended: true, activity: nil)], now: start.addingTimeInterval(60))
        #expect(try await events(f.database).last?.kind == "server.task.other_finished")
        try await f.database.close()
    }

    @Test func siloTaskFinishesAreSpottedAfterTheFirstLook() async throws {
        let f = try await setup()
        _ = try await f.alerts.update([
            "server.task.finished": AlertRoute(apprise: false, events: true), "server.task.failed": AlertRoute(apprise: false, events: true),
        ])
        let first = [ServerTask(id: "scan", name: "Scan libraries", lastRunAt: 1000, lastResult: "completed"),
                     ServerTask(id: "db", name: "Database maintenance", lastRunAt: 500, lastResult: "completed"),
                     ServerTask(id: "artwork_revision_cleanup", name: "Clean Artwork Revisions", lastRunAt: 500, lastResult: "completed")]
        await f.center.noteSilo("s", first)
        #expect(try await events(f.database).isEmpty)
        let second = [ServerTask(id: "scan", name: "Scan libraries", lastRunAt: 2000, lastResult: "completed", lastDurationSeconds: 42),
                      ServerTask(id: "db", name: "Database maintenance", lastRunAt: 2500, lastResult: "failed", lastError: "disk full"),
                      ServerTask(id: "artwork_revision_cleanup", name: "Clean Artwork Revisions", lastRunAt: 2600, lastResult: "completed")]
        await f.center.noteSilo("s", second)
        let raised = try await events(f.database)
        #expect(raised.map(\.kind) == ["server.task.finished", "server.task.failed"])
        #expect(raised[0].body == "Scan libraries finished on HOBBITON after 42 s.")
        #expect(raised[1].body == "Database maintenance failed on HOBBITON. disk full")
        try await f.database.close()
    }

    @Test func aliasesReplaceUsernamesInNowPlayingAndUsers() async throws {
        let f = try await setup()
        let account = try await f.history.accountID(serverID: "p", externalID: "7", name: "wendy.d")
        let person = try #require(try await f.database.query("SELECT person_id FROM watch_accounts WHERE id = ?", [.integer(account)]).first?.column("person_id")?.integer)
        try await f.history.setAlias(personID: person, alias: "Mum")
        #expect(await f.history.aliases(serverID: "p") == ["7": "Mum"])

        let monitor = ActivityMonitor(servers: f.servers, statusBoard: f.board, board: await ActivityBoard(), alerts: f.alerts, watch: f.history,
                                      logger: Logger(label: "test"))
        let session = NowPlayingSession(id: "p:1", serverID: "p", user: "wendy.d", title: "Pilot", state: .playing, facts: PlayFacts(userID: "7", userName: "wendy.d"))
        let other = NowPlayingSession(id: "p:2", serverID: "p", user: "sam", title: "Pilot", state: .playing, facts: PlayFacts(userID: "8", userName: "sam"))
        let shown = await monitor.aliased([session, other], serverID: "p")
        #expect(shown.map(\.user) == ["Mum", "sam"])

        let users = try await HistoryQueries(database: f.database).users(StatsFilter(period: "all", server: nil, offsetMinutes: nil))
        let card = try #require(users.users.first { $0.id == person })
        #expect(card.name == "Mum")
        #expect(card.alias == "Mum")
        #expect(card.accountName == "wendy.d")
        #expect(card.hidden == false)

        try await f.history.setHidden(personID: person, hidden: true)
        let afterHide = try await HistoryQueries(database: f.database).users(StatsFilter(period: "all", server: nil, offsetMinutes: nil))
        #expect(afterHide.users.first { $0.id == person }?.hidden == true)
        try await f.history.setHidden(personID: person, hidden: false)

        try await f.history.setAlias(personID: person, alias: nil)
        await monitor.namesChanged()
        #expect(await monitor.aliased([session], serverID: "p").first?.user == "wendy.d")
        try await f.database.close()
    }
}
