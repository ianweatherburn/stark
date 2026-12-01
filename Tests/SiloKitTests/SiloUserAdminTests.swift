import Foundation
import Testing
@testable import SiloKit
import StarkCore

/// Answers Silo's admin API from a table keyed by "METHOD path", and records what was sent.
final class SiloAdminStub: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let routes: [String: (Int, String, [(name: String, value: String)])]
    private(set) var requests: [HTTPRequestData] = []
    init(_ routes: [String: (Int, String, [(name: String, value: String)])]) { self.routes = routes }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        guard let (status, body, headers) = routes["\(request.method) \(request.url.path())"] else { return HTTPResponseData(status: 404, body: Data()) }
        return HTTPResponseData(status: status, headers: headers, body: Data(body.utf8))
    }
}

@Suite struct SiloUserAdminTests {
    let base = URL(string: "http://silo.lan:8096")!
    static let user = """
    {"id":"u1","username":"wendy","email":"w@example.com","role":"user","is_owner":false,"enabled":true,"library_ids":["a"],
     "download_allowed":null,"transcode_allowed":false,"max_streams":2,"max_transcodes":null,"max_playback_quality":"","permissions":["watch"],
     "created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z","password_login":true,
     "effective_policy":{"library_ids":["a"],"download_allowed":true,"transcode_allowed":false,"max_streams":2,"max_transcodes":3}}
    """

    @Test func updateSendsTheWholeAccountBackWithItsETag() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/admin/users/u1": (200, Self.user, [("ETag", "\"v7\"")]),
            "PUT /api/v2/admin/users/u1": (200, Self.user, []),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        try await client.updateUser(id: "u1", changes: SiloUserChanges(
            enabled: false, libraryIDs: nil, setLibraries: true, downloadAllowed: .some(true), maxStreams: .some(nil)
        ))
        let put = try #require(transport.requests.last)
        #expect(put.method == "PUT")
        #expect(put.headers.contains { $0.name == "If-Match" && $0.value == "\"v7\"" })
        let body = try #require(try JSONSerialization.jsonObject(with: put.body ?? Data()) as? [String: Any])
        #expect(body["enabled"] as? Bool == false)
        #expect(body["library_ids"] is NSNull)
        #expect(body["download_allowed"] as? Bool == true)
        #expect(body["max_streams"] is NSNull)
        // Untouched settings go back as they were; read-only members don't go at all.
        #expect(body["transcode_allowed"] as? Bool == false)
        #expect(body["username"] as? String == "wendy")
        #expect(body["permissions"] as? [String] == ["watch"])
        #expect(body["id"] == nil && body["effective_policy"] == nil && body["created_at"] == nil && body["is_owner"] == nil)
    }

    @Test func readsAccountsCodesAndPassesOnSilosReason() async throws {
        let transport = SiloAdminStub([
            "GET /api/v2/admin/users": (200, #"{"items":[\#(Self.user)],"page":{"has_more":false}}"#, []),
            "GET /api/v2/admin/invite-codes": (200, #"{"items":[{"id":"c1","code":"JOIN-ME","label":"Gran","enabled":true,"max_uses":1,"use_count":0}]}"#, []),
            "POST /api/v2/admin/invite-codes": (201, #"{"id":"c2","code":"NEW-CODE","label":"x","enabled":true,"max_uses":2,"use_count":0}"#, []),
            "POST /api/v2/admin/users": (409, #"{"error":{"code":"conflict","message":"username already taken"}}"#, []),
            "GET /api/v2/libraries": (200, #"{"items":[{"id":"m","name":"Music","type":"music"},{"id":"a","name":"Films","type":"movies","sort_order":1}]}"#, []),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_k")
        let users = try await client.managedUsers()
        #expect(users.first?.effective_policy?.max_transcodes == 3)
        #expect(try await client.inviteCodes().first?.code == "JOIN-ME")
        #expect(try await client.createInviteCode(label: "x", maxUses: 2).code == "NEW-CODE")
        // Account access lists every library, music too, so saving never drops one.
        #expect(try await client.accessLibraries().map(\.id) == ["a", "m"])
        await #expect(throws: ServerClientError.invalidResponse("username already taken")) {
            _ = try await client.createUser(username: "wendy", password: "longenough", email: nil, libraryIDs: nil)
        }
        let create = try #require(transport.requests.last)
        let body = try #require(try JSONSerialization.jsonObject(with: create.body ?? Data()) as? [String: Any])
        #expect(body["require_password_change"] as? Bool == true && body["role"] as? String == "user" && body["library_ids"] == nil)
    }
}
