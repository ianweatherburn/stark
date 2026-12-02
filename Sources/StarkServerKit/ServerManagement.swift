import Foundation
import Hummingbird
import HTTPTypes
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import SQLiteNIO
import StarkCore

// Server management on the Servers page: background activity, scheduled tasks, server
// maintenance and devices, plus library scans from Features > Libraries.
//
// Load on the servers:
// - Plex reports background activity on the live connection Stark already keeps open, so the
//   Activity list reads nothing from Plex. Stark asks Plex once when that connection isn't up.
// - Silo's task list and jobs are read every few seconds only while the Servers page shows a
//   Silo server's Activity, and once a minute while a task alert is on. Both are lists Silo keeps
//   in memory.
// - Scheduled tasks and devices are read when the page opens them, and after a change.

struct ServerActivityResponse: ResponseCodable {
    var serverID: String
    var kind: ServerKind
    var activities: [BackgroundActivity]
    /// True when Plex reports changes the moment they happen.
    var live: Bool
    var refreshSeconds: Int
    var problem: String?
}

struct ServerTasksResponse: ResponseCodable {
    var serverID: String
    var kind: ServerKind
    var tasks: [ServerTask]
    /// Whole-server maintenance this server offers: cleanBundles, optimizeDatabase, restart.
    var actions: [String]
    var note: String?
}

struct DeviceGroup: Codable, Sendable {
    var id: String
    var title: String
    var help: String?
    var devices: [ServerDevice]
    var problem: String?
}

struct ServerDevicesResponse: ResponseCodable {
    var serverID: String
    var kind: ServerKind
    var groups: [DeviceGroup]
}

struct ActionResponse: ResponseCodable {
    var message: String
}

struct RestartRequest: Decodable {
    var message: String?
}

