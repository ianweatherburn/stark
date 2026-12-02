import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdWSClient
import Logging
import PlexKit
import ServiceLifecycle
import SiloKit
import StarkCore

/// Log lines for the Logs page.
struct LogReport: ResponseCodable {
    var serverID: String
    /// Oldest first. Only lines newer than the `after` the page sent, when Stark still has it.
    var lines: [LogLine]
    /// True when the page should drop what it shows and use `lines` instead.
    var reset: Bool
    /// True while Plex's live feed is connected.
    var live: Bool
    var refreshSeconds: Int
    var note: String?
    var problem: String?
}

/// Keeps the newest log lines per server, and reads Silo's log only while the Logs page is open.
///
/// - Silo: Stark asks for lines newer than the last one it has, at most every 5 seconds, and
///   only while someone has the Logs page open. (Silo's own live log socket accepts only a
///   signed-in Silo admin, not an API key.)
/// - Plex: lines arrive on a second Plex websocket that asks only for the log (`filters=log`),
///   open only while someone has the Logs page open (see `RealtimeHub`). Plex sends lines from
///   the moment Stark connects; for older lines, download Plex's log files.
actor LogCenter {
    let statusBoard: StatusBoard
    let servers: ServerManager
    let logger: Logger

    static let keep = 500
    static let siloInterval: TimeInterval = 5
    /// The page asks every few seconds; after this long without a request it counts as closed.
    static let viewerTimeout: TimeInterval = 20

    private var buffers: [String: [LogLine]] = [:]
    private var lastViewed: [String: Date] = [:]
    private var lastRead: [String: Date] = [:]
    private var reading: [String: Task<Void, Never>] = [:]
    private var problems: [String: String] = [:]
    private var plexLive: Set<String> = []

    init(statusBoard: StatusBoard, servers: ServerManager, logger: Logger) {
        self.statusBoard = statusBoard
        self.servers = servers
        self.logger = logger
    }

    func report(serverID: String, after: String?, now: Date = Date()) async throws -> LogReport {
        guard let status = await statusBoard.statuses[serverID] else { throw ServerClientError.notFound }
        lastViewed[serverID] = now
        let logs = status.capabilities.first { $0.capability == .logs }
        guard logs?.available == true else {
            return LogReport(serverID: serverID, lines: [], reset: true, live: false, refreshSeconds: 30, note: nil,
                             problem: "Stark's key for \(status.name) can't read its logs. Use a Silo API key with no scope restrictions.")
        }
        if status.kind == .silo, status.activeConnection != nil {
            if lastRead[serverID].map({ now.timeIntervalSince($0) >= Self.siloInterval - 0.5 }) ?? true {
                await readSilo(status)
            }
        }
        let buffer = buffers[serverID] ?? []
        var lines = buffer
        var reset = true
        if let after, let index = buffer.lastIndex(where: { $0.id == after }) {
            lines = Array(buffer[(index + 1)...])
            reset = false
        }
        let note: String? = status.kind == .plex
            ? "Plex sends its log as it happens, from when you opened this page. For older lines, download Plex's log files."
            : nil
        var problem = problems[serverID]
        if status.kind == .plex, !plexLive.contains(serverID) {
            problem = problem ?? "Connecting to \(status.name)'s live feed…"
        }
        return LogReport(
            serverID: serverID, lines: lines, reset: reset, live: status.kind == .plex && plexLive.contains(serverID),
            refreshSeconds: status.kind == .plex ? 3 : Int(Self.siloInterval), note: note, problem: problem
        )
    }

    /// Servers whose Logs page is open.
    func viewedServers(now: Date = Date()) -> Set<String> {
        Set(lastViewed.filter { now.timeIntervalSince($0.value) < Self.viewerTimeout }.keys)
    }

    func setPlexLive(_ serverID: String, _ live: Bool) {
        if live { plexLive.insert(serverID) } else { plexLive.remove(serverID) }
        if live { problems[serverID] = nil }
    }

    /// Why Plex's live log isn't connected, shown on the Logs page.
    func setPlexProblem(_ serverID: String, _ problem: String?) {
        problems[serverID] = problem
    }

    /// Adds lines, dropping ones already kept, and trims to the newest `keep`.
    func append(_ serverID: String, _ lines: [LogLine]) {
        guard !lines.isEmpty else { return }
        var buffer = buffers[serverID] ?? []
        let known = Set(buffer.suffix(Self.keep).map(\.id))
        buffer.append(contentsOf: lines.filter { !known.contains($0.id) })
        buffer.sort { $0.at == $1.at ? false : $0.at < $1.at }
        if buffer.count > Self.keep { buffer.removeFirst(buffer.count - Self.keep) }
        buffers[serverID] = buffer
    }

    func forget(_ serverID: String) {
        buffers[serverID] = nil
        lastViewed[serverID] = nil
        lastRead[serverID] = nil
        problems[serverID] = nil
        plexLive.remove(serverID)
    }

    private func readSilo(_ status: ServerStatus) async {
        if let running = reading[status.id] {
            await running.value
            return
        }
        lastRead[status.id] = Date()
        // Ask from one second before the newest line kept; duplicates are dropped by id.
        let from = buffers[status.id]?.last.map { $0.at.addingTimeInterval(-1) }
        let task = Task {
            guard let connection = status.activeConnection else { return }
            do {
                // Silo answers newest first.
                let lines = try await self.servers.siloLog(serverID: status.id, connection: connection, from: from).reversed()
                self.append(status.id, Array(lines))
                self.setProblem(status.id, nil)
            } catch {
                self.setProblem(status.id, "Stark couldn't read \(status.name)'s log: \(error)")
            }
        }
        reading[status.id] = task
        await task.value
        reading[status.id] = nil
    }

    private func setProblem(_ serverID: String, _ problem: String?) {
        problems[serverID] = problem
    }
}

