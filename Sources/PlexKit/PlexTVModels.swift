import Foundation

/// A PIN from `POST /api/v2/pins`. A strong PIN is used with the app.plex.tv redirect; a short
/// 4-character PIN is typed at plex.tv/link.
public struct PlexPin: Codable, Sendable, Hashable {
    public var id: Int
    public var code: String
    public var authToken: String?
    public var expiresAt: Date?

    public init(id: Int, code: String, authToken: String? = nil, expiresAt: Date? = nil) {
        self.id = id
        self.code = code
        self.authToken = authToken
        self.expiresAt = expiresAt
    }
}

/// The signed-in plex.tv account, from `GET /api/v2/user`.
public struct PlexAccount: Codable, Sendable, Hashable {
    public struct Subscription: Codable, Sendable, Hashable {
        public var active: Bool?
        public var status: String?
        public var plan: String?
    }

    public var id: Int
    public var uuid: String?
    public var username: String?
    public var title: String?
    public var email: String?
    public var thumb: String?
    public var subscription: Subscription?

    /// True when the account has an active Plex Pass.
    public var hasPlexPass: Bool { subscription?.active ?? false }

    public var displayName: String { title ?? username ?? email ?? "Plex account \(id)" }
}

/// One device from `GET /api/v2/resources`, usually a Plex Media Server.
public struct PlexResource: Codable, Sendable, Hashable {
    public struct Connection: Codable, Sendable, Hashable {
        public var `protocol`: String?
        public var address: String
        public var port: Int
        public var uri: String
        public var local: Bool
        public var relay: Bool
        public var IPv6: Bool?
    }

    public var name: String
    public var product: String?
    public var productVersion: String?
    public var clientIdentifier: String
    public var provides: String?
    public var owned: Bool?
    public var accessToken: String?
    public var publicAddress: String?
    public var presence: Bool?
    public var connections: [Connection]

    /// True when this resource is a Plex Media Server.
    public var isServer: Bool {
        (provides ?? "").split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "server" }
    }
}