/// Background activity from Plex's live connection, and task alerts for Plex and Silo.
actor MaintenanceCenter {
    let servers: ServerManager
    let board: StatusBoard
    let alerts: AlertCenter
    let logger: Logger

    /// Plex: what each server is doing now, kept from the live connection.
    private var plexActivities: [String: [String: BackgroundActivity]] = [:]
    private var plexStarted: [String: [String: Date]] = [:]
    private var plexLive: Set<String> = []
    /// Silo: when each task last finished, to spot a new finish.
    private var siloLastRuns: [String: [String: Double]] = [:]
    private var siloLastPoll: [String: Date] = [:]

    static let siloAlertInterval: TimeInterval = 60
    /// Plex sends activity for small things too (one item's thumbnails, say). Only work that ran
    /// at least this long raises a Task finished alert.
    static let plexMinimumAlertSeconds: TimeInterval = 5

    init(servers: ServerManager, board: StatusBoard, alerts: AlertCenter, logger: Logger) {
        self.servers = servers
        self.board = board
        self.alerts = alerts
        self.logger = logger
    }

    // MARK: Plex live activity

    func setPlexLive(_ serverID: String, _ live: Bool) {
        if live { plexLive.insert(serverID) } else {
            plexLive.remove(serverID)
            plexActivities[serverID] = nil
            plexStarted[serverID] = nil
        }
    }

    func isPlexLive(_ serverID: String) -> Bool { plexLive.contains(serverID) }

    /// Replaces what Stark knows with a fresh list from Plex.
    func seedPlex(_ serverID: String, _ list: [BackgroundActivity], now: Date = Date()) {
        var known: [String: BackgroundActivity] = [:]
        for var activity in list {
            let started = plexStarted[serverID]?[activity.id] ?? now
            plexStarted[serverID, default: [:]][activity.id] = started
            activity.startedAt = started.timeIntervalSince1970 * 1000
            known[activity.id] = activity
        }
        plexActivities[serverID] = known
    }

    func plexEvents(_ serverID: String, _ events: [PlexActivityEvent], now: Date = Date()) async {
        for event in events {
            if event.ended {
                let finished = plexActivities[serverID]?.removeValue(forKey: event.id) ?? event.activity
                let started = plexStarted[serverID]?.removeValue(forKey: event.id)
                guard let finished else { continue }
                let seconds = started.map { now.timeIntervalSince($0) }
                if seconds.map({ $0 >= Self.plexMinimumAlertSeconds }) ?? true {
                    await raiseFinished(serverID: serverID, title: finished.title, detail: finished.subtitle, seconds: seconds, failed: nil,
                                        library: Self.isLibraryWork(plexKind: finished.kind))
                }
            } else if var activity = event.activity {
                let started = plexStarted[serverID]?[event.id] ?? now
                plexStarted[serverID, default: [:]][event.id] = started
                activity.startedAt = started.timeIntervalSince1970 * 1000
                plexActivities[serverID, default: [:]][event.id] = activity
            }
        }
    }

    func plexList(_ serverID: String) -> [BackgroundActivity] {
        (plexActivities[serverID] ?? [:]).values.sorted { ($0.startedAt ?? 0) < ($1.startedAt ?? 0) }
    }

    // MARK: Silo task alerts

    /// Notes each task's last finish. Called with every task list Stark reads; a finish newer
    /// than the one noted raises an alert.
    func noteSilo(_ serverID: String, _ tasks: [ServerTask]) async {
        let previous = siloLastRuns[serverID]
        var current: [String: Double] = [:]
        for task in tasks { current[task.id] = task.lastRunAt ?? 0 }
        siloLastRuns[serverID] = current
        guard let previous else { return }
        for task in tasks {
            guard let last = task.lastRunAt, last > (previous[task.id] ?? 0) else { continue }
            let failed = task.lastResult.map { $0 != "completed" }
            await raiseFinished(serverID: serverID, title: task.name, detail: task.lastError, seconds: task.lastDurationSeconds,
                                failed: failed, result: task.lastResult, library: Self.isLibraryWork(siloTask: task.id))
        }
    }

    /// Reads Silo task lists once a minute, only while a task alert is on.
    func tick(now: Date = Date()) async {
        var anyOn = false
        for kind in [AlertKind.taskFinished, .taskOtherFinished, .taskFailed] {
            let route = await alerts.route(for: kind)
            if route.apprise || route.events { anyOn = true }
        }
        guard anyOn else {
            siloLastRuns = [:]
            return
        }
        for status in await board.snapshot where status.kind == .silo && status.health == .online {
            guard let connection = status.activeConnection,
                  siloLastPoll[status.id].map({ now.timeIntervalSince($0) >= Self.siloAlertInterval - 1 }) ?? true else { continue }
            siloLastPoll[status.id] = now
            guard case .silo(let silo)? = try? await servers.client(serverID: status.id, connection: connection),
                  let tasks = try? await silo.tasks() else { continue }
            await noteSilo(status.id, tasks)
        }
    }

    /// Library scans and refreshes, which people want to hear about, as opposed to routine
    /// housekeeping such as Plex's subscription processing or Silo's image clean-ups.
    static func isLibraryWork(plexKind: String) -> Bool {
        plexKind.hasPrefix("library.update") || plexKind.hasPrefix("library.refresh")
    }

    static func isLibraryWork(siloTask key: String) -> Bool {
        key.contains("scan")
    }

    private func raiseFinished(serverID: String, title: String, detail: String?, seconds: Double?, failed: Bool?, result: String? = nil,
                               library: Bool) async {
        let name = await board.statuses[serverID]?.name
        var body = "\(title) finished on \(name ?? "the server")"
        if let seconds, seconds >= 1 { body += " after \(Self.duration(seconds))" }
        body += "."
        if failed == true {
            body = "\(title) \(result == "cancelled" ? "was cancelled" : "failed") on \(name ?? "the server")."
            if let detail, !detail.isEmpty { body += " \(detail)" }
        } else if !library, let detail, !detail.isEmpty {
            // A finished scan's detail is only the last folder Plex looked at, not what changed.
            body += " \(detail)"
        }
        await alerts.raise(StarkAlert(
            kind: failed == true ? .taskFailed : library ? .taskFinished : .taskOtherFinished, serverID: serverID, serverName: name,
            title: failed == true ? "Task failed" : library ? "Library scan finished" : "Task finished", body: body,
            severity: failed == true ? .warning : .info
        ))
    }

    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        if total < 3600 { return "\(total / 60) min" }
        return "\(total / 3600) h \(total % 3600 / 60) min"
    }
}

