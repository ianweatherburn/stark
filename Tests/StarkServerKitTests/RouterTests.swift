import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import Logging
import NIOCore
import Testing
@testable import StarkServerKit

/// End-to-end tests of Stark's own API against an in-memory database. No Plex or Silo server is
/// contacted.
@Suite struct RouterTests {
    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path

    struct Harness {
        let services: StarkServices
        let app: Application<RouterResponder<StarkRequestContext>>
    }

    /// Runs a test against a fresh app and closes its database afterwards, as SQLiteNIO requires.
    func withHarness(localNetworks: [IPNetwork] = [], _ body: (Harness) async throws -> Void) async throws {
        let harness = try await makeHarness(localNetworks: localNetworks)
        do {
            try await body(harness)
        } catch {
            try? await harness.services.database.close()
            throw error
        }
        try await harness.services.database.close()
    }

    func makeHarness(localNetworks: [IPNetwork] = []) async throws -> Harness {
        let configuration = StarkConfiguration(
            host: "127.0.0.1", port: 0,
            configDirectory: NSTemporaryDirectory(),
            resourcesDirectory: Self.repositoryRoot,
            webDirectory: "/nonexistent",
            secretKeyBase64: Data(repeating: 7, count: 32).base64EncodedString(),
            localNetworks: localNetworks
        )
        var logger = Logger(label: "stark-test")
        logger.logLevel = .critical
        let services = try await StarkApplication.makeServices(configuration: configuration, logger: logger, transport: nil, inMemoryDatabase: true)
        let app = Application(
            router: buildRouter(services),
            configuration: .init(address: .hostname("127.0.0.1", port: 0)),
            logger: logger
        )
        return Harness(services: services, app: app)
    }

    static let json: HTTPFields = [.contentType: "application/json"]

    static func body(_ value: [String: String]) -> ByteBuffer {
        ByteBuffer(data: try! JSONSerialization.data(withJSONObject: value))
    }

    static func sessionCookie(from response: TestResponse) -> String? {
        guard let header = response.headers[.setCookie], header.hasPrefix("stark_session=") else { return nil }
        return String(header.split(separator: ";")[0])
    }

