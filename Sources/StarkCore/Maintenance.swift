import Foundation

// Server management: what a server is doing in the background, its scheduled tasks, and the
// devices that use it. Platform-neutral, so a future iOS app can share it.
//
// Times are milliseconds since 1970, like the rest of Stark's API.

/// Something a server is doing in the background right now: a library scan, a metadata refresh,
/// media analysis, a database backup.
public struct BackgroundActivity: Codable, Sendable, Hashable {
    public var id: String
    /// The server's own name for the kind of work, such as `library.update.section`.
    public var kind: String
    public var title: String
    public var subtitle: String?
    /// 0 to 100, when the server reports it.
    public var progress: Double?
    public var cancellable: Bool
    /// The library the work is for, when it is for one.
    public var libraryID: String?
    public var startedAt: Double?

    public init(id: String, kind: String, title: String, subtitle: String? = nil, progress: Double? = nil, cancellable: Bool = false,
                libraryID: String? = nil, startedAt: Double? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.progress = progress
        self.cancellable = cancellable
        self.libraryID = libraryID
        self.startedAt = startedAt
    }
}

/// A scheduled or on-demand maintenance task: Plex's Butler tasks, Silo's task registry.
public struct ServerTask: Codable, Sendable, Hashable {
    /// The id to run or stop it by.
    public var id: String
    public var name: String
    public var description: String?
    /// Silo: library, metadata or system.
    public var category: String?
    /// Plex: whether the task is switched on in Plex's Scheduled Tasks settings.
    public var enabled: Bool?
    /// When it runs, in words: "Every 7 days", "Daily at 03:00", "Only when started".
    public var schedule: String?
    public var running: Bool
    public var progress: Double?
    public var startedAt: Double?
    public var lastRunAt: Double?
    /// completed, failed or cancelled.
    public var lastResult: String?
    public var lastError: String?
    public var lastDurationSeconds: Double?
    public var nextRunAt: Double?
    public var canRun: Bool
    public var canCancel: Bool

    public init(id: String, name: String, description: String? = nil, category: String? = nil, enabled: Bool? = nil, schedule: String? = nil,
                running: Bool = false, progress: Double? = nil, startedAt: Double? = nil, lastRunAt: Double? = nil, lastResult: String? = nil,
                lastError: String? = nil, lastDurationSeconds: Double? = nil, nextRunAt: Double? = nil, canRun: Bool = true, canCancel: Bool = false) {
        self.id = id
        self.name = name
        self.description = description
        self.category = category
        self.enabled = enabled
        self.schedule = schedule
        self.running = running
        self.progress = progress
        self.startedAt = startedAt
        self.lastRunAt = lastRunAt
        self.lastResult = lastResult
        self.lastError = lastError
        self.lastDurationSeconds = lastDurationSeconds
        self.nextRunAt = nextRunAt
        self.canRun = canRun
        self.canCancel = canCancel
    }
}

/// A device that uses a server, or is signed in to an account on it.
public struct ServerDevice: Codable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var product: String?
    public var platform: String?
    public var version: String?
    /// The account the device belongs to, as the server names it.
    public var user: String?
    public var userID: String?
    public var address: String?
    public var lastSeenAt: Double?
    public var createdAt: Double?
    /// Whether this is the device or sign-in Stark itself uses.
    public var current: Bool
    /// Whether Stark can sign this device out.
    public var removable: Bool

    public init(id: String, name: String, product: String? = nil, platform: String? = nil, version: String? = nil, user: String? = nil,
                userID: String? = nil, address: String? = nil, lastSeenAt: Double? = nil, createdAt: Double? = nil, current: Bool = false,
                removable: Bool = false) {
        self.id = id
        self.name = name
        self.product = product
        self.platform = platform
        self.version = version
        self.user = user
        self.userID = userID
        self.address = address
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
        self.current = current
        self.removable = removable
    }
}

public enum MaintenanceText {
    /// "Every 7 days", "Every 6 hours", "Every 30 minutes".
    public static func every(seconds: Double) -> String {
        func unit(_ value: Double, _ name: String) -> String {
            let rounded = (value * 10).rounded() / 10
            let number = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
            return rounded == 1 ? "Every \(name)" : "Every \(number) \(name)s"
        }
        if seconds >= 86_400 { return unit(seconds / 86_400, "day") }
        if seconds >= 3600 { return unit(seconds / 3600, "hour") }
        return unit(max(1, seconds / 60), "minute")
    }
}