/// Drives the Silo task alert checks.
struct MaintenanceService: Service {
    let center: MaintenanceCenter

    func run() async throws {
        try? await Task.sleep(for: .seconds(20))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await center.tick()
            try await Task.sleep(for: .seconds(15))
        }
    }
}

struct ServerManagement: Sendable {
    let services: StarkServices

    var servers: ServerManager { services.servers }

    func status(_ id: String) async throws -> ServerStatus {
        guard let status = await services.board.statuses[id] else { throw HTTPError(.notFound) }
        return status
    }

    func client(_ status: ServerStatus) async throws -> ServerClient {
        guard let connection = status.activeConnection, status.health != .offline else {
            throw HTTPError(.serviceUnavailable, message: "Stark can't reach \(status.name) right now.")
        }
        return try await servers.client(serverID: status.id, connection: connection)
    }

    static func readable(_ error: any Error) -> any Error {
        if error is HTTPError { return error }
        if let error = error as? UserFacingError { return HTTPError(HTTPResponse.Status(code: error.status), message: error.message) }
        switch error as? ServerClientError {
        case .invalidResponse(let message)?: return HTTPError(.unprocessableContent, message: message)
        case .refused(_, let message)?: return HTTPError(.unprocessableContent, message: message)
        case .unauthorized?, .forbidden?: return HTTPError(.badGateway, message: "The server refused Stark's credentials for this. On Silo, the API key must belong to an admin account.")
        case .notFound?: return HTTPError(.notFound, message: "The server doesn't have that any more. Reload and try again.")
        case .httpStatus(let code)?: return HTTPError(.badGateway, message: "The server answered with HTTP status \(code).")
        default: return HTTPError(.badGateway, message: "The server didn't answer: \(error)")
        }
    }

    // MARK: Activity

    func activity(_ id: String) async throws -> ServerActivityResponse {
        let status = try await status(id)
        let center = services.maintenance
        switch status.kind {
        case .plex:
            if await center.isPlexLive(id) {
                return ServerActivityResponse(serverID: id, kind: .plex, activities: await center.plexList(id), live: true, refreshSeconds: 3)
            }
            do {
                guard case .plex(let plex) = try await client(status) else { throw HTTPError(.notFound) }
                await center.seedPlex(id, try await plex.activities())
                return ServerActivityResponse(serverID: id, kind: .plex, activities: await center.plexList(id), live: false, refreshSeconds: 10,
                                              problem: "Stark isn't connected to \(status.name)'s live feed, so this list updates every 10 seconds.")
            } catch {
                return ServerActivityResponse(serverID: id, kind: .plex, activities: [], live: false, refreshSeconds: 15, problem: "\(Self.readable(error))")
            }
        case .silo:
            do {
                guard case .silo(let silo) = try await client(status) else { throw HTTPError(.notFound) }
                return ServerActivityResponse(serverID: id, kind: .silo, activities: try await silo.activities(), live: false, refreshSeconds: 5)
            } catch {
                return ServerActivityResponse(serverID: id, kind: .silo, activities: [], live: false, refreshSeconds: 15, problem: "\(Self.readable(error))")
            }
        case .jellyfin:
            throw HTTPError(.notImplemented)
        }
    }

    func cancelActivity(_ id: String, activityID: String) async throws {
        let status = try await status(id)
        do {
            switch try await client(status) {
            case .plex(let plex): try await plex.cancelActivity(id: activityID)
            case .silo(let silo): try await silo.cancelActivity(id: activityID)
            }
        } catch {
            throw Self.readable(error)
        }
    }

    // MARK: Tasks and maintenance

