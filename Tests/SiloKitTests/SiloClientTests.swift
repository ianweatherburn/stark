import Foundation
import Testing
@testable import SiloKit
import StarkCore

/// Answers requests from a table of path to (status, body) and records what was sent.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let routes: [String: (Int, String)]
    private(set) var requests: [HTTPRequestData] = []

    init(_ routes: [String: (Int, String)]) { self.routes = routes }

    func send(_ request: HTTPRequestData) async throws -> HTTPResponseData {
        lock.withLock { requests.append(request) }
        guard let (status, body) = routes[request.url.path()] else {
            return HTTPResponseData(status: 404, body: Data())
        }
        return HTTPResponseData(status: status, body: Data(body.utf8))
    }

    func authorization(for path: String) -> String? {
        lock.withLock { requests.first { $0.url.path() == path }?.headers.first { $0.name == "Authorization" }?.value }
    }
}

@Suite struct SiloClientTests {
    let base = URL(string: "http://silo.lan:8096")!

    @Test func decodesPublicInfoWithoutSendingTheKey() async throws {
        let transport = StubTransport([
            "/api/v2/system/info": (200, #"{"api_major": 2, "server_version": "3105", "request_origin": "lan"}"#),
            "/api/v2/system/identity": (200, #"{"server_id": "srv_1"}"#),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_secret")
        let info = try await client.systemInfo()
        #expect(info.apiMajor == 2)
        #expect(info.serverVersion == "3105")
        let identity = try await client.identity()
        #expect(identity.serverID == "srv_1")
        #expect(transport.authorization(for: "/api/v2/system/info") == nil)
    }

    @Test func sendsBearerKeyToAdminRoutes() async throws {
        let transport = StubTransport([
            "/api/v2/admin/system/build": (200, #"{"available": true, "build_number": 3105, "revision": "0a631fb9", "display": "3105 (0a631fb9)"}"#),
        ])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_secret")
        let build = try await client.buildInfo()
        #expect(build.buildNumber == 3105)
        #expect(build.revision == "0a631fb9")
        #expect(transport.authorization(for: "/api/v2/admin/system/build") == "Bearer sa_secret")
    }

    @Test func mapsForbiddenForNonAdminKeys() async throws {
        let transport = StubTransport(["/api/v2/admin/logs/app": (403, #"{"error": "permission_denied"}"#)])
        let client = SiloClient(transport: transport, baseURL: base, apiKey: "sa_profile")
        await #expect(throws: ServerClientError.forbidden) { try await client.checkLogAccess() }
    }

    @Test func capabilitiesNeedAnAdminKey() {
        let none = SiloClient.capabilities(adminVerified: false, logsReadable: false, resourcesAvailable: false)
        #expect(none.allSatisfy { !$0.available && $0.requirement == .adminCredential })

        let all = SiloClient.capabilities(adminVerified: true, logsReadable: true, resourcesAvailable: true)
        #expect(all.allSatisfy { $0.available })

        let noSamples = SiloClient.capabilities(adminVerified: true, logsReadable: true, resourcesAvailable: false)
        #expect(noSamples.first { $0.capability == .resourceStatistics }?.requirement == .notSupported)
    }
}
