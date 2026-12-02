import Foundation
import StarkCore
import Testing
@testable import PlexKit

/// Answers plex.tv's Home list and profile switch like plex.tv does.
final class PlexHomeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [HTTPRequestData] = []
    var requests: [HTTPRequestData] { lock.withLock { _requests } }
    let v2Missing: Bool

    init(v2Missing: Bool = false) { self.v2Missing = v2Missing }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { _requests.append(request) }
        let path = request.url.path
        if path.hasSuffix("/api/v2/home/users") {
            return HTTPResponseData(status: 200, body: Data(#"{"users":[{"id":1,"uuid":"own","title":"owner","admin":true},{"id":42,"uuid":"abc","title":"Wendy","protected":true}]}"#.utf8))
        }
        let query = request.url.query ?? ""
        if path.hasSuffix("/api/v2/home/users/abc/switch") {
            if v2Missing { return HTTPResponseData(status: 404, body: Data()) }
            return query.contains("pin=1234")
                ? HTTPResponseData(status: 201, body: Data(#"{"id":42,"authToken":"wendy-token"}"#.utf8))
                : HTTPResponseData(status: 403, body: Data())
        }
        if path.hasSuffix("/api/home/users/42/switch") {
            return HTTPResponseData(status: 201, body: Data(#"<?xml version="1.0" encoding="UTF-8"?><user id="42" authenticationToken="old-token"/>"#.utf8))
        }
        return HTTPResponseData(status: 404, body: Data())
    }
}

@Suite struct PlexHomeSwitchTests {
    func client(_ transport: PlexHomeTransport) -> PlexTVClient {
        PlexTVClient(transport: transport, identity: PlexClientIdentity(clientIdentifier: "test", version: "0"))
    }

    @Test func switchesToAHomeProfileWithItsPin() async throws {
        let transport = PlexHomeTransport()
        let plexTV = client(transport)
        let users = try await plexTV.homeUsers(token: "owner-token")
        let wendy = try #require(users.first { $0.id == 42 })
        #expect(wendy.protected == true && wendy.uuid == "abc")
        #expect(users.first { $0.id == 1 }?.admin == true)
        #expect(try await plexTV.switchHomeUser(wendy, pin: "1234", token: "owner-token") == "wendy-token")
        await #expect(throws: ServerClientError.forbidden) {
            try await plexTV.switchHomeUser(wendy, pin: "0000", token: "owner-token")
        }
        let last = try #require(transport.requests.last)
        #expect(last.method == "POST")
        #expect(last.headers.contains { $0.name == "X-Plex-Token" && $0.value == "owner-token" })
    }

    @Test func fallsBackToTheOlderSwitch() async throws {
        let transport = PlexHomeTransport(v2Missing: true)
        let plexTV = client(transport)
        let user = PlexHomeUser(id: 42, uuid: "abc", title: "Wendy", thumb: nil, protected: false, admin: false)
        #expect(try await plexTV.switchHomeUser(user, pin: nil, token: "owner-token") == "old-token")
    }
}
