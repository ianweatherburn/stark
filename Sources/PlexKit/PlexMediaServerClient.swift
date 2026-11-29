import Foundation
import StarkCore

/// Talks to one Plex Media Server at one address.
public struct PlexMediaServerClient: Sendable {
    public struct Identity: Sendable, Hashable {
        public var machineIdentifier: String
        public var version: String?
    }

    let transport: any HTTPTransport
    let identity: PlexClientIdentity
    public let baseURL: URL
    let token: String

    public init(transport: any HTTPTransport, identity: PlexClientIdentity, baseURL: URL, token: String) {
        self.transport = transport
        self.identity = identity
        self.baseURL = baseURL
        self.token = token
    }

    /// `GET /identity`: the server's machine identifier and version. Needs no token.
    public func identityCheck(timeout: Duration = .seconds(4)) async throws -> Identity {
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: "identity"),
            headers: identity.headers(),
            timeout: timeout
        ))
        try ServerClientError.check(response)
        struct Envelope: Decodable {
            struct Container: Decodable {
                var machineIdentifier: String
                var version: String?
            }
            var MediaContainer: Container
        }
        let container = try JSONDecoder().decodeBody(Envelope.self, from: response).MediaContainer
        return Identity(machineIdentifier: container.machineIdentifier, version: container.version)
    }

    /// Confirms the token is accepted by this server (`GET /` needs authentication).
    public func verifyToken(timeout: Duration = .seconds(6)) async throws {
        let response = try await transport.send(HTTPRequestData(
            url: baseURL,
            headers: identity.headers(token: token),
            timeout: timeout
        ))
        try ServerClientError.check(response)
    }
}
