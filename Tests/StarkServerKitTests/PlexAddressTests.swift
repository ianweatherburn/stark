import Foundation
import Logging
import PlexKit
import StarkCore
import Testing
@testable import StarkServerKit

/// A fake network: only the listed hosts answer, as a Plex server with the given machine id.
final class FakePlexNetwork: HTTPTransport, @unchecked Sendable {
    let reachableHosts: Set<String>
    let machineIdentifier: String
    let token: String

    init(reachableHosts: Set<String>, machineIdentifier: String, token: String) {
        self.reachableHosts = reachableHosts
        self.machineIdentifier = machineIdentifier
        self.token = token
    }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        guard let host = request.url.host(), reachableHosts.contains(host) else {
            throw ServerClientError.unreachable("no route to \(request.url.host() ?? "?")")
        }
        if request.url.path() == "/identity" {
            let body = #"{"MediaContainer":{"machineIdentifier":"\#(machineIdentifier)","version":"1.43.6.11212"}}"#
            return HTTPResponseData(status: 200, body: Data(body.utf8))
        }
        let sentToken = request.headers.first { $0.name == "X-Plex-Token" }?.value
        return HTTPResponseData(status: sentToken == token ? 200 : 401, body: Data("{}".utf8))
    }
}

@Suite struct PlexAddressTests {
    /// Plex in Docker reports its bridge address and relay; only the LAN address is reachable.
    let resourceJSON = #"""
    {"name": "Tower", "clientIdentifier": "machine-1", "provides": "server", "owned": true, "accessToken": "server-token",
     "connections": [
       {"address": "172.17.0.2", "port": 32400, "uri": "https://172-17-0-2.abc123.plex.direct:32400", "local": true, "relay": false, "IPv6": false},
       {"address": "139.162.1.1", "port": 8443, "uri": "https://139-162-1-1.abc123.plex.direct:8443", "local": false, "relay": true, "IPv6": false}
     ]}
    """#

    func makeManager(reachable: Set<String>) async throws -> (ServerManager, Database) {
        var logger = Logger(label: "test")
        logger.logLevel = .critical
        let database = try await Database.open(path: nil, logger: logger)
        let manager = ServerManager(
            database: database,
            secrets: SecretBox(key: .init(size: .bits256)),
            transport: FakePlexNetwork(reachableHosts: reachable, machineIdentifier: "machine-1", token: "server-token"),
            plexIdentity: PlexClientIdentity(clientIdentifier: "stark-test", version: "0.1.0"),
            board: await StatusBoard(),
            logger: logger
        )
        return (manager, database)
    }

    func resource() throws -> PlexResource {
        try JSONDecoder().decode(PlexResource.self, from: Data(resourceJSON.utf8))
    }

    var account: PlexAccount {
        try! JSONDecoder().decode(PlexAccount.self, from: Data(#"{"id": 1, "username": "ian", "subscription": {"active": true}}"#.utf8))
    }

    @Test func relayOnlyWithoutAnAddress() async throws {
        let (manager, database) = try await makeManager(reachable: ["139-162-1-1.abc123.plex.direct"])
        let status = try await manager.addPlex(resource: try resource(), accountToken: "account", account: account)
        #expect(status.activeConnection?.scope == .relay)
        #expect(status.message?.contains("Set address") == true)
        try await database.close()
    }

    @Test func manualAddressAvoidsRelay() async throws {
        let (manager, database) = try await makeManager(reachable: ["139-162-1-1.abc123.plex.direct", "192.168.1.50"])
        let status = try await manager.addPlex(resource: try resource(), accountToken: "account", account: account, manualAddress: "192.168.1.50")
        #expect(status.activeConnection?.url.absoluteString == "http://192.168.1.50:32400")
        #expect(status.activeConnection?.manual == true)
        #expect(status.health == .online)
        try await database.close()
    }

    @Test func unreachableAddressIsRefusedWithAnExplanation() async throws {
        let (manager, database) = try await makeManager(reachable: ["139-162-1-1.abc123.plex.direct"])
        await #expect(throws: UserFacingError.self) {
            _ = try await manager.addPlex(resource: try resource(), accountToken: "account", account: account, manualAddress: "192.168.0.99")
        }
        try await database.close()
    }

    @Test func addressCanBeSetAndClearedLater() async throws {
        let (manager, database) = try await makeManager(reachable: ["139-162-1-1.abc123.plex.direct", "192.168.1.50"])
        let added = try await manager.addPlex(resource: try resource(), accountToken: "account", account: account)
        #expect(added.activeConnection?.scope == .relay)

        let fixed = try #require(try await manager.setPlexAddress(id: added.id, address: "192.168.1.50:32400"))
        #expect(fixed.activeConnection?.manual == true)

        let refreshed = try #require(try await manager.refresh(id: added.id))
        #expect(refreshed.activeConnection?.manual == true)

        let cleared = try #require(try await manager.setPlexAddress(id: added.id, address: nil))
        #expect(cleared.activeConnection?.scope == .relay)
        try await database.close()
    }

    @Test func friendlyNameIsOptional() async throws {
        let (manager, database) = try await makeManager(reachable: ["192.168.1.50"])
        let plain = try await manager.addPlex(resource: try resource(), accountToken: "account", account: account, manualAddress: "192.168.1.50", friendlyName: "  ")
        #expect(plain.name == "Tower")
        #expect(plain.reportedName == nil)

        let named = try #require(try await manager.setFriendlyName(id: plain.id, name: "  Living room Plex "))
        #expect(named.name == "Living room Plex")
        #expect(named.reportedName == "Tower")
        #expect(try await manager.refresh(id: plain.id)?.name == "Living room Plex")
        // The address set earlier is kept.
        #expect(named.activeConnection?.manual == true)

        await #expect(throws: UserFacingError.self) {
            _ = try await manager.setFriendlyName(id: plain.id, name: String(repeating: "x", count: 61))
        }
        let cleared = try #require(try await manager.setFriendlyName(id: plain.id, name: nil))
        #expect(cleared.name == "Tower")
        #expect(cleared.reportedName == nil)
        try await database.close()
    }
}
