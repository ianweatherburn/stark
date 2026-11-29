import Foundation
import Testing
@testable import PlexKit
import StarkCore

@Suite struct PlexManualAddressTests {
    @Test(arguments: [
        ("192.168.1.50", "http://192.168.1.50:32400"),
        ("192.168.1.50:32401", "http://192.168.1.50:32401"),
        (" http://plex.lan:32400/ ", "http://plex.lan:32400"),
        ("https://plex.example.com", "https://plex.example.com:32400"),
        ("plex", "http://plex:32400"),
    ])
    func normalises(input: String, expected: String) throws {
        #expect(try PlexManualAddress.url(from: input).absoluteString == expected)
    }

    @Test(arguments: ["", "  ", "ftp://plex.lan", "not an address"])
    func rejects(input: String) {
        #expect(throws: PlexManualAddress.Failure.self) { try PlexManualAddress.url(from: input) }
    }

    @Test func addsPlexDirectNameForIPv4() throws {
        let known = [ServerConnection(url: URL(string: "https://172-17-0-2.0123abcd.plex.direct:32400")!, scope: .local)]
        let url = try PlexManualAddress.url(from: "192.168.1.50")
        let connections = PlexManualAddress.connections(for: url, scope: .local, knownConnections: known)
        #expect(connections.map(\.url.absoluteString) == [
            "http://192.168.1.50:32400",
            "https://192-168-1-50.0123abcd.plex.direct:32400",
        ])
        #expect(connections.allSatisfy { $0.manual == true })
    }

    @Test func hostNameGetsNoPlexDirectVariant() throws {
        let known = [ServerConnection(url: URL(string: "https://10-0-0-2.0123abcd.plex.direct:32400")!, scope: .local)]
        let url = try PlexManualAddress.url(from: "plex.lan")
        #expect(PlexManualAddress.connections(for: url, scope: .local, knownConnections: known).count == 1)
    }

    @Test func manualWinsWithinTheSameScope() {
        let reported = ConnectionProbe(connection: .init(url: URL(string: "http://172.17.0.2:32400")!, scope: .local), latencyMilliseconds: 1, failure: nil)
        let manual = ConnectionProbe(connection: .init(url: URL(string: "http://192.168.1.50:32400")!, scope: .local, manual: true), latencyMilliseconds: 5, failure: nil)
        let relay = ConnectionProbe(connection: .init(url: URL(string: "https://relay.plex.direct:8443")!, scope: .relay), latencyMilliseconds: 1, failure: nil)
        #expect(ConnectionProber.choose(from: [reported, relay, manual])?.connection.manual == true)
    }
}