    func tasks(_ id: String) async throws -> ServerTasksResponse {
        let status = try await status(id)
        do {
            switch try await client(status) {
            case .plex(let plex):
                return ServerTasksResponse(
                    serverID: id, kind: .plex, tasks: try await plex.butlerTasks(), actions: ["cleanBundles", "optimizeDatabase"],
                    note: "Plex runs these in its maintenance window (Settings > Scheduled Tasks in Plex Web) and doesn't report when each last ran."
                )
            case .silo(let silo):
                let tasks = try await silo.tasks()
                await services.maintenance.noteSilo(id, tasks)
                return ServerTasksResponse(serverID: id, kind: .silo, tasks: tasks, actions: ["restart"])
            }
        } catch {
            throw Self.readable(error)
        }
    }

    func runTask(_ id: String, task: String, stop: Bool) async throws -> ActionResponse {
        let status = try await status(id)
        do {
            switch try await client(status) {
            case .plex(let plex):
                if stop { try await plex.stopButlerTask(task) } else { try await plex.runButlerTask(task) }
            case .silo(let silo):
                if stop { try await silo.cancelTask(key: task) } else { try await silo.runTask(key: task) }
            }
        } catch {
            throw Self.readable(error)
        }
        return ActionResponse(message: stop ? "Asked \(status.name) to stop the task." : "Started on \(status.name). It shows under Activity while it runs.")
    }

    func serverAction(_ id: String, action: String, message: String?) async throws -> ActionResponse {
        let status = try await status(id)
        do {
            switch (try await client(status), action) {
            case (.plex(let plex), "cleanBundles"):
                try await plex.serverAction(.cleanBundles)
                return ActionResponse(message: "\(status.name) is cleaning old bundles.")
            case (.plex(let plex), "optimizeDatabase"):
                try await plex.serverAction(.optimizeDatabase)
                return ActionResponse(message: "\(status.name) is optimising its database. Plex may be slow to answer until it finishes.")
            case (.silo(let silo), "restart"):
                let text = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await silo.restart(message: text.isEmpty ? "The server is restarting and will be back in a moment." : text)
                // Show it as offline until it answers again.
                Task {
                    try? await Task.sleep(for: .seconds(15))
                    _ = try? await services.servers.refresh(id: id)
                }
                return ActionResponse(message: "\(status.name) is restarting. Anyone watching was told first. It should be back within a minute.")
            default:
                throw HTTPError(.badRequest, message: "\(status.name) doesn't offer that.")
            }
        } catch {
            throw Self.readable(error)
        }
    }

    func libraryAction(_ id: String, library: String, action: String) async throws -> ActionResponse {
        let status = try await status(id)
        do {
            switch try await client(status) {
            case .plex(let plex):
                guard let plexAction = PlexLibraryAction(rawValue: action) else { throw HTTPError(.badRequest, message: "Plex doesn't offer that.") }
                try await plex.libraryAction(plexAction, sectionKey: library)
            case .silo(let silo):
                switch action {
                case "scan": try await silo.scanLibrary(id: library)
                case "refresh": try await silo.refreshLibraryMetadata(id: library, full: true)
                case "cancel": try await silo.cancelScan(libraryID: library)
                default: throw HTTPError(.badRequest, message: "Silo doesn't offer that.")
                }
            }
        } catch {
            throw Self.readable(error)
        }
        let words = [
            "scan": "is scanning the library for new and changed files",
            "refresh": "is refreshing the library's metadata",
            "cancel": "is stopping the library's scan",
            "emptyTrash": "is emptying the library's trash",
            "analyze": "is analysing the library's media",
        ]
        return ActionResponse(message: "\(status.name) \(words[action] ?? "started that"). Servers > Activity shows the progress.")
    }

    // MARK: Devices

