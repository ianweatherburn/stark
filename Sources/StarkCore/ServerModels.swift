import Foundation

/// The kind of media server Stark talks to. Stark's UI renders from capabilities, never from this
/// value, except for the brand icon and name.
public enum ServerKind: String, Codable, Sendable, CaseIterable {
    case plex
    case silo
    case jellyfin
}

/// How Stark reaches a server. Shown on the "connected via" badge.
public enum ConnectionScope: String, Codable, Sendable, Comparable {
    /// A LAN address, including Plex's `*.plex.direct` names that resolve to a private IP.
    case local
    /// A public address reached directly.
    case remote
    /// Plex's relay service. Bandwidth-limited; used only as a last resort.
    case relay
    /// An overlay network address, such as a Tailscale name.
    case overlay

    /// Lower ranks are preferred.
    public var preferenceRank: Int {
        switch self {
        case .local: 0
        case .overlay: 1
        case .remote: 2
        case .relay: 3
        }
    }

    public static func < (lhs: ConnectionScope, rhs: ConnectionScope) -> Bool {
        lhs.preferenceRank < rhs.preferenceRank
    }
}

/// One address a server can be reached at.
public struct ServerConnection: Codable, Sendable, Hashable {
    public var url: URL
    public var scope: ConnectionScope
    /// True for an address the person typed in, rather than one the server or plex.tv reported.
    public var manual: Bool?

    public init(url: URL, scope: ConnectionScope, manual: Bool? = nil) {
        self.url = url
        self.scope = scope
        self.manual = manual
    }
}

/// The result of probing one connection.
public struct ConnectionProbe: Codable, Sendable, Hashable {
    public var connection: ServerConnection
    /// Round-trip time in milliseconds, or nil when the probe failed.
    public var latencyMilliseconds: Int?
    public var failure: String?

    public init(connection: ServerConnection, latencyMilliseconds: Int?, failure: String?) {
        self.connection = connection
        self.latencyMilliseconds = latencyMilliseconds
        self.failure = failure
    }

    public var succeeded: Bool { latencyMilliseconds != nil }
}

/// Features a connected server offers. The UI shows a control only when the active server's
/// capabilities include it, and explains when a feature needs Plex Pass.
public enum Capability: String, Codable, Sendable, CaseIterable {
    case activity
    case terminateStream
    case pauseResumeStream
    case messageStream
    case resourceStatistics
    case bandwidthStatistics
    case logs
    case history
    case libraryRefresh
    case realtimeEvents
}

/// Why a capability is unavailable, so the UI can say so instead of hiding it silently.
public enum CapabilityRequirement: String, Codable, Sendable {
    case plexPass
    case adminCredential
    case notSupported
}

/// A capability and whether this server currently allows it.
public struct CapabilityState: Codable, Sendable, Hashable {
    public var capability: Capability
    public var available: Bool
    public var requirement: CapabilityRequirement?

    public init(_ capability: Capability, available: Bool, requirement: CapabilityRequirement? = nil) {
        self.capability = capability
        self.available = available
        self.requirement = requirement
    }
}

/// The live health of one configured server.
public enum ServerHealth: String, Codable, Sendable {
    case unknown
    case online
    case degraded
    case offline
    case unauthorized
}

/// What the UI shows about a configured server: identity, how Stark reaches it, and what it can do.
public struct ServerStatus: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var kind: ServerKind
    /// What Stark shows: the friendly name when one is set, otherwise the server's own name.
    public var name: String
    /// The server's own name, only when a friendly name differs from it.
    public var reportedName: String?
    public var version: String?
    public var health: ServerHealth
    public var activeConnection: ServerConnection?
    public var latencyMilliseconds: Int?
    public var probes: [ConnectionProbe]
    public var capabilities: [CapabilityState]
    public var checkedAt: Date?
    public var message: String?

    public init(
        id: String,
        kind: ServerKind,
        name: String,
        reportedName: String? = nil,
        version: String? = nil,
        health: ServerHealth = .unknown,
        activeConnection: ServerConnection? = nil,
        latencyMilliseconds: Int? = nil,
        probes: [ConnectionProbe] = [],
        capabilities: [CapabilityState] = [],
        checkedAt: Date? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.reportedName = reportedName
        self.version = version
        self.health = health
        self.activeConnection = activeConnection
        self.latencyMilliseconds = latencyMilliseconds
        self.probes = probes
        self.capabilities = capabilities
        self.checkedAt = checkedAt
        self.message = message
    }
}
