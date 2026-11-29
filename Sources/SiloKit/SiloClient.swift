import Foundation
import StarkCore

/// Talks to one Silo deployment through its native `/api/v2` API.
///
/// Stark authenticates with an unscoped API key created by a Silo admin account. Silo documents
/// that such a key reaches every route its owner can, including logs, resource samples and tasks,
/// which the narrower `admin:monitor:read` scope cannot read.
public struct SiloClient: Sendable {
    let transport: any HTTPTransport
    public let baseURL: URL
    let apiKey: String?

    public init(transport: any HTTPTransport, baseURL: URL, apiKey: String?) {
        self.transport = transport
        self.baseURL = baseURL
        self.apiKey = apiKey
    }

    public struct SystemInfo: Codable, Sendable, Hashable {
        public var apiMajor: Int?
        public var serverVersion: String?
        public var requestOrigin: String?

        enum CodingKeys: String, CodingKey {
            case apiMajor = "api_major"
            case serverVersion = "server_version"
            case requestOrigin = "request_origin"
        }
    }

    public struct Identity: Codable, Sendable, Hashable {
        public var serverID: String
        enum CodingKeys: String, CodingKey { case serverID = "server_id" }
    }

    public struct BuildInfo: Codable, Sendable, Hashable {
        public var available: Bool?
        public var buildNumber: Int?
        public var revision: String?
        public var display: String?
        enum CodingKeys: String, CodingKey {
            case available, revision, display
            case buildNumber = "build_number"
        }
    }

    public struct SystemResources: Codable, Sendable, Hashable {
        public var available: Bool?
        public var stale: Bool?
        public var sampledAt: String?
        enum CodingKeys: String, CodingKey {
            case available, stale
            case sampledAt = "sampled_at"
        }
    }

    private func get(_ path: String, authenticated: Bool, timeout: Duration = .seconds(8)) async throws -> HTTPResponseData {
        var headers: [(name: String, value: String)] = [("Accept", "application/json")]
        if authenticated, let apiKey {
            headers.append(("Authorization", "Bearer \(apiKey)"))
        }
        let response = try await transport.send(HTTPRequestData(
            url: baseURL.appending(path: path),
            headers: headers,
            timeout: timeout
        ))
        try ServerClientError.check(response)
        return response
    }

    /// Public: server version and API major. Works before sign-in.
    public func systemInfo(timeout: Duration = .seconds(4)) async throws -> SystemInfo {
        try JSONDecoder().decodeBody(SystemInfo.self, from: try await get("api/v2/system/info", authenticated: false, timeout: timeout))
    }

    /// Public: the deployment's stable id, the same at every address.
    public func identity() async throws -> Identity {
        try JSONDecoder().decodeBody(Identity.self, from: try await get("api/v2/system/identity", authenticated: false))
    }

    /// Admin: build number and revision. Also proves the key belongs to an admin account.
    public func buildInfo() async throws -> BuildInfo {
        try JSONDecoder().decodeBody(BuildInfo.self, from: try await get("api/v2/admin/system/build", authenticated: true))
    }

    /// Admin: whether CPU and memory samples are available.
    public func systemResources() async throws -> SystemResources {
        try JSONDecoder().decodeBody(SystemResources.self, from: try await get("api/v2/admin/system/resources", authenticated: true))
    }

    /// Admin: proves the key can read the application log.
    public func checkLogAccess() async throws {
        var components = URLComponents(url: baseURL.appending(path: "api/v2/admin/logs/app"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "limit", value: "1")]
        var headers: [(name: String, value: String)] = [("Accept", "application/json")]
        if let apiKey { headers.append(("Authorization", "Bearer \(apiKey)")) }
        let response = try await transport.send(HTTPRequestData(url: components.url!, headers: headers))
        try ServerClientError.check(response)
    }

    /// What Silo offers Stark once the admin key is verified.
    public static func capabilities(adminVerified: Bool, logsReadable: Bool, resourcesAvailable: Bool) -> [CapabilityState] {
        let admin: CapabilityRequirement? = adminVerified ? nil : .adminCredential
        return [
            CapabilityState(.activity, available: adminVerified, requirement: admin),
            CapabilityState(.realtimeEvents, available: adminVerified, requirement: admin),
            CapabilityState(.history, available: adminVerified, requirement: admin),
            CapabilityState(.terminateStream, available: adminVerified, requirement: admin),
            CapabilityState(.pauseResumeStream, available: adminVerified, requirement: admin),
            CapabilityState(.messageStream, available: adminVerified, requirement: admin),
            CapabilityState(.libraryRefresh, available: adminVerified, requirement: admin),
            CapabilityState(.bandwidthStatistics, available: adminVerified, requirement: admin),
            CapabilityState(.resourceStatistics, available: adminVerified && resourcesAvailable, requirement: adminVerified ? (resourcesAvailable ? nil : .notSupported) : .adminCredential),
            CapabilityState(.logs, available: logsReadable, requirement: logsReadable ? nil : .adminCredential),
        ]
    }
}