    func devices(_ id: String) async throws -> ServerDevicesResponse {
        let status = try await status(id)
        switch status.kind {
        case .plex:
            var groups: [DeviceGroup] = []
            var account = DeviceGroup(
                id: "account", title: "Signed in to your Plex account",
                help: "Devices signed in to the Plex account Stark uses for this server. Remove signs a device out. Stark itself and your Plex servers can't be removed here.",
                devices: []
            )
            do {
                guard let token = try await servers.plexAccountToken(serverID: id) else {
                    throw HTTPError(.conflict, message: "Stark has no plex.tv sign-in for \(status.name). Remove and add the server again with your Plex account.")
                }
                account.devices = try await PlexTVClient(transport: services.transport, identity: services.plexIdentity).accountDevices(token: token)
            } catch {
                account.problem = "\(Self.readable(error))"
            }
            groups.append(account)
            groups.append(try await playedDevices(id, title: "Played on this server"))
            return ServerDevicesResponse(serverID: id, kind: .plex, groups: groups)
        case .silo:
            var signedIn = DeviceGroup(
                id: "signins", title: "Signed in to Silo",
                help: "Every account's signed-in devices. Remove signs a device out; the person can sign in again unless you also remove their access in Manage users.",
                devices: []
            )
            do {
                guard case .silo(let silo) = try await client(status) else { throw HTTPError(.notFound) }
                let users = try await silo.managedUsers()
                signedIn.devices = try await silo.signIns(users: users).flatMap(\.devices).sorted { ($0.lastSeenAt ?? 0) > ($1.lastSeenAt ?? 0) }
            } catch {
                signedIn.problem = "\(Self.readable(error))"
            }
            return ServerDevicesResponse(serverID: id, kind: .silo, groups: [signedIn, try await playedDevices(id, title: "Played on this server")])
        case .jellyfin:
            throw HTTPError(.notImplemented)
        }
    }

    /// Players that played on this server, from Stark's own history. Reads nothing from the server.
    func playedDevices(_ id: String, title: String) async throws -> DeviceGroup {
        let rows = try await services.database.query(
            """
            SELECT COALESCE(NULLIF(w.alias, ''), w.name, a.name, p.user_name) AS person, a.external_id, p.player, p.product, p.platform,
                   MAX(p.started_at) AS last, MIN(p.started_at) AS first, COUNT(*) AS plays,
                   (SELECT q.address FROM plays q WHERE q.server_id = p.server_id AND q.account_id IS p.account_id AND q.player IS p.player
                    ORDER BY q.started_at DESC LIMIT 1) AS address
            FROM plays p LEFT JOIN watch_accounts a ON a.id = p.account_id LEFT JOIN watch_people w ON w.id = a.person_id
            WHERE p.server_id = ?
            GROUP BY p.account_id, p.player, p.product, p.platform
            ORDER BY last DESC LIMIT 300
            """,
            [.text(id)]
        )
        let devices = rows.enumerated().map { index, row -> ServerDevice in
            let player = row.column("player")?.string
            let product = row.column("product")?.string
            let plays = row.column("plays")?.integer ?? 0
            return ServerDevice(
                id: "played-\(index)", name: player?.isEmpty == false ? player! : (product ?? "Unknown player"),
                product: [product, plays == 1 ? "1 play" : "\(plays) plays"].compactMap { $0 }.joined(separator: " · "),
                platform: row.column("platform")?.string, user: row.column("person")?.string, userID: row.column("external_id")?.string,
                address: row.column("address")?.string,
                lastSeenAt: row.column("last")?.double.map { $0 * 1000 }, createdAt: row.column("first")?.double.map { $0 * 1000 }
            )
        }
        return DeviceGroup(
            id: "played", title: title,
            help: "Every player anyone has used on this server, from Stark's own history. To cut someone off, use Manage users > Remove access.",
            devices: devices
        )
    }

    func removeDevice(_ id: String, deviceID: String, userID: String?) async throws -> ActionResponse {
        let status = try await status(id)
        do {
            switch status.kind {
            case .plex:
                guard let token = try await servers.plexAccountToken(serverID: id) else { throw HTTPError(.conflict, message: "Stark has no plex.tv sign-in for \(status.name).") }
                let plexTV = PlexTVClient(transport: services.transport, identity: services.plexIdentity)
                // Check again on Stark's side that the device may be removed.
                guard let device = try await plexTV.accountDevices(token: token).first(where: { $0.id == deviceID }) else {
                    throw HTTPError(.notFound, message: "That device isn't signed in any more.")
                }
                guard device.removable else { throw HTTPError(.forbidden, message: "Stark won't remove itself or a Plex server from your account.") }
                try await plexTV.removeAccountDevice(token: token, id: deviceID)
                return ActionResponse(message: "Signed \(device.name) out of your Plex account.")
            case .silo:
                guard let userID, !userID.isEmpty else { throw HTTPError(.badRequest, message: "Say whose device it is.") }
                guard case .silo(let silo) = try await client(status) else { throw HTTPError(.notFound) }
                try await silo.revokeSignIn(userID: userID, sessionID: deviceID)
                return ActionResponse(message: "Signed the device out of Silo.")
            case .jellyfin:
                throw HTTPError(.notImplemented)
            }
        } catch {
            throw Self.readable(error)
        }
    }