/// Keeps one live connection per server while Stark needs to know about changes promptly: Plex's
/// notifications websocket and Silo's events socket (`sessions` channel). A message that means
/// "what's playing changed" makes Now Playing check that server at once, so Now Playing can
/// check much less often in between.
///
/// Watch statistics record every play, so each connection stays open all the time; an open
/// socket costs the server nothing while nothing changes. (With `alwaysOn` off, a connection is
/// open only while a browser has Stark open or a stream alert is on.) Plex's log has a connection
/// of its own, open only while that server's Logs page is open. If a server refuses or drops the connection, Stark tries again after a growing pause
/// and keeps checking by polling meanwhile.
actor RealtimeHub {
    let statusBoard: StatusBoard
    let servers: ServerManager
    let activity: ActivityMonitor
    let logs: LogCenter
    let maintenance: MaintenanceCenter
    let logger: Logger

    static let lingerAfterUse: TimeInterval = 60
    /// After Silo says the key may not open the socket, wait this long before asking again.
    static let refusedPause: TimeInterval = 30 * 60

    private var tasks: [String: Task<Void, Never>] = [:]
    /// Plex log-only connections, open only while that server's Logs page is open.
    private var logTasks: [String: Task<Void, Never>] = [:]
    private var lastLogWanted: [String: Date] = [:]
    private var lastWanted: [String: Date] = [:]
    private var pausedUntil: [String: Date] = [:]
    /// Each Plex player's last reported state, to tell a real change from a position update.
    private var plexStates: [String: [String: String]] = [:]

    init(statusBoard: StatusBoard, servers: ServerManager, activity: ActivityMonitor, logs: LogCenter, maintenance: MaintenanceCenter, logger: Logger) {
        self.statusBoard = statusBoard
        self.servers = servers
        self.activity = activity
        self.logs = logs
        self.maintenance = maintenance
        self.logger = logger
    }

    /// Keep each connection open whether or not anyone is looking (watch statistics need it).
    var alwaysOn = true
    /// Servers whose last attempt was refused, and those already reported in the log.
    private(set) var refused: Set<String> = []
    private var refusedReported: Set<String> = []

    /// True while the server's live connection is refused.
    func isRefused(_ serverID: String) -> Bool { refused.contains(serverID) }

    /// Tries again at once, for example after a new key.
    func retry(_ serverID: String) {
        pausedUntil[serverID] = nil
        refused.remove(serverID)
        refusedReported.remove(serverID)
        tasks[serverID]?.cancel()
        tasks[serverID] = nil
    }

    func tick(now: Date = Date()) async {
        let activityWanted = await activity.wantsFrequentUpdates()
        let logViewers = await logs.viewedServers(now: now)
        let statuses = await statusBoard.snapshot
        var usable: Set<String> = []
        for status in statuses {
            guard status.activeConnection != nil, status.health == .online || status.health == .degraded,
                  status.capabilities.contains(where: { $0.capability == .realtimeEvents && $0.available }),
                  status.kind == .plex || status.kind == .silo
            else { continue }
            usable.insert(status.id)
            // Watch statistics record every play, so the connection stays open all the time: an
            // open socket costs the server nothing while nothing changes.
            let wanted = alwaysOn || activityWanted
            if wanted { lastWanted[status.id] = now }
            let recentlyWanted = lastWanted[status.id].map { now.timeIntervalSince($0) < Self.lingerAfterUse } ?? false
            if recentlyWanted, tasks[status.id] == nil, (pausedUntil[status.id] ?? .distantPast) <= now {
                let id = status.id
                tasks[id] = Task { await self.run(serverID: id) }
            } else if !recentlyWanted, let task = tasks[status.id] {
                task.cancel()
                tasks[status.id] = nil
            }
        }
        for (id, task) in tasks where !usable.contains(id) {
            task.cancel()
            tasks[id] = nil
        }
        // Plex's log arrives on its own connection, opened only while someone reads it.
        for status in statuses where status.kind == .plex && usable.contains(status.id) {
            if logViewers.contains(status.id) { lastLogWanted[status.id] = now }
            let wanted = lastLogWanted[status.id].map { now.timeIntervalSince($0) < Self.lingerAfterUse } ?? false
            if wanted, logTasks[status.id] == nil {
                let id = status.id
                logTasks[id] = Task { await self.runPlexLog(serverID: id) }
            } else if !wanted, let task = logTasks[status.id] {
                task.cancel()
                logTasks[status.id] = nil
            }
        }
        for (id, task) in logTasks where !usable.contains(id) {
            task.cancel()
            logTasks[id] = nil
        }
    }

    /// Keeps a Plex log connection open until cancelled, retrying after a pause.
    private func runPlexLog(serverID: String) async {
        while !Task.isCancelled {
            if let status = await statusBoard.statuses[serverID], let connection = status.activeConnection,
               case .plex(let plex)? = try? await servers.client(serverID: serverID, connection: connection) {
                let configuration = WebSocketClientConfiguration(
                    maxFrameSize: 1 << 20, additionalHeaders: Self.fields(plex.notificationHeaders), autoPing: .enabled(timePeriod: .seconds(30))
                )
                do {
                    _ = try await WebSocketClient.connect(url: plex.logNotificationsURL.absoluteString, configuration: configuration, logger: logger) { inbound, _, _ in
                        await self.logs.setPlexLive(serverID, true)
                        for try await message in inbound.messages(maxSize: 1 << 20) {
                            guard case .text(let text) = message else { continue }
                            if case .log(let lines) = PlexMediaServerClient.notification(from: text) {
                                await self.logs.append(serverID, lines)
                            }
                        }
                    }
                } catch {
                    logger.info("Plex log connection to \(status.name) failed: \(error)")
                    await logs.setPlexProblem(serverID, "Plex didn't open its live log (\(String(describing: error).prefix(160))). Stark tries again every 10 seconds.")
                }
            }
            await logs.setPlexLive(serverID, false)
            if Task.isCancelled { break }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    /// Connects, and reconnects after a growing pause, until cancelled.
    private func run(serverID: String) async {
        var failures = 0
        while !Task.isCancelled {
            let started = Date()
            let outcome = await connectOnce(serverID: serverID)
            await activity.setLive(serverID, false)
            await maintenance.setPlexLive(serverID, false)
            if Task.isCancelled { break }
            switch outcome {
            case .refused:
                pausedUntil[serverID] = Date().addingTimeInterval(Self.refusedPause)
                tasks[serverID] = nil
                return
            case .reconnectNow:
                failures = 0
                continue
            case .dropped:
                // A connection that lasted a while was healthy; start the pauses over.
                failures = Date().timeIntervalSince(started) > 120 ? 1 : failures + 1
            }
            let pause = min(300, 5 * pow(2, Double(max(0, failures - 1))))
            try? await Task.sleep(for: .seconds(pause))
        }
        tasks[serverID] = nil
    }

    enum Outcome { case dropped, reconnectNow, refused }

    private func connectOnce(serverID: String) async -> Outcome {
        guard let status = await statusBoard.statuses[serverID], let connection = status.activeConnection else { return .dropped }
        do {
            switch try await servers.client(serverID: serverID, connection: connection) {
            case .plex(let plex):
                return try await connectPlex(plex, status: status)
            case .silo(let silo):
                return try await connectSilo(silo, status: status)
            }
        } catch ServerClientError.forbidden {
            // Said once; Stark tries again every 30 minutes without repeating it.
            if refusedReported.insert(serverID).inserted {
                let hint = status.kind == .silo ? " Add a live events key with the admin:monitor:read scope on Stark's Servers page." : ""
                logger.notice("\(status.name) refused Stark's live connection; Now Playing keeps checking by polling.\(hint)")
            }
            refused.insert(serverID)
            return .refused
        } catch {
            logger.debug("Live connection to \(status.name) failed: \(error)")
            return .dropped
        }
    }

    static func fields(_ headers: [(name: String, value: String)]) -> HTTPFields {
        var fields = HTTPFields()
        for header in headers {
            if let name = HTTPField.Name(header.name) { fields.append(HTTPField(name: name, value: header.value)) }
        }
        return fields
    }

    private func connectPlex(_ plex: PlexMediaServerClient, status: ServerStatus) async throws -> Outcome {
        let id = status.id
        let configuration = WebSocketClientConfiguration(
            maxFrameSize: 1 << 20, additionalHeaders: Self.fields(plex.notificationHeaders), autoPing: .enabled(timePeriod: .seconds(30))
        )
        let close = try await WebSocketClient.connect(url: plex.notificationsURL.absoluteString, configuration: configuration, logger: logger) { inbound, _, _ in
            await self.connected(id, kind: .plex)
            for try await message in inbound.messages(maxSize: 1 << 20) {
                guard case .text(let text) = message else { continue }
                await self.handlePlex(id, text)
            }
        }
        logger.debug("Plex live connection to \(status.name) closed: \(String(describing: close?.closeCode))")
        return .dropped
    }

    private func connectSilo(_ silo: SiloClient, status: ServerStatus) async throws -> Outcome {
        let id = status.id
        guard let connection = status.activeConnection else { return .dropped }
        let ticket = try await servers.siloEventsTicket(serverID: id, connection: connection)
        var headers = HTTPFields()
        headers[.secWebSocketProtocol] = "silo.events.v2, silo.ticket.\(ticket)"
        let configuration = WebSocketClientConfiguration(maxFrameSize: 1 << 20, additionalHeaders: headers, autoPing: .enabled(timePeriod: .seconds(30)))
        let close = try await WebSocketClient.connect(url: silo.eventsSocketURL.absoluteString, configuration: configuration, logger: logger) { inbound, _, _ in
            await self.connected(id, kind: .silo)
            for try await message in inbound.messages(maxSize: 1 << 20) {
                guard case .text(let text) = message else { continue }
                if SiloClient.isSessionsEvent(text) {
                    await self.activity.realtimeChanged(serverID: id)
                }
            }
        }
        switch close?.closeCode {
        case .unknown(4002):
            logger.notice("Silo \(status.name) closed the live connection: the API key is no longer valid.")
            return .refused
        case .unknown(4001), .unknown(4003):
            return .reconnectNow
        default:
            return .dropped
        }
    }

    private func connected(_ serverID: String, kind: ServerKind) async {
        refused.remove(serverID)
        refusedReported.remove(serverID)
        plexStates[serverID] = nil
        await activity.setLive(serverID, true)
        if kind == .plex {
            // Start from what Plex is doing now; changes then arrive on the connection.
            if let status = await statusBoard.statuses[serverID], let connection = status.activeConnection,
               case .plex(let plex)? = try? await servers.client(serverID: serverID, connection: connection) {
                await maintenance.seedPlex(serverID, (try? await plex.activities()) ?? [])
            }
            await maintenance.setPlexLive(serverID, true)
        }
        // Catch up on anything missed while disconnected.
        await activity.realtimeChanged(serverID: serverID)
    }

    private func handlePlex(_ serverID: String, _ text: String) async {
        switch PlexMediaServerClient.notification(from: text) {
        case .playing(let states):
            var known = plexStates[serverID] ?? [:]
            var changed = false
            for entry in states where known[entry.sessionKey] != entry.state {
                known[entry.sessionKey] = entry.state == "stopped" ? nil : entry.state
                changed = true
            }
            plexStates[serverID] = known
            if changed { await activity.realtimeChanged(serverID: serverID) }
        case .activity:
            await activity.realtimeChanged(serverID: serverID)
        case .backgroundActivity(let events):
            await maintenance.plexEvents(serverID, events)
        case .log:
            // Log lines come on the log connection only, so they aren't kept twice.
            break
        case .other:
            break
        }
    }
}

/// Drives `RealtimeHub` every few seconds.
struct RealtimeService: Service {
    let hub: RealtimeHub

    func run() async throws {
        try? await Task.sleep(for: .seconds(3))
        while !Task.isShuttingDownGracefully, !Task.isCancelled {
            await hub.tick()
            try await Task.sleep(for: .seconds(3))
        }
    }
}
