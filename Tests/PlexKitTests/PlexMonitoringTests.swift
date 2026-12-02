import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexMonitoringTests {
    @Test func mergesResourcesAndBandwidth() throws {
        let resources = try JSONDecoder().decode(PlexResourcesEnvelope.self, from: Data("""
        {"MediaContainer":{"size":2,"StatisticsResources":[
          {"timespan":6,"at":1800000006,"hostCpuUtilization":20.5,"processCpuUtilization":5.1,"hostMemoryUtilization":60,"processMemoryUtilization":4},
          {"timespan":6,"at":1800000000,"hostCpuUtilization":10,"processCpuUtilization":2,"hostMemoryUtilization":59,"processMemoryUtilization":4}]}}
        """.utf8))
        let bandwidth = try JSONDecoder().decode(PlexBandwidthEnvelope.self, from: Data("""
        {"MediaContainer":{"size":3,"StatisticsBandwidth":[
          {"accountID":1,"deviceID":1,"timespan":6,"at":1800000006,"lan":true,"bytes":6000000},
          {"accountID":2,"deviceID":2,"timespan":6,"at":1800000006,"lan":false,"bytes":3000000},
          {"accountID":2,"deviceID":3,"timespan":6,"at":1800000006,"lan":false,"bytes":1500000}]}}
        """.utf8))
        let samples = PlexMediaServerClient.samples(resources: resources, bandwidth: bandwidth)
        #expect(samples.count == 2)
        #expect(samples[0].cpuPercent == 10)
        #expect(samples[1].cpuPercent == 20.5)
        #expect(samples[1].processCPUPercent == 5.1)
        #expect(samples[1].lanOutBps == 8_000_000)
        #expect(samples[1].wanOutBps == 6_000_000)
        #expect(samples[0].lanOutBps == nil)
    }

    @Test func bandwidthIntervalComesFromTheEntries() {
        #expect(PlexMediaServerClient.bucketSeconds([10, 11, 12, 13, 20], declared: 6) == 1)
        #expect(PlexMediaServerClient.bucketSeconds([0, 6, 12, 30], declared: 6) == 6)
        #expect(PlexMediaServerClient.bucketSeconds([5], declared: 6) == 6)
        #expect(PlexMediaServerClient.bucketSeconds([], declared: nil) == 6)
    }

    @Test func readsNotifications() {
        let playing = PlexMediaServerClient.notification(from: """
        {"NotificationContainer":{"type":"playing","size":1,"PlaySessionStateNotification":[{"sessionKey":"12","state":"paused","viewOffset":1000}]}}
        """)
        #expect(playing == .playing([PlaySessionState(sessionKey: "12", state: "paused")]))
        let transcode = PlexMediaServerClient.notification(from: #"{"NotificationContainer":{"type":"transcodeSession.end","size":1}}"#)
        #expect(transcode == .activity)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let log = PlexMediaServerClient.notification(from: """
        {"NotificationContainer":{"type":"log","size":1,"Log":[{"level":1,"message":"Slow query","source":"Database"}]}}
        """, now: now)
        guard case .log(let lines) = log else { Issue.record("expected log"); return }
        #expect(lines.first?.level == .warning)
        #expect(lines.first?.source == "Database")
        #expect(PlexMediaServerClient.notification(from: #"{"NotificationContainer":{"type":"activity"}}"#) == .backgroundActivity([]))
        #expect(PlexMediaServerClient.notification(from: "garbage") == .other)
    }

    @Test func socketAddressKeepsTokenOutOfURL() {
        let client = PlexMediaServerClient(
            transport: StubPlexTransport(), identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.3.0"),
            baseURL: URL(string: "https://192-168-0-10.abc.plex.direct:32400")!, token: "secret"
        )
        #expect(client.notificationsURL.absoluteString == "wss://192-168-0-10.abc.plex.direct:32400/:/websockets/notifications")
        #expect(!client.notificationsURL.absoluteString.contains("secret"))
        #expect(client.notificationHeaders.contains { $0.name == "X-Plex-Token" && $0.value == "secret" })
    }

    @Test func conversionsSkipPlayerTranscodes() throws {
        let json = #"{"MediaContainer":{"size":3,"TranscodeSession":[{"key":"a","context":"streaming","progress":10},{"key":"b","context":"static","progress":"42.5","speed":"3.1"},{"key":"c","context":"sync","progress":5}]}}"#
        let envelope = try JSONDecoder().decode(PlexTranscodeEnvelope.self, from: Data(json.utf8))
        let found = PlexMediaServerClient.conversions(envelope)
        #expect(found.map(\.key) == ["b", "c"])
        #expect(found.first?.progress == 42.5)
        let empty = try JSONDecoder().decode(PlexTranscodeEnvelope.self, from: Data(#"{"MediaContainer":{"size":0}}"#.utf8))
        #expect(PlexMediaServerClient.conversions(empty).isEmpty)
    }
}

@Suite struct PlexLogSocketTests {
    @Test func logConnectionAsksForLogLines() {
        let client = PlexMediaServerClient(
            transport: StubPlexTransport(), identity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0"),
            baseURL: URL(string: "http://192.168.0.10:32400")!, token: "t"
        )
        #expect(client.logNotificationsURL.absoluteString == "ws://192.168.0.10:32400/:/websockets/notifications?filters=log")
        #expect(client.notificationsURL.query() == nil)
    }

    @Test func readsLogSentNotificationLines() {
        let text = #"{"NotificationContainer":{"type":"log","size":2,"LogSentNotification":[{"level":2,"message":"Request: [192.168.0.5:51234 (Subnet)] GET /library/sections","source":"Plex Media Server"},{"level":0,"message":"Something failed"}]}}"#
        guard case .log(let lines) = PlexMediaServerClient.notification(from: text) else {
            Issue.record("not a log notification")
            return
        }
        #expect(lines.map(\.message) == ["Request: [192.168.0.5:51234 (Subnet)] GET /library/sections", "Something failed"])
        #expect(lines.map(\.level) == [.info, .error])
        #expect(Set(lines.map(\.id)).count == 2)
        #expect(lines.map(\.isRequest) == [true, nil])
    }
}