    // MARK: Validation

    static func validID(_ value: String?, extra: String = "-_.") throws -> String {
        guard let value, (1...200).contains(value.count), value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || extra.contains($0)) }) else {
            throw HTTPError(.badRequest)
        }
        return value
    }
}

func addServerManagementRoutes(_ group: RouterGroup<StarkRequestContext>, _ services: StarkServices) {
    let manage = ServerManagement(services: services)

    group.get("servers/{id}/activity") { _, context -> ServerActivityResponse in
        try await manage.activity(try ServerManagement.validID(context.parameters.get("id")))
    }

    group.post("servers/{id}/activity/{activity}/cancel") { _, context -> Response in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let activity = try ServerManagement.validID(context.parameters.get("activity"), extra: "-_.:")
        try await manage.cancelActivity(id, activityID: activity)
        await services.audit.record("server.activity_cancelled", detail: "\(id) \(activity)", ip: context.clientIP)
        return Response(status: .noContent)
    }

    group.get("servers/{id}/tasks") { _, context -> ServerTasksResponse in
        try await manage.tasks(try ServerManagement.validID(context.parameters.get("id")))
    }

    group.post("servers/{id}/tasks/{task}/run") { _, context -> ActionResponse in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let task = try ServerManagement.validID(context.parameters.get("task"))
        let result = try await manage.runTask(id, task: task, stop: false)
        await services.audit.record("server.task_run", detail: "\(id) \(task)", ip: context.clientIP)
        return result
    }

    group.post("servers/{id}/tasks/{task}/stop") { _, context -> ActionResponse in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let task = try ServerManagement.validID(context.parameters.get("task"))
        let result = try await manage.runTask(id, task: task, stop: true)
        await services.audit.record("server.task_stopped", detail: "\(id) \(task)", ip: context.clientIP)
        return result
    }

    group.post("servers/{id}/maintenance/{action}") { request, context -> ActionResponse in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let action = try ServerManagement.validID(context.parameters.get("action"))
        let body = action == "restart" ? try? await request.decode(as: RestartRequest.self, context: context) : nil
        let result = try await manage.serverAction(id, action: action, message: body?.message)
        await services.audit.record("server.\(action)", detail: id, ip: context.clientIP)
        return result
    }

    group.post("servers/{id}/libraries/{library}/{action}") { _, context -> ActionResponse in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let library = try ServerManagement.validID(context.parameters.get("library"))
        let action = try ServerManagement.validID(context.parameters.get("action"))
        let result = try await manage.libraryAction(id, library: library, action: action)
        await services.audit.record("library.\(action)", detail: "\(id) \(library)", ip: context.clientIP)
        return result
    }

    group.get("servers/{id}/devices") { _, context -> ServerDevicesResponse in
        try await manage.devices(try ServerManagement.validID(context.parameters.get("id")))
    }

    group.delete("servers/{id}/devices/{device}") { request, context -> ActionResponse in
        let id = try ServerManagement.validID(context.parameters.get("id"))
        let device = try ServerManagement.validID(context.parameters.get("device"))
        let user = try request.uri.queryParameters.get("user").map { try ServerManagement.validID(String($0)) }
        let result = try await manage.removeDevice(id, deviceID: device, userID: user)
        await services.audit.record("device.removed", detail: "\(id) \(device)", ip: context.clientIP)
        return result
    }
}
