import Foundation
import Testing
@testable import StarkServerKit
import Crypto
import Logging
import PlexKit
import StarkCore

struct NoNetwork: HTTPTransport {
    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData { throw ServerClientError.unreachable("no network in tests") }
}

@Suite struct ResourceThresholdTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func series(every seconds: Double, for minutes: Double, value: Double) -> [(Date, Double)] {
        stride(from: minutes * 60, through: 0, by: -seconds).map { (now.addingTimeInterval(-$0), value) }
    }

    @Test func busyOnlyAfterTheWholeWindow() {
        #expect(ResourceMonitor.busyState(series(every: 30, for: 5, value: 95), now: now) == .busy(average: 95))
        #expect(ResourceMonitor.busyState(series(every: 30, for: 2, value: 95), now: now) == .unknown)
    }

    @Test func oneQuietReadingIsNotBusy() {
        var values = series(every: 30, for: 5, value: 95)
        values[3].1 = 85
        #expect(ResourceMonitor.busyState(values, now: now) == .unknown)
    }

    @Test func clearsBelowTheClearLevel() {
        var values = series(every: 30, for: 5, value: 95)
        values[values.count - 1].1 = 50
        #expect(ResourceMonitor.busyState(values, now: now) == .clear)
        #expect(ResourceMonitor.busyState([], now: now) == .unknown)
    }

    @Test func diskNames() {
        #expect(ResourceMonitor.diskName(DiskUsage(role: "scratch", usedGB: 1, totalGB: 2, scratch: true)) == "the transcode folder")
        #expect(ResourceMonitor.diskName(DiskUsage(role: "library-2", usedGB: 1, totalGB: 2)) == "library disk 2")
    }
}

@Suite struct ResourceSampleTests {
    @Test func mergeKeepsBothHalves() {
        let at = Date(timeIntervalSince1970: 1)
        let cpu = ResourceSample(at: at, cpuPercent: 10)
        let net = ResourceSample(at: at, lanOutBps: 5)
        let merged = cpu.merged(with: net)
        #expect(merged.cpuPercent == 10)
        #expect(merged.lanOutBps == 5)
    }

    @Test func logLevels() {
        #expect(LogLine.Level(loose: "WARN") == .warning)
        #expect(LogLine.Level(loose: "fatal") == .error)
        #expect(LogLine.Level(loose: "trace") == .debug)
        #expect(LogLine.Level(loose: nil) == .info)
        #expect(LogLine.Level.error > LogLine.Level.warning)
    }
}

@Suite struct ResourceCursorTests {
    @Test func returnsReadingsChangedSinceTheCursorEvenIfOlder() async throws {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        let alerts = AlertCenter(database: database, notifier: Notifier(appriseURL: nil, database: database, transport: NoNetwork(), logger: logger), feed: await EventFeed(), logger: logger)
        let monitor = ResourceMonitor(statusBoard: board, servers: servers, alerts: alerts, logger: logger)
        let now = Date()
        await monitor.store(ResourceReading(samples: [ResourceSample(at: now.addingTimeInterval(-10), lanOutBps: 1)], disks: nil), serverID: "s", now: now)
        let first = await monitor.storedReport(serverID: "s", after: nil)
        #expect(first.reset && first.samples.count == 1)
        // An older moment arrives later, as Plex's CPU readings can after its bandwidth readings.
        await monitor.store(ResourceReading(samples: [ResourceSample(at: now.addingTimeInterval(-20), cpuPercent: 5)], disks: nil), serverID: "s", now: now)
        let next = await monitor.storedReport(serverID: "s", after: first.cursor)
        #expect(!next.reset)
        #expect(next.samples.map(\.cpuPercent) == [5])
        try await database.close()
    }
}