    @Test func publicEndpointsAndProtection() async throws {
        try await withHarness { harness in try await harness.app.test(.live) { client in
            try await client.execute(uri: "/api/health", method: .get) { response in
                #expect(response.status == .ok)
                #expect(response.headers[.contentSecurityPolicy] != nil)
                #expect(response.headers[HTTPField.Name("X-Content-Type-Options")!] == "nosniff")
            }
            try await client.execute(uri: "/api/setup/status", method: .get) { response in
                #expect(String(buffer: response.body).contains(#""needsSetup":true"#))
            }
            try await client.execute(uri: "/api/servers", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/api/nope", method: .get) { response in
                #expect(response.status == .notFound)
            }
            try await client.execute(uri: "/", method: .get) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/servers/add/plex", method: .get) { response in
                #expect(response.status == .ok)
            }
            // A missing file is a 404, never the web app's HTML (which would break module scripts).
            try await client.execute(uri: "/assets/missing.js", method: .get) { response in
                #expect(response.status == .notFound)
            }
        }
        }
    }

    /// The test client connects from 127.0.0.1, so listing 127.0.0.0/8 makes it a local device.
    @Test func localNetworkSkipsSignIn() async throws {
        try await withHarness(localNetworks: [IPNetwork("127.0.0.0/8")!]) { harness in
        let code = try #require(await harness.services.setupGate.code)
        try await harness.app.test(.live) { client in
            // Before setup there is no owner to act as, so the setup page still comes first.
            try await client.execute(uri: "/api/servers", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .created)
            }
            // No cookie: signed in as the owner.
            try await client.execute(uri: "/api/servers", method: .get) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: "/api/auth/me", method: .get) { response in
                let text = String(buffer: response.body)
                #expect(text.contains(#""signedIn":true"#))
                #expect(text.contains(#""localNetwork":true"#))
                #expect(text.contains(#""address":"127.0.0.1""#))
            }
            // Through a reverse proxy the socket address is the proxy's, so sign-in is required.
            for header in ["X-Forwarded-For", "Forwarded", "X-Real-IP"] {
                try await client.execute(uri: "/api/servers", method: .get, headers: [HTTPField.Name(header)!: "203.0.113.9"]) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
        }
    }

    @Test func otherNetworksStillSignIn() async throws {
        try await withHarness(localNetworks: [IPNetwork("192.168.0.0/24")!]) { harness in
        let code = try #require(await harness.services.setupGate.code)
        try await harness.app.test(.live) { client in
            try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .created)
            }
            try await client.execute(uri: "/api/servers", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
        }
        }
    }

    @Test func setupThenSignIn() async throws {
        try await withHarness { harness in
        let code = try #require(await harness.services.setupGate.code)
        try await harness.app.test(.live) { client in
            // Wrong code.
            try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": "AAAA-BBBB-CCCC", "username": "owner", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .forbidden)
            }
            // Cross-origin request is refused before anything else.
            var crossOrigin = Self.json
            crossOrigin[.origin] = "https://evil.example"
            try await client.execute(
                uri: "/api/setup", method: .post, headers: crossOrigin,
                body: Self.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .forbidden)
            }
            // A form post is refused.
            try await client.execute(
                uri: "/api/auth/login", method: .post, headers: [.contentType: "application/x-www-form-urlencoded"],
                body: ByteBuffer(string: "username=owner")
            ) { response in
                #expect(response.status == .unsupportedMediaType)
            }
            // Correct code creates the owner and signs in.
            let cookie = try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": code.lowercased(), "username": "Owner", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .created)
                let setCookie = response.headers[.setCookie] ?? ""
                #expect(setCookie.contains("HttpOnly"))
                #expect(setCookie.contains("SameSite=Strict"))
                return Self.sessionCookie(from: response)
            }
            let session = try #require(cookie)

            try await client.execute(uri: "/api/servers", method: .get, headers: [.cookie: session]) { response in
                #expect(response.status == .ok)
                #expect(String(buffer: response.body).contains(#""servers":[]"#))
            }
            // Setup cannot run twice.
            try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": code, "username": "other", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .conflict)
            }
            // Wrong password, then right password with a different username case.
            try await client.execute(
                uri: "/api/auth/login", method: .post, headers: Self.json,
                body: Self.body(["username": "owner", "password": "wrong password here"])
            ) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/api/auth/login", method: .post, headers: Self.json,
                body: Self.body(["username": "OWNER", "password": "a long enough password"])
            ) { response in
                #expect(response.status == .ok)
                #expect(Self.sessionCookie(from: response) != nil)
            }
            // Signing out ends the session.
            try await client.execute(uri: "/api/auth/logout", method: .post, headers: [.cookie: session, .contentType: "application/json"], body: ByteBuffer(string: "{}")) { response in
                #expect(response.status == .ok || response.status == .noContent)
            }
            try await client.execute(uri: "/api/servers", method: .get, headers: [.cookie: session]) { response in
                #expect(response.status == .unauthorized)
            }
        }
        }
    }

    @Test func changelogIsServedToSignedInOwner() async throws {
        try await withHarness { harness in
        let code = try #require(await harness.services.setupGate.code)
        try await harness.app.test(.live) { client in
            let session = try await client.execute(
                uri: "/api/setup", method: .post, headers: Self.json,
                body: Self.body(["setupCode": code, "username": "owner", "password": "a long enough password"])
            ) { Self.sessionCookie(from: $0) }
            try await client.execute(uri: "/api/system/changelog", method: .get, headers: [.cookie: try #require(session)]) { response in
                #expect(response.status == .ok)
                #expect(String(buffer: response.body).contains("Unreleased"))
            }
            try await client.execute(uri: "/api/system/version", method: .get) { response in
                let version = try String(contentsOfFile: Self.repositoryRoot + "/VERSION", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                #expect(String(buffer: response.body).contains(version))
            }
        }
        }
    }
}
