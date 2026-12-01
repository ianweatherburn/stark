import Foundation
import StarkCore

// Plex server management: background activities, Butler (scheduled) tasks, library scans and
// clean-up, and the devices signed in to the owner's Plex account.
//
// Plex Media Server endpoints are the ones Plex Web uses. The plex.tv device endpoints are
// undocumented, the same ones Plex Web's Authorized Devices page uses.

/// One activity as Plex reports it, in `GET /activities` and in websocket `activity` messages.
public struct PlexActivityPayload: Decodable, Sendable {
    public struct ActivityContext: Decodable, Sendable {
        public var librarySectionID: String?
        public var key: String?

        enum CodingKeys: String, CodingKey { case librarySectionID, key }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            key = try? container.decode(String.self, forKey: .key)
            if let text = try? container.decode(String.self, forKey: .librarySectionID) {
                librarySectionID = text
            } else if let number = try? container.decode(Int.self, forKey: .librarySectionID) {
                librarySectionID = String(number)
            }
        }
    }
    public var uuid: String?
    public var type: String?
    public var cancellable: Lenient<Bool>?
    public var userID: Lenient<Int>?
    public var title: String?
    public var subtitle: String?
    public var progress: Lenient<Double>?
    public var Context: ActivityContext?

    func activity(fallbackID: String, now: Date = Date()) -> BackgroundActivity {
        BackgroundActivity(
            id: uuid ?? fallbackID, kind: type ?? "activity", title: (title?.isEmpty == false ? title : nil) ?? Self.describe(type),
            subtitle: subtitle?.isEmpty == false ? subtitle : nil,
            progress: progress?.value.map { min(100, max(0, $0)) },
            cancellable: cancellable?.value ?? false,
            libraryID: Context?.librarySectionID
        )
    }

    /// Words for an activity Plex sent without a title.
    static func describe(_ type: String?) -> String {
        switch type ?? "" {
        case let t where t.hasPrefix("library.update"): "Scanning library"
        case let t where t.hasPrefix("library.refresh"): "Refreshing metadata"
        case let t where t.hasPrefix("media.generate"): "Analysing media"
        case let t where t.hasPrefix("butler"): "Scheduled task"
        default: "Background task"
        }
    }
}

/// A websocket activity message: the activity as it is now, or that it ended.
public struct PlexActivityEvent: Sendable, Equatable {
    public var id: String
    public var ended: Bool
    public var activity: BackgroundActivity?

    public init(id: String, ended: Bool, activity: BackgroundActivity?) {
        self.id = id
        self.ended = ended
        self.activity = activity
    }
}

struct PlexActivitiesEnvelope: Decodable {
    struct Container: Decodable { var Activity: [PlexActivityPayload]? }
    var MediaContainer: Container
}

/// `GET /butler`. Plex answers `{"ButlerTasks": {"ButlerTask": [...]}}`; some versions wrap it in
/// a MediaContainer.
struct PlexButlerEnvelope: Decodable {
    struct Tasks: Decodable { var ButlerTask: [PlexButlerTask]? }
    struct Container: Decodable { var ButlerTasks: Tasks?; var ButlerTask: [PlexButlerTask]? }
    var ButlerTasks: Tasks?
    var MediaContainer: Container?

    var tasks: [PlexButlerTask] {
        ButlerTasks?.ButlerTask ?? MediaContainer?.ButlerTasks?.ButlerTask ?? MediaContainer?.ButlerTask ?? []
    }
}

struct PlexButlerTask: Decodable {
    var name: String?
    var title: String?
    var description: String?
    var enabled: Lenient<Bool>?
    /// Days between runs.
    var interval: Lenient<Double>?
    var scheduleRandomized: Lenient<Bool>?
}

/// Library maintenance Plex offers on one library.
public enum PlexLibraryAction: String, Sendable, CaseIterable {
    /// Look for new, changed and removed files.
    case scan
    /// Download metadata again for every item.
    case refresh
    /// Stop a scan or refresh in progress.
    case cancel
    /// Remove items whose files are gone.
    case emptyTrash
    /// Analyse every item's media.
    case analyze
}

/// Whole-server maintenance on Plex.
public enum PlexServerAction: String, Sendable, CaseIterable {
    case cleanBundles
    case optimizeDatabase
}

extension PlexMediaServerClient {
    private func call(_ method: String, _ path: String, query: [(String, String)] = [], timeout: Duration = .seconds(15)) async throws -> HTTPResponseData {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        let response = try await transport.send(HTTPRequestData(method: method, url: components.url!, headers: identity.headers(token: token), timeout: timeout))
        try ServerClientError.check(response)
        return response
    }

    /// What the server is doing in the background right now.
    public func activities() async throws -> [BackgroundActivity] {
        let response = try await call("GET", "activities")
        return (try JSONDecoder().decodeBody(PlexActivitiesEnvelope.self, from: response).MediaContainer.Activity ?? []).compactMap { payload in
            guard let uuid = payload.uuid else { return nil }
            return payload.activity(fallbackID: uuid)
        }
    }

