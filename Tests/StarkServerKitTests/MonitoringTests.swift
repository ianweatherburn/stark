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

@Suite struct ResourceHistoryTests {
    @Test func recordsMinutesAndBucketsHistory() async throws {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let board = await StatusBoard()
        let servers = ServerManager(
            database: database, secrets: SecretBox(key: .init(size: .bits256)), transport: NoNetwork(),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"), board: board, logger: logger
        )
        let alerts = AlertCenter(database: database, notifier: Notifier(appriseURL: nil, database: database, transport: NoNetwork(), logger: logger), feed: await EventFeed(), logger: logger)
        let monitor = ResourceMonitor(statusBoard: board, servers: servers, alerts: alerts, database: database, logger: logger)
        let now = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60 + 30)
        let samples = (1...6).map { ResourceSample(at: now.addingTimeInterval(Double(-$0) * 20), cpuPercent: Double($0 * 10)) }
        await monitor.store(ResourceReading(samples: samples, disks: nil), serverID: "s", now: now)
        await monitor.record(serverID: "s", now: now)
        let rows = try await database.query("SELECT minute FROM resource_minutes WHERE server_id = 's'")
        // Readings 20 s to 120 s ago fall in the two finished minutes; the current minute waits.
        #expect(rows.count == 2)
        let history = try await monitor.history(serverID: "s", hours: 12, now: now)
        #expect(history.bucketSeconds == 60 && history.samples.count == 2)
        #expect(history.samples.allSatisfy { $0.cpuPercent != nil })
        let week = try await monitor.history(serverID: "s", hours: 168, now: now)
        #expect(week.bucketSeconds == 900 && week.samples.count >= 1)
        let average = ResourceMonitor.average([ResourceSample(at: now, cpuPercent: 10), ResourceSample(at: now, cpuPercent: 30, memoryPercent: 50)], at: now)
        #expect(average.cpuPercent == 20 && average.memoryPercent == 50)
        try await database.close()
    }
}

@Suite struct UpdateCheckTests {
    @Test func comparesPlexVersions() {
        #expect(UpdateChecker.compareVersions("1.43.6.11212-0a1b2c3d", "1.43.7.11300-ffff") < 0)
        #expect(UpdateChecker.compareVersions("1.43.6.11212-0a1b2c3d", "1.43.6.11212-ffff") == 0)
        #expect(UpdateChecker.compareVersions("1.44.0.1", "1.43.9.9999") > 0)
    }

    @Test func readsPlexDownloads() throws {
        let json = #"{"computer":{"Linux":{"version":"1.43.7.11300-abcd1234","release_date":1795000000,"items_added":"x"},"Windows":{"version":"1.43.7.11300-abcd1234"}},"nas":{}}"#
        let release = try UpdateChecker.plexRelease(Data(json.utf8))
        #expect(release.version == "1.43.7.11300-abcd1234")
        #expect(release.releasedAt != nil)
        #expect(release.notes == [UpdateNotes(title: "New", items: ["x"])])
        let notes = UpdateChecker.noteLines("- (Transcoder) Faster HEVC\n\n(Web) Fixed a crash\r\n  ")
        #expect(notes == ["(Transcoder) Faster HEVC", "(Web) Fixed a crash"])
    }

    @Test func readsSiloRevisionAndCompare() throws {
        #expect(UpdateChecker.revision("build 3105 (0a631fb9)") == "0a631fb9")
        #expect(UpdateChecker.revision("build 3105") == nil)
        let json = #"{"status":"ahead","ahead_by":3,"behind_by":0,"base_commit":{"sha":"0a631fb9"},"commits":[{"sha":"aaaa0000","commit":{"message":"Add a thing\n\nLong body"}},{"sha":"bbbb0000","commit":{"message":"Merge pull request #1"}},{"sha":"aaaa1111bbbb","commit":{"message":"Fix playback","committer":{"date":"2026-11-30T00:19:38Z"}}}]}"#
        let compare = try UpdateChecker.siloCompare(Data(json.utf8))
        #expect(compare.aheadBy == 3 && compare.latest == "aaaa1111bbbb" && compare.latestDate != nil)
        #expect(compare.changes == ["Fix playback", "Add a thing"])
    }

    @Test func readsNewestSiloImageAndBuildNumber() throws {
        #expect(UpdateChecker.buildNumber("build 3105 (0a631fb9)") == 3105)
        #expect(UpdateChecker.buildNumber("Build-3180") == 3180)
        #expect(UpdateChecker.buildNumber("0a631fb9") == nil)
        // Read from the image's labels on GitHub's container registry.
        let index = #"{"schemaVersion":2,"manifests":[{"digest":"sha256:aaa","platform":{"architecture":"arm64","os":"linux"}},{"digest":"sha256:bbb","platform":{"architecture":"unknown","os":"unknown"}},{"digest":"sha256:ccc","platform":{"architecture":"amd64","os":"linux"}}]}"#
        #expect(try UpdateChecker.platformManifest(Data(index.utf8)) == "sha256:ccc")
        #expect(try UpdateChecker.platformManifest(Data(#"{"config":{"digest":"sha256:ddd"}}"#.utf8)) == nil)
        #expect(try UpdateChecker.configDigest(Data(#"{"config":{"digest":"sha256:ddd"}}"#.utf8)) == "sha256:ddd")
        let blob = #"{"created":"2026-12-02T02:15:00.123Z","config":{"Labels":{"org.opencontainers.image.version":"build-3180","org.opencontainers.image.revision":"cafe1234beefcafe1234beefcafe1234beefcafe","org.opencontainers.image.created":"2026-12-02T02:10:00Z"}}}"#
        let image = try UpdateChecker.siloImageLabels(Data(blob.utf8))
        #expect(image.build == 3180 && image.sha == "cafe1234beefcafe1234beefcafe1234beefcafe" && image.date != nil)
        // An apiv2 image is labelled with a short commit, not build-N.
        #expect(throws: (any Error).self) {
            try UpdateChecker.siloImageLabels(Data(#"{"config":{"Labels":{"org.opencontainers.image.version":"cafe123","org.opencontainers.image.revision":"cafe1234"}}}"#.utf8))
        }
    }
}
