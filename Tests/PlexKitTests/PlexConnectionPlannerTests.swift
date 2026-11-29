import Foundation
import Testing
@testable import PlexKit
import StarkCore

/// A trimmed `GET clients.plex.tv/api/v2/resources` answer for one owned server.
let resourcesJSON = #"""
[
  {
    "name": "Tower",
    "product": "Plex Media Server",
    "productVersion": "1.43.6.11212-0000000",
    "clientIdentifier": "abc123",
    "provides": "server",
    "owned": true,
    "presence": true,
    "connections": [
      {"protocol": "https", "address": "203.0.113.7", "port": 32400, "uri": "https://203-0-113-7.0123abcd.plex.direct:32400", "local": false, "relay": false, "IPv6": false},
      {"protocol": "https", "address": "192.168.1.10", "port": 32400, "uri": "https://192-168-1-10.0123abcd.plex.direct:32400", "local": true, "relay": false, "IPv6": false},
      {"protocol": "https", "address": "139.162.1.1", "port": 8443, "uri": "https://139-162-1-1.0123abcd.plex.direct:8443", "local": false, "relay": true, "IPv6": false}
    ]
  },
  {
    "name": "Living room TV",
    "product": "Plex for Android (TV)",
    "clientIdentifier": "tv1",
    "provides": "player,pubsub-player",
    "owned": true,
    "connections": []
  }
]
"""#

@Suite struct PlexConnectionPlannerTests {
    func resources() throws -> [PlexResource] {
        try JSONDecoder().decode([PlexResource].self, from: Data(resourcesJSON.utf8))
    }

    @Test func decodesResourcesAndFindsServers() throws {
        let all = try resources()
        #expect(all.count == 2)
        #expect(all.filter(\.isServer).map(\.name) == ["Tower"])
        #expect(all[0].owned == true)
    }

    @Test func ordersLocalThenPlainIPThenRemoteThenRelay() throws {
        let server = try resources()[0]
        let candidates = PlexConnectionPlanner.candidates(for: server)
        #expect(candidates.map(\.url.absoluteString) == [
            "https://192-168-1-10.0123abcd.plex.direct:32400",
            "http://192.168.1.10:32400",
            "https://203-0-113-7.0123abcd.plex.direct:32400",
            "https://139-162-1-1.0123abcd.plex.direct:8443",
        ])
        #expect(candidates.map(\.scope) == [.local, .local, .remote, .relay])
    }

    @Test func skipsPlainIPForIPv6() throws {
        var server = try resources()[0]
        server.connections = [
            .init(protocol: "https", address: "fd00::10", port: 32400, uri: "https://fd00-10.0123abcd.plex.direct:32400", local: true, relay: false, IPv6: true),
        ]
        #expect(PlexConnectionPlanner.candidates(for: server).count == 1)
    }

    @Test(arguments: [
        ("192-168-1-10.0123abcd.plex.direct", "192.168.1.10"),
        ("10-0-0-2.ffff.plex.direct", "10.0.0.2"),
    ])
    func parsesPlexDirectHost(host: String, expected: String) {
        #expect(PlexConnectionPlanner.ipAddress(fromPlexDirectHost: host) == expected)
    }

    @Test(arguments: ["example.com", "999-1-1-1.x.plex.direct", "fd00-10.x.plex.direct"])
    func rejectsOtherHosts(host: String) {
        #expect(PlexConnectionPlanner.ipAddress(fromPlexDirectHost: host) == nil)
    }

    @Test func plexPassGatesStatisticsAndStreamControl() {
        let without = Dictionary(uniqueKeysWithValues: PlexCapabilities.states(hasPlexPass: false).map { ($0.capability, $0) })
        #expect(without[.activity]?.available == true)
        #expect(without[.terminateStream]?.available == false)
        #expect(without[.terminateStream]?.requirement == .plexPass)
        #expect(without[.resourceStatistics]?.requirement == .plexPass)

        let with = PlexCapabilities.states(hasPlexPass: true)
        #expect(with.filter { $0.requirement == .plexPass }.isEmpty)
    }

    @Test func accountPlexPassFlag() throws {
        let json = #"{"id": 1, "username": "ian", "subscription": {"active": true, "status": "Active", "plan": "lifetime"}}"#
        let account = try JSONDecoder().decode(PlexAccount.self, from: Data(json.utf8))
        #expect(account.hasPlexPass)
        #expect(account.displayName == "ian")
    }
}