    /// Stops a cancellable activity.
    public func cancelActivity(id: String) async throws {
        guard Self.isSafeID(id) else { throw ServerClientError.notFound }
        _ = try await call("DELETE", "activities/\(id)")
    }

    /// Plex's scheduled tasks. Plex reports neither the last nor the next run.
    public func butlerTasks() async throws -> [ServerTask] {
        let response = try await call("GET", "butler")
        return Self.tasks(from: try JSONDecoder().decodeBody(PlexButlerEnvelope.self, from: response))
    }

    static func tasks(from envelope: PlexButlerEnvelope) -> [ServerTask] {
        envelope.tasks.compactMap { task in
            guard let name = task.name, isSafeID(name) else { return nil }
            var schedule: String?
            if let days = task.interval?.value, days > 0 {
                schedule = MaintenanceText.every(seconds: days * 86_400)
                if task.scheduleRandomized?.value == true { schedule! += ", at a random time in the maintenance window" } else { schedule! += ", in the maintenance window" }
            }
            return ServerTask(
                id: name, name: task.title ?? name, description: task.description, enabled: task.enabled?.value, schedule: schedule,
                canRun: true, canCancel: true
            )
        }
    }

    /// Starts a scheduled task now.
    public func runButlerTask(_ name: String) async throws {
        guard Self.isSafeID(name) else { throw ServerClientError.notFound }
        _ = try await call("POST", "butler/\(name)")
    }

    /// Stops a running scheduled task.
    public func stopButlerTask(_ name: String) async throws {
        guard Self.isSafeID(name) else { throw ServerClientError.notFound }
        _ = try await call("DELETE", "butler/\(name)")
    }

    /// Scans, refreshes, analyses or empties the trash of one library.
    public func libraryAction(_ action: PlexLibraryAction, sectionKey: String) async throws {
        guard !sectionKey.isEmpty, sectionKey.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        let base = "library/sections/\(sectionKey)"
        switch action {
        case .scan: _ = try await call("GET", "\(base)/refresh")
        case .refresh: _ = try await call("GET", "\(base)/refresh", query: [("force", "1")])
        case .cancel: _ = try await call("DELETE", "\(base)/refresh")
        case .emptyTrash: _ = try await call("PUT", "\(base)/emptyTrash")
        case .analyze: _ = try await call("PUT", "\(base)/analyze")
        }
    }

    /// Cleans old bundles or optimises the database. Optimising runs in the background.
    public func serverAction(_ action: PlexServerAction) async throws {
        switch action {
        case .cleanBundles: _ = try await call("PUT", "library/clean/bundles")
        case .optimizeDatabase: _ = try await call("PUT", "library/optimize", query: [("async", "1")])
        }
    }

    /// Library keys and names, for showing which library an activity is for.
    public func librarySections() async throws -> [(key: String, title: String, type: String?)] {
        let response = try await call("GET", "library/sections")
        return (try JSONDecoder().decodeBody(PlexSectionsEnvelope.self, from: response).MediaContainer.Directory ?? []).compactMap { directory in
            guard let key = directory.key else { return nil }
            return (key, directory.title ?? key, directory.type)
        }
    }

    static func isSafeID(_ value: String) -> Bool {
        (1...100).contains(value.count) && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

extension PlexTVClient {
    /// The devices signed in to the Plex account (Plex Web: Account > Authorized Devices).
    /// Stark itself and Plex servers are never removable: removing a server from the account
    /// would break it, and removing Stark would sign Stark out.
    public func accountDevices(token: String, now: Date = Date()) async throws -> [ServerDevice] {
        let root = try await xml("devices.xml", token: token)
        return Self.devices(from: root, ownClientIdentifier: identity.clientIdentifier, accountName: nil)
    }

    static func devices(from root: PlexXMLElement, ownClientIdentifier: String, accountName: String?) -> [ServerDevice] {
        root.all("Device").compactMap { element in
            guard let id = element["id"], id.allSatisfy(\.isNumber) else { return nil }
            let provides = (element["provides"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let isServer = provides.contains("server")
            let isStark = element["clientIdentifier"] == ownClientIdentifier
            func seconds(_ key: String) -> Double? { element[key].flatMap(Double.init).map { $0 * 1000 } }
            let platform = [element["platform"], element["platformVersion"]].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
            return ServerDevice(
                id: id,
                name: (element["name"]?.isEmpty == false ? element["name"] : nil) ?? element["product"] ?? "Unnamed device",
                product: element["product"], platform: platform.isEmpty ? nil : platform, version: element["productVersion"] ?? element["version"],
                user: accountName, address: element["publicAddress"],
                lastSeenAt: seconds("lastSeenAt"), createdAt: seconds("createdAt"),
                current: isStark, removable: !isServer && !isStark
            )
        }
        .sorted { ($0.lastSeenAt ?? 0) > ($1.lastSeenAt ?? 0) }
    }

    /// Signs a device out of the Plex account.
    public func removeAccountDevice(token: String, id: String) async throws {
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { throw ServerClientError.notFound }
        try await send("DELETE", Self.plexTV.appending(path: "devices/\(id).xml"), token: token)
    }
}
